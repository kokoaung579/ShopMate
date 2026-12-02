-- ============================================================
-- Rollback for migration 003
-- Removes only the RLS policies, supporting cashier identity trigger,
-- and helper functions created by:
--   database/migrations/003_shopmate_rls_policies.sql
--
-- This does not touch tables, columns, constraints, indexes, existing
-- triggers, existing functions, migration 001 objects, or migration 002
-- objects. RLS remains enabled on the three tables.
--
-- Policies are dropped before helper functions because policy expressions
-- depend on those functions. No CASCADE is used, so unexpected dependencies
-- cause the rollback to fail and roll back as a whole.
--
-- Safe to run more than once.
-- ============================================================

BEGIN;

-- ------------------------------------------------------------
-- 1. Drop policies
-- ------------------------------------------------------------

DROP POLICY IF EXISTS shopmate_profiles_select_own
    ON public.profiles;

DROP POLICY IF EXISTS shopmate_profiles_update_own
    ON public.profiles;

DROP POLICY IF EXISTS shopmate_shops_select_member
    ON public.shops;

DROP POLICY IF EXISTS shopmate_shops_insert_owner
    ON public.shops;

DROP POLICY IF EXISTS shopmate_shops_update_owner
    ON public.shops;

DROP POLICY IF EXISTS shopmate_shop_members_select_member
    ON public.shop_members;

DROP POLICY IF EXISTS shopmate_shop_members_insert_owner_cashier
    ON public.shop_members;

DROP POLICY IF EXISTS shopmate_shop_members_update_owner_cashier
    ON public.shop_members;

DROP POLICY IF EXISTS shopmate_shop_members_delete_owner_cashier
    ON public.shop_members;

-- ------------------------------------------------------------
-- 2. Drop supporting trigger and helper functions
-- ------------------------------------------------------------

DROP TRIGGER IF EXISTS shopmate_protect_cashier_identity
    ON public.shop_members;

DROP FUNCTION IF EXISTS public.shopmate_protect_cashier_identity();

DROP FUNCTION IF EXISTS public.shopmate_is_shop_owner(UUID);

DROP FUNCTION IF EXISTS public.shopmate_is_shop_member(UUID);

COMMIT;

-- ============================================================
-- Post-rollback verification (not executed by this rollback)
--
-- SELECT schemaname, tablename, policyname
--   FROM pg_catalog.pg_policies
--  WHERE schemaname = 'public'
--    AND tablename IN ('profiles', 'shops', 'shop_members')
--    AND policyname LIKE 'shopmate_%';
--
-- SELECT p.oid::regprocedure AS function_signature
--   FROM pg_catalog.pg_proc AS p
--   JOIN pg_catalog.pg_namespace AS n ON n.oid = p.pronamespace
--  WHERE n.nspname = 'public'
--    AND p.proname LIKE 'shopmate_%';
--
-- SELECT tgname
--   FROM pg_catalog.pg_trigger
--  WHERE tgrelid = 'public.shop_members'::regclass
--    AND tgname = 'shopmate_protect_cashier_identity';
--
-- All three queries should return no rows after rollback.
-- ============================================================
