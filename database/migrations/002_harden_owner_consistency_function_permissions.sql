-- ============================================================
-- ShopMate migration 002
-- Harden EXECUTE privileges on owner-consistency functions
--
-- These five functions are internal integrity helpers:
--   * assert_shop_owner_consistent(UUID) is called by the trigger functions
--   * the other four functions are invoked by table triggers
--
-- They are not client RPCs. Direct EXECUTE is revoked from every
-- application-facing role:
--   * PUBLIC
--   * anon
--   * authenticated
--   * service_role
--
-- This migration only changes function privileges. It does not modify:
--   * function definitions or ownership (postgres keeps ownership)
--   * triggers
--   * tables, indexes, constraints, or RLS policies
--   * existing migrations
--
-- Trigger execution continues to work: PostgreSQL checks EXECUTE when a
-- trigger is created, not each time it fires, and the SECURITY DEFINER
-- trigger functions run as their owner (postgres). postgres also retains
-- owner privileges on assert_shop_owner_consistent(UUID).
--
-- Apply only after reviewing the current ACL inspection. The rollback file
-- restores the inspected ACL shape, which is not identical for all five
-- functions.
--
-- Apply as postgres (the function owner) or as a role that owns the
-- functions / has grant option on them. The migration is all-or-nothing.
-- ============================================================

BEGIN;

-- ------------------------------------------------------------
-- 1. Shared helper
--
-- Current ACL has direct grants to anon, authenticated, and service_role,
-- with no PUBLIC entry.
-- ------------------------------------------------------------

REVOKE EXECUTE
    ON FUNCTION public.assert_shop_owner_consistent(UUID)
    FROM PUBLIC, anon, authenticated, service_role;

-- ------------------------------------------------------------
-- 2. Trigger functions
--
-- Current ACL has direct grants to anon, authenticated, and service_role,
-- plus a PUBLIC entry for these four functions.
-- ------------------------------------------------------------

REVOKE EXECUTE
    ON FUNCTION public.shops_owner_consistency_check()
    FROM PUBLIC, anon, authenticated, service_role;

REVOKE EXECUTE
    ON FUNCTION public.shop_members_owner_consistency_check()
    FROM PUBLIC, anon, authenticated, service_role;

REVOKE EXECUTE
    ON FUNCTION public.shop_members_prevent_owner_delete()
    FROM PUBLIC, anon, authenticated, service_role;

REVOKE EXECUTE
    ON FUNCTION public.shop_members_prevent_owner_identity_change()
    FROM PUBLIC, anon, authenticated, service_role;

COMMIT;

-- ============================================================
-- Post-apply verification (not executed by this migration)
--
-- Review the resulting ACLs before declaring the change complete:
--
-- SELECT p.oid::regprocedure AS function_signature,
--        p.proacl
--   FROM pg_proc AS p
--   JOIN pg_namespace AS n
--     ON n.oid = p.pronamespace
--  WHERE n.nspname = 'public'
--    AND p.oid IN (
--        'public.assert_shop_owner_consistent(uuid)'::regprocedure,
--        'public.shops_owner_consistency_check()'::regprocedure,
--        'public.shop_members_owner_consistency_check()'::regprocedure,
--        'public.shop_members_prevent_owner_delete()'::regprocedure,
--        'public.shop_members_prevent_owner_identity_change()'::regprocedure
--    )
--  ORDER BY function_signature::text;
--
-- Expected: no anon, authenticated, service_role, or PUBLIC EXECUTE
-- entries remain. An explicit postgres entry may remain from migration 001;
-- that is expected because postgres ownership must be preserved.
-- A NULL proacl means the default ACL is in effect; it is not expected here
-- because these functions have had explicit grants.
-- ============================================================
