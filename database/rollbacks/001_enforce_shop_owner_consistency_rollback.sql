-- ============================================================
-- Rollback for migration 001
-- Removes only the objects created by:
--   database/migrations/001_enforce_shop_owner_consistency.sql
--
-- This does not touch existing tables, constraints, on_shop_created,
-- add_shop_owner_as_member(), handle_new_user(), or the schema backup.
-- Safe to run more than once.
-- ============================================================

BEGIN;

DROP TRIGGER IF EXISTS shops_owner_consistency_insert
    ON public.shops;

DROP TRIGGER IF EXISTS shops_owner_consistency_update
    ON public.shops;

DROP TRIGGER IF EXISTS shop_members_owner_consistency
    ON public.shop_members;

DROP TRIGGER IF EXISTS shop_members_protect_owner_delete
    ON public.shop_members;

DROP TRIGGER IF EXISTS shop_members_protect_owner_update
    ON public.shop_members;

-- Trigger functions must be dropped after their triggers.
DROP FUNCTION IF EXISTS public.shops_owner_consistency_check();

DROP FUNCTION IF EXISTS public.shop_members_owner_consistency_check();

DROP FUNCTION IF EXISTS public.shop_members_prevent_owner_delete();

DROP FUNCTION IF EXISTS public.shop_members_prevent_owner_identity_change();

-- Shared helper has no trigger dependency, so it is dropped last.
DROP FUNCTION IF EXISTS public.assert_shop_owner_consistent(UUID);

COMMIT;
