-- ============================================================
-- ShopMate migration 003
-- Row Level Security policies for profiles, shops, shop_members
--
-- Assumes:
--   * RLS is already enabled on all three tables (checked below).
--   * Supabase Auth is the identity source; auth.uid() identifies the caller.
--   * Existing table privileges are left unchanged. This migration adds RLS
--     policies, two policy helper functions, and one supporting cashier
--     identity trigger.
--   * service_role bypasses RLS by design and is not restricted here.
--
-- Not modified:
--   * tables, columns, constraints, indexes, or existing triggers
--   * handle_new_user(), add_shop_owner_as_member(), on_shop_created
--   * migration 001 and migration 002 objects or permissions
--
-- Apply as postgres (or another role that owns the tables and can create
-- SECURITY DEFINER functions owned by postgres).
-- ============================================================

BEGIN;

-- ------------------------------------------------------------
-- 0. Preflight
--
-- RLS must already be enabled. If it is not, fail instead of installing
-- policies that would silently not protect the tables.
-- ------------------------------------------------------------

DO LANGUAGE plpgsql $preflight$
DECLARE
    v_enabled_count integer;
BEGIN
    SELECT count(*)
    INTO v_enabled_count
    FROM pg_catalog.pg_class AS c
    JOIN pg_catalog.pg_namespace AS n
      ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relname IN ('profiles', 'shops', 'shop_members')
      AND c.relrowsecurity;

    IF v_enabled_count <> 3 THEN
        RAISE EXCEPTION
            'RLS must be enabled on public.profiles, public.shops, and public.shop_members before applying migration 003'
            USING ERRCODE = '55000';
    END IF;
END;
$preflight$;

