
-- ============================================
-- ShopMate Database Schema Backup
-- Date: 2026-12-02
-- Database: Supabase PostgreSQL
-- Existing tables: profiles, shops, shop_members
-- ============================================

-- 1. PROFILES
CREATE TABLE IF NOT EXISTS public.profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    full_name TEXT,
    phone TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 2. SHOPS
CREATE TABLE IF NOT EXISTS public.shops (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    owner_user_id UUID NOT NULL UNIQUE
        REFERENCES auth.users(id) ON DELETE RESTRICT,
    shop_name TEXT NOT NULL,
    phone TEXT,
    address TEXT,
    currency VARCHAR NOT NULL DEFAULT 'MMK',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 3. SHOP MEMBERS
CREATE TABLE IF NOT EXISTS public.shop_members (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    shop_id UUID NOT NULL
        REFERENCES public.shops(id) ON DELETE CASCADE,
    user_id UUID NOT NULL UNIQUE
        REFERENCES auth.users(id) ON DELETE CASCADE,
    role TEXT NOT NULL CHECK (role IN ('owner', 'cashier')),
    is_active BOOLEAN NOT NULL DEFAULT true,
    joined_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (shop_id, user_id)
);

-- 4. INDEXES
CREATE UNIQUE INDEX IF NOT EXISTS one_owner_per_shop
ON public.shop_members (shop_id)
WHERE role = 'owner';

-- 5. ENABLE ROW LEVEL SECURITY
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shops ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shop_members ENABLE ROW LEVEL SECURITY;

-- ============================================
-- END OF CURRENT SCHEMA BACKUP
-- ============================================

-- ============================================
-- 6. FUNCTIONS
-- ============================================

-- Automatically create profile after user signup
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
    INSERT INTO public.profiles (id, full_name)
    VALUES (
        NEW.id,
        NEW.raw_user_meta_data ->> 'full_name'
    );

    RETURN NEW;
END;
$function$;


-- Automatically add shop owner as a shop member
CREATE OR REPLACE FUNCTION public.add_shop_owner_as_member()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
    INSERT INTO public.shop_members (shop_id, user_id, role)
    VALUES (NEW.id, NEW.owner_user_id, 'owner');

    RETURN NEW;
END;
$function$;


-- ============================================
-- 7. TRIGGERS
-- ============================================

-- Auth user signup trigger
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;

CREATE TRIGGER on_auth_user_created
AFTER INSERT ON auth.users
FOR EACH ROW
EXECUTE FUNCTION public.handle_new_user();


-- Shop creation trigger
DROP TRIGGER IF EXISTS on_shop_created ON public.shops;

CREATE TRIGGER on_shop_created
AFTER INSERT ON public.shops
FOR EACH ROW
EXECUTE FUNCTION public.add_shop_owner_as_member();


-- ============================================
-- END OF FUNCTIONS AND TRIGGERS
-- ============================================

-- ============================================
-- 8. ROW LEVEL SECURITY STATUS
-- ============================================

-- RLS is enabled on all existing ShopMate tables.
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shops ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shop_members ENABLE ROW LEVEL SECURITY;

-- Current status as of 2026-12-02:
-- profiles:  RLS enabled, no policies
-- shops:     RLS enabled, no policies
-- shop_members: RLS enabled, no policies
--
-- IMPORTANT:
-- No RLS policies have been created yet.
-- Do not expose these tables through the client
-- until appropriate policies are implemented.

-- ============================================
-- END OF SHOPMATE SECURITY STATUS
-- ============================================

-- ============================================
-- 9. FUNCTION PERMISSIONS - CURRENT INVENTORY
-- Date: 2026-12-02
-- ============================================

-- Both functions currently have EXECUTE permission
-- for anon, authenticated, service_role and postgres.
--
-- Recommended future hardening:
-- Revoke direct EXECUTE from PUBLIC, anon,
-- and authenticated.
--
-- Do not apply permission changes until reviewed.

-- ============================================
-- END OF PERMISSION INVENTORY
-- ============================================
