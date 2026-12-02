-- ============================================================
-- ShopMate migration 001
-- Enforce shop <-> owner membership consistency
--
-- Scope:
--   * protects the canonical owner membership from delete/demotion/move
--     and requires it to stay active (is_active = true)
--   * verifies at COMMIT that every shop has exactly one owner membership
--     whose user_id matches shops.owner_user_id and whose is_active is true
--   * keeps the automatic on_shop_created -> add_shop_owner_as_member()
--     flow untouched
--
-- Existing architecture assumed (see schema backup 2026-12-02):
--   * shops.owner_user_id is UNIQUE
--   * shop_members.user_id is UNIQUE
--   * shop_members UNIQUE (shop_id, user_id)
--   * one_owner_per_shop partial unique index on shop_members(shop_id)
--     WHERE role = 'owner'
--   * on_shop_created inserts the owner membership
--
-- This migration does not alter tables, columns, existing constraints,
-- on_shop_created, add_shop_owner_as_member(), or handle_new_user().
-- Apply only after reviewing the preflight validation result.
-- ============================================================

BEGIN;

-- ------------------------------------------------------------
-- 1. Shared consistency check
--
-- Verifies that a still-existing shop has exactly one owner row, that its
-- user_id matches shops.owner_user_id, and that the matching owner row is
-- active. If the shop row has already disappeared (for example during an
-- ON DELETE CASCADE from shops), there is nothing to verify.
--
-- SECURITY DEFINER is intentional: RLS is enabled on these tables, and a
-- normal application role may not be able to see the rows needed for an
-- integrity check. search_path is empty and every object is schema
-- qualified. row_security = off makes a misconfigured function owner fail
-- loudly instead of silently reading no rows under RLS.
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.assert_shop_owner_consistent(
    p_shop_id UUID
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
SET row_security = off
AS $function$
DECLARE
    v_owner_user_id UUID;
    v_owner_count BIGINT;
    v_matching_owner_count BIGINT;
    v_active_owner_count BIGINT;
BEGIN
    SELECT s.owner_user_id
    INTO v_owner_user_id
    FROM public.shops AS s
    WHERE s.id = p_shop_id;

    -- The shop was deleted (including cascade cleanup), so the invariant
    -- no longer applies.
    IF NOT FOUND THEN
        RETURN;
    END IF;

    SELECT
        count(*) FILTER (WHERE m.role = 'owner'),
        count(*) FILTER (
            WHERE m.role = 'owner'
              AND m.user_id = v_owner_user_id
        ),
        count(*) FILTER (
            WHERE m.role = 'owner'
              AND m.user_id = v_owner_user_id
              AND m.is_active
        )
    INTO v_owner_count, v_matching_owner_count, v_active_owner_count
    FROM public.shop_members AS m
    WHERE m.shop_id = p_shop_id;

    IF v_owner_count <> 1 OR v_matching_owner_count <> 1 THEN
        RAISE EXCEPTION
            'Shop % must have exactly one owner membership matching shops.owner_user_id (found % owner rows, % matching)',
            p_shop_id,
            v_owner_count,
            v_matching_owner_count
            USING ERRCODE = '23514',
                  CONSTRAINT = 'shop_owner_membership_consistent';
    END IF;

    IF v_active_owner_count <> 1 THEN
        RAISE EXCEPTION
            'Shop % owner membership must be active (is_active = true)',
            p_shop_id
            USING ERRCODE = '23514',
                  CONSTRAINT = 'shop_owner_membership_active';
    END IF;
END;
$function$;

-- ------------------------------------------------------------
-- 2. Preflight validation of existing data
--
-- Fail the migration instead of installing triggers on top of already
-- inconsistent data. assert_shop_owner_consistent() also rejects shops
-- whose canonical owner membership is missing, mismatched, duplicated,
-- or inactive. The transaction rolls back completely on failure.
-- ------------------------------------------------------------

DO LANGUAGE plpgsql $preflight$
DECLARE
    v_shop_id UUID;
BEGIN
    FOR v_shop_id IN
        SELECT s.id FROM public.shops AS s
    LOOP
        PERFORM public.assert_shop_owner_consistent(v_shop_id);
    END LOOP;
END;
$preflight$;

-- The helper is called by trigger functions owned by the migration role.
-- It is not an application RPC. Remove the default PUBLIC EXECUTE grant so
-- authenticated users cannot call it directly and probe RLS-protected data.
REVOKE ALL ON FUNCTION public.assert_shop_owner_consistent(UUID)
    FROM PUBLIC;

-- The migration role owns the trigger functions that call this helper.
-- Keep an explicit grant for that role without exposing the helper to
-- anon/authenticated through the default PUBLIC grant.
GRANT EXECUTE ON FUNCTION public.assert_shop_owner_consistent(UUID)
    TO CURRENT_USER;

-- ------------------------------------------------------------
-- 3. Deferred constraint trigger functions
-- ------------------------------------------------------------

-- Runs at COMMIT for shop inserts and updates. Combined with the
-- shop_members check below, this makes an owner change succeed only when
-- the owner membership is updated in the same transaction and the final
-- owner membership is active.
CREATE OR REPLACE FUNCTION public.shops_owner_consistency_check()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
    PERFORM public.assert_shop_owner_consistent(NEW.id);
    RETURN NULL;
END;
$function$;

-- Runs at COMMIT after owner-relevant membership changes. Cashier-only
-- changes are ignored so shops can have many cashiers without extra work.
CREATE OR REPLACE FUNCTION public.shop_members_owner_consistency_check()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_shop_ids UUID[];
    v_shop_id UUID;
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.role <> 'owner' THEN
            RETURN NULL;
        END IF;
        v_shop_ids := ARRAY[NEW.shop_id];
    ELSIF TG_OP = 'DELETE' THEN
        IF OLD.role <> 'owner' THEN
            RETURN NULL;
        END IF;
        v_shop_ids := ARRAY[OLD.shop_id];
    ELSE
        IF OLD.role <> 'owner' AND NEW.role <> 'owner' THEN
            RETURN NULL;
        END IF;
        v_shop_ids := ARRAY[OLD.shop_id, NEW.shop_id];
    END IF;

    FOREACH v_shop_id IN ARRAY v_shop_ids LOOP
        PERFORM public.assert_shop_owner_consistent(v_shop_id);
    END LOOP;

    RETURN NULL;
END;
$function$;

-- ------------------------------------------------------------
-- 4. Immediate protection for the owner membership row
-- ------------------------------------------------------------

-- Prevents deleting the owner membership while its shop still exists.
-- Cascade deletions caused by deleting the shop are allowed because the
-- shops row is already gone when this trigger runs.
CREATE OR REPLACE FUNCTION public.shop_members_prevent_owner_delete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
SET row_security = off
AS $function$
BEGIN
    IF OLD.role = 'owner'
       AND EXISTS (
           SELECT 1
           FROM public.shops AS s
           WHERE s.id = OLD.shop_id
       )
    THEN
        RAISE EXCEPTION
            'Cannot delete the owner membership for shop %; delete the shop instead',
            OLD.shop_id
            USING ERRCODE = '23514',
                  CONSTRAINT = 'shop_owner_membership_protected';
    END IF;

    RETURN OLD;
END;
$function$;

-- Prevents changing an owner membership into a cashier membership, moving
-- it to another shop, or deactivating it. Changing user_id is intentionally
-- allowed so a consistent owner transfer can be performed together with an
-- update of shops.owner_user_id. Cashier rows are not affected by these
-- checks, so cashiers can still be activated and deactivated freely.
--
-- Supported transfer shape (single transaction, new owner must be free):
--   UPDATE public.shops
--      SET owner_user_id = :new_owner
--    WHERE id = :shop_id;
--   UPDATE public.shop_members
--      SET user_id = :new_owner
--    WHERE shop_id = :shop_id
--      AND role = 'owner';
-- Do not delete, demote, or move the owner row. If :new_owner already has a
-- cashier row at this shop, remove that cashier row first (cashier rows are
-- not protected by this migration).
CREATE OR REPLACE FUNCTION public.shop_members_prevent_owner_identity_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
    IF OLD.role = 'owner' THEN
        IF NEW.role <> 'owner' THEN
            RAISE EXCEPTION
                'Owner membership % cannot be changed to role %',
                OLD.id,
                NEW.role
                USING ERRCODE = '23514',
                      CONSTRAINT = 'shop_owner_membership_protected';
        END IF;

        IF NEW.shop_id <> OLD.shop_id THEN
            RAISE EXCEPTION
                'Owner membership % cannot be moved from shop % to shop %',
                OLD.id,
                OLD.shop_id,
                NEW.shop_id
                USING ERRCODE = '23514',
                      CONSTRAINT = 'shop_owner_membership_protected';
        END IF;

        IF NOT NEW.is_active THEN
            RAISE EXCEPTION
                'Owner membership % cannot be deactivated (is_active must stay true)',
                OLD.id
                USING ERRCODE = '23514',
                      CONSTRAINT = 'shop_owner_membership_protected';
        END IF;
    END IF;

    RETURN NEW;
END;
$function$;

-- ------------------------------------------------------------
-- 5. Triggers
--
-- Constraint triggers are DEFERRABLE INITIALLY DEFERRED, so a valid owner
-- transfer can perform several statements before the final state is checked
-- at COMMIT. Existing constraints (UNIQUE owner_user_id, UNIQUE user_id,
-- partial unique owner index) remain immediate. Owner deactivation is also
-- rejected immediately by shop_members_protect_owner_update below.
-- ------------------------------------------------------------

-- Recreate triggers safely on repeated runs.
DROP TRIGGER IF EXISTS shops_owner_consistency_insert ON public.shops;
DROP TRIGGER IF EXISTS shops_owner_consistency_update ON public.shops;
DROP TRIGGER IF EXISTS shop_members_owner_consistency ON public.shop_members;
DROP TRIGGER IF EXISTS shop_members_protect_owner_delete ON public.shop_members;
DROP TRIGGER IF EXISTS shop_members_protect_owner_update ON public.shop_members;

-- Every inserted shop must end up with a matching owner membership.
CREATE CONSTRAINT TRIGGER shops_owner_consistency_insert
AFTER INSERT ON public.shops
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
EXECUTE FUNCTION public.shops_owner_consistency_check();

-- A changed canonical owner must have matching membership state at COMMIT.
CREATE CONSTRAINT TRIGGER shops_owner_consistency_update
AFTER UPDATE ON public.shops
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
EXECUTE FUNCTION public.shops_owner_consistency_check();

-- Owner membership inserts/updates/deletes are validated at COMMIT.
-- Cashier changes are ignored inside the function.
CREATE CONSTRAINT TRIGGER shop_members_owner_consistency
AFTER INSERT OR UPDATE OR DELETE ON public.shop_members
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
EXECUTE FUNCTION public.shop_members_owner_consistency_check();

-- Immediate protection against deleting the owner membership.
CREATE TRIGGER shop_members_protect_owner_delete
BEFORE DELETE ON public.shop_members
FOR EACH ROW
EXECUTE FUNCTION public.shop_members_prevent_owner_delete();

-- Immediate protection against demoting, moving, or deactivating the owner
-- membership. is_active is included so cashier activation changes still
-- bypass this trigger, while owner deactivation is rejected immediately.
CREATE TRIGGER shop_members_protect_owner_update
BEFORE UPDATE OF role, shop_id, is_active ON public.shop_members
FOR EACH ROW
EXECUTE FUNCTION public.shop_members_prevent_owner_identity_change();

COMMIT;