-- ------------------------------------------------------------
-- 1. Helper functions
--
-- These helpers avoid recursive RLS references between shops and
-- shop_members. They are SECURITY DEFINER, owned by postgres, with an
-- empty search_path and row_security = off, so a misconfigured owner
-- fails loudly instead of silently reading no rows.
--
-- Each helper uses auth.uid() and returns only a boolean. The EXECUTE
-- grants are limited to authenticated because only RLS policy evaluation
-- needs them. anon, PUBLIC, and service_role do not need direct access.
-- service_role bypasses RLS and therefore does not call these helpers.
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.shopmate_is_shop_member(
    p_shop_id UUID
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
SET row_security = off
AS $function$
    SELECT EXISTS (
        SELECT 1
        FROM public.shop_members AS m
        WHERE m.shop_id = p_shop_id
          AND m.user_id = auth.uid()
          AND m.is_active
    );
$function$;

ALTER FUNCTION public.shopmate_is_shop_member(UUID) OWNER TO postgres;

CREATE OR REPLACE FUNCTION public.shopmate_is_shop_owner(
    p_shop_id UUID
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
SET row_security = off
AS $function$
    SELECT EXISTS (
        SELECT 1
        FROM public.shops AS s
        WHERE s.id = p_shop_id
          AND s.owner_user_id = auth.uid()
    );
$function$;

ALTER FUNCTION public.shopmate_is_shop_owner(UUID) OWNER TO postgres;

-- Minimal EXECUTE grants for the policy helpers.
REVOKE ALL ON FUNCTION public.shopmate_is_shop_member(UUID)
    FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.shopmate_is_shop_member(UUID)
    TO authenticated;

REVOKE ALL ON FUNCTION public.shopmate_is_shop_owner(UUID)
    FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.shopmate_is_shop_owner(UUID)
    TO authenticated;

-- ------------------------------------------------------------
-- 2. Supporting cashier identity guard
--
-- RLS policies can compare the old row in USING and the new row in
-- WITH CHECK, but they cannot compare OLD and NEW directly. A BEFORE
-- UPDATE trigger is therefore used to keep cashier identity fields
-- immutable for JWT-backed clients.
--
-- Owner rows are deliberately skipped: migration 001 already protects
-- owner role/shop_id/is_active and supports a controlled owner transfer.
-- service_role and direct postgres sessions have no auth.uid() and remain
-- able to perform trusted backend operations.
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.shopmate_protect_cashier_identity()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
    -- Trusted backend sessions (service_role, postgres) have no JWT uid.
    IF auth.uid() IS NULL THEN
        RETURN NEW;
    END IF;

    -- Owner rows are handled by migration 001.
    IF OLD.role <> 'cashier' THEN
        RETURN NEW;
    END IF;

    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.shop_id IS DISTINCT FROM OLD.shop_id
       OR NEW.user_id IS DISTINCT FROM OLD.user_id
       OR NEW.role IS DISTINCT FROM OLD.role
    THEN
        RAISE EXCEPTION
            'Cashier membership identity fields cannot be changed by clients'
            USING ERRCODE = '23514',
                  CONSTRAINT = 'shop_members_client_identity_immutable';
    END IF;

    RETURN NEW;
END;
$function$;

ALTER FUNCTION public.shopmate_protect_cashier_identity()
    OWNER TO postgres;

DROP TRIGGER IF EXISTS shopmate_protect_cashier_identity
    ON public.shop_members;

CREATE TRIGGER shopmate_protect_cashier_identity
BEFORE UPDATE OF id, shop_id, user_id, role
ON public.shop_members
FOR EACH ROW
EXECUTE FUNCTION public.shopmate_protect_cashier_identity();

-- Trigger functions do not need EXECUTE at runtime. Keep direct calls
-- closed while preserving the trigger itself.
REVOKE ALL ON FUNCTION public.shopmate_protect_cashier_identity()
    FROM PUBLIC, anon, authenticated, service_role;

-- ------------------------------------------------------------
-- 3. profiles
--
-- Users can read and update only their own row. There is deliberately
-- no INSERT policy: handle_new_user() remains the only profile creator.
-- There is deliberately no DELETE policy: clients cannot delete profiles.
-- RLS is row-level, not column-level; the WITH CHECK keeps id fixed so a
-- user cannot target another user's row by changing id.
-- ------------------------------------------------------------

DROP POLICY IF EXISTS shopmate_profiles_select_own ON public.profiles;

CREATE POLICY shopmate_profiles_select_own
ON public.profiles
FOR SELECT
TO authenticated
USING (id = (SELECT auth.uid()));

DROP POLICY IF EXISTS shopmate_profiles_update_own ON public.profiles;

CREATE POLICY shopmate_profiles_update_own
ON public.profiles
FOR UPDATE
TO authenticated
USING (id = (SELECT auth.uid()))
WITH CHECK (id = (SELECT auth.uid()));

-- ------------------------------------------------------------
-- 4. shops
--
-- SELECT: canonical owner or active member of that shop.
-- INSERT: the caller must be the canonical owner.
-- UPDATE: only the canonical owner; WITH CHECK keeps owner_user_id fixed
--         so clients cannot transfer ownership or bypass the owner
--         consistency checks in migration 001.
-- DELETE: intentionally not allowed for authenticated clients. See the
--         deletion decision below.
-- ------------------------------------------------------------

DROP POLICY IF EXISTS shopmate_shops_select_member ON public.shops;

CREATE POLICY shopmate_shops_select_member
ON public.shops
FOR SELECT
TO authenticated
USING (
    owner_user_id = (SELECT auth.uid())
    OR public.shopmate_is_shop_member(id)
);

DROP POLICY IF EXISTS shopmate_shops_insert_owner ON public.shops;

CREATE POLICY shopmate_shops_insert_owner
ON public.shops
FOR INSERT
TO authenticated
WITH CHECK (owner_user_id = (SELECT auth.uid()));

DROP POLICY IF EXISTS shopmate_shops_update_owner ON public.shops;

CREATE POLICY shopmate_shops_update_owner
ON public.shops
FOR UPDATE
TO authenticated
USING (owner_user_id = (SELECT auth.uid()))
WITH CHECK (owner_user_id = (SELECT auth.uid()));

-- Deletion decision: no shops DELETE policy is created.
--
-- Authenticated owners therefore cannot delete a shop through the client
-- or PostgREST. service_role can still delete because it bypasses RLS.
-- This is the safer default: deleting a shop cascades to shop_members,
-- frees the unique owner_user_id, and is irreversible. The schema has no
-- soft-delete or audit trail, so accidental client deletion would destroy
-- membership data. If owner deletion is later required, add a reviewed
-- policy such as:
--   CREATE POLICY shopmate_shops_delete_owner
--   ON public.shops FOR DELETE TO authenticated
--   USING (owner_user_id = (SELECT auth.uid()));
-- only after confirming backup, cascade, and audit requirements.

-- ------------------------------------------------------------
-- 5. shop_members
--
-- SELECT: active members can see all memberships in their shop.
-- INSERT: only the shop's canonical owner, only cashier rows, never self.
-- UPDATE: only the shop's canonical owner, only cashier rows. The
--         supporting trigger above keeps id, shop_id, user_id, and role
--         unchanged for client requests, so a client cannot move a
--         membership to another shop or reassign it.
-- DELETE: only the shop's canonical owner, only cashier rows.
--
-- Owner memberships are never writable through these policies. The
-- on_shop_created trigger still creates them because
-- add_shop_owner_as_member() is SECURITY DEFINER and owned by postgres,
-- which bypasses RLS. Migration 001 remains the owner-integrity backstop.
-- ------------------------------------------------------------

DROP POLICY IF EXISTS shopmate_shop_members_select_member
    ON public.shop_members;

CREATE POLICY shopmate_shop_members_select_member
ON public.shop_members
FOR SELECT
TO authenticated
USING (public.shopmate_is_shop_member(shop_id));

DROP POLICY IF EXISTS shopmate_shop_members_insert_owner_cashier
    ON public.shop_members;

CREATE POLICY shopmate_shop_members_insert_owner_cashier
ON public.shop_members
FOR INSERT
TO authenticated
WITH CHECK (
    public.shopmate_is_shop_owner(shop_id)
    AND role = 'cashier'
    AND user_id <> (SELECT auth.uid())
);

DROP POLICY IF EXISTS shopmate_shop_members_update_owner_cashier
    ON public.shop_members;

CREATE POLICY shopmate_shop_members_update_owner_cashier
ON public.shop_members
FOR UPDATE
TO authenticated
USING (
    public.shopmate_is_shop_owner(shop_id)
    AND role = 'cashier'
)
WITH CHECK (
    public.shopmate_is_shop_owner(shop_id)
    AND role = 'cashier'
    AND user_id <> (SELECT auth.uid())
);

DROP POLICY IF EXISTS shopmate_shop_members_delete_owner_cashier
    ON public.shop_members;

CREATE POLICY shopmate_shop_members_delete_owner_cashier
ON public.shop_members
FOR DELETE
TO authenticated
USING (
    public.shopmate_is_shop_owner(shop_id)
    AND role = 'cashier'
);

COMMIT;

-- ============================================================
-- Post-apply verification (not executed by this migration)
--
-- SELECT schemaname, tablename, policyname, cmd, roles
--   FROM pg_catalog.pg_policies
--  WHERE schemaname = 'public'
--    AND tablename IN ('profiles', 'shops', 'shop_members')
--  ORDER BY tablename, policyname;
--
-- Confirm:
--   * profiles has SELECT and UPDATE policies only.
--   * shops has SELECT, INSERT, and UPDATE policies; no DELETE policy.
--   * shop_members has SELECT, INSERT, UPDATE, and DELETE policies.
--   * every policy applies to authenticated, not anon or PUBLIC.
--
-- Also confirm the trigger and its function:
--
-- SELECT tgname, tgenabled
--   FROM pg_catalog.pg_trigger
--  WHERE tgrelid = 'public.shop_members'::regclass
--    AND tgname = 'shopmate_protect_cashier_identity';
--
-- SELECT p.oid::regprocedure AS function_signature, p.proacl
--   FROM pg_catalog.pg_proc AS p
--   JOIN pg_catalog.pg_namespace AS n ON n.oid = p.pronamespace
--  WHERE n.nspname = 'public'
--    AND p.proname LIKE 'shopmate_%'
--  ORDER BY function_signature::text;
--
-- Expected helper ACLs:
--   * shopmate_is_shop_member: authenticated has EXECUTE.
--   * shopmate_is_shop_owner: authenticated has EXECUTE.
--   * shopmate_protect_cashier_identity: only the owner has implicit
--     EXECUTE; anon, authenticated, PUBLIC, and service_role do not.
-- postgres remains the owner of all three functions.
--
-- ============================================================
-- Residual considerations (static review, not enforced here)
--
--   * Table-level privileges are unchanged. Supabase's default grants are
--     not governed by RLS (for example TRUNCATE and REFERENCES). PostgREST
--     does not expose those commands, but a direct database connection as
--     anon/authenticated could use them. Tighten table grants separately
--     if direct connections are in scope.
--   * RLS does not apply to table owners or roles with BYPASSRLS
--     (service_role), by design.
--   * Owner transfer is now a trusted backend operation. Clients cannot
--     change shops.owner_user_id or the owner membership row. Perform a
--     transfer with service_role or a postgres session using the single
--     transaction shape documented in migration 001.
--   * shopmate_is_shop_member and shopmate_is_shop_owner are callable by
--     authenticated users as PostgREST RPCs. They reveal only booleans
--     about the caller, and EXECUTE is required for RLS evaluation.
-- ============================================================
