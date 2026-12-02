-- ============================================================
-- Rollback for migration 002
-- Restores the EXECUTE ACLs captured before permission hardening.
--
-- The inspected pre-migration state was:
--   * assert_shop_owner_consistent(UUID):
--       anon, authenticated, service_role
--       (no PUBLIC entry)
--   * the other four functions:
--       anon, authenticated, service_role
--       plus PUBLIC
--
-- Ownership is not changed. postgres remains the owner, so its owner
-- privileges are preserved automatically.
--
-- This rollback only changes function privileges. It does not modify
-- function definitions, triggers, tables, indexes, constraints, RLS
-- policies, or existing migrations.
--
-- Run as postgres (the function owner) or as a role with grant option on
-- the functions. Safe to run more than once.
-- ============================================================

BEGIN;

-- ------------------------------------------------------------
-- 1. Shared helper
--
-- Restore direct role grants without recreating a PUBLIC entry.
-- ------------------------------------------------------------

GRANT EXECUTE
    ON FUNCTION public.assert_shop_owner_consistent(UUID)
    TO anon, authenticated, service_role;

-- ------------------------------------------------------------
-- 2. Trigger functions
--
-- Restore the direct role grants and the PUBLIC entry.
-- ------------------------------------------------------------

GRANT EXECUTE
    ON FUNCTION public.shops_owner_consistency_check()
    TO anon, authenticated, service_role, PUBLIC;

GRANT EXECUTE
    ON FUNCTION public.shop_members_owner_consistency_check()
    TO anon, authenticated, service_role, PUBLIC;

GRANT EXECUTE
    ON FUNCTION public.shop_members_prevent_owner_delete()
    TO anon, authenticated, service_role, PUBLIC;

GRANT EXECUTE
    ON FUNCTION public.shop_members_prevent_owner_identity_change()
    TO anon, authenticated, service_role, PUBLIC;

COMMIT;

-- ============================================================
-- Post-rollback verification (not executed by this rollback)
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
-- Confirm assert_shop_owner_consistent has no PUBLIC entry and the other
-- four do.
-- ============================================================
