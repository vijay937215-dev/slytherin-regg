-- ============================================================================
-- SLYTHERIN'27 - WIE TECHNICAL EVENTS
-- Jeppiaar Engineering College | Venue: CSE Lab
-- Complete Supabase Database, Storage, Triggers & Row-Level Security (RLS)
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- ============================================================================
-- 1. TABLES
-- ============================================================================

-- TABLE 1: admin_users
CREATE TABLE IF NOT EXISTS public.admin_users (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID UNIQUE NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    email TEXT UNIQUE NOT NULL,
    role TEXT NOT NULL DEFAULT 'admin' CHECK (role IN ('admin', 'super_admin')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- TABLE 2: event_settings
CREATE TABLE IF NOT EXISTS public.event_settings (
    id INTEGER PRIMARY KEY DEFAULT 1 CHECK (id = 1),
    ieee_fee INTEGER NOT NULL DEFAULT 300 CHECK (ieee_fee >= 0),
    non_ieee_fee INTEGER NOT NULL DEFAULT 400 CHECK (non_ieee_fee >= 0),
    fee_basis TEXT NOT NULL DEFAULT 'per_team' CHECK (fee_basis IN ('per_participant', 'per_team')),
    allow_event_selection BOOLEAN NOT NULL DEFAULT TRUE,
    whatsapp_group_link TEXT NOT NULL DEFAULT 'https://chat.whatsapp.com/ILuM1YVqMO0w0dDFixKCF',
    registration_open BOOLEAN NOT NULL DEFAULT TRUE,
    qr_image_url TEXT NOT NULL DEFAULT './assets/vijay-upi-qr.png',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO public.event_settings (
    id, ieee_fee, non_ieee_fee, fee_basis, allow_event_selection, whatsapp_group_link, registration_open, qr_image_url
) VALUES (
    1, 300, 400, 'per_team', TRUE, 'https://chat.whatsapp.com/ILuM1YVqMO0w0dDFixKCF', TRUE, './assets/vijay-upi-qr.png'
) ON CONFLICT (id) DO NOTHING;

-- TABLE 3: registrations
CREATE TABLE IF NOT EXISTS public.registrations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    registration_number TEXT UNIQUE NOT NULL,
    team_name TEXT NOT NULL,
    department TEXT NOT NULL,
    college_name TEXT NOT NULL,
    team_leader_name TEXT NOT NULL,
    team_leader_contact TEXT NOT NULL,
    second_member_name TEXT,
    second_member_contact TEXT,
    selected_event TEXT NOT NULL DEFAULT 'All Events',
    is_ieee_member BOOLEAN NOT NULL DEFAULT FALSE,
    ieee_membership_id TEXT,
    ieee_verification_status TEXT NOT NULL DEFAULT 'Not Applicable'
        CHECK (ieee_verification_status IN ('Not Applicable', 'Pending', 'Verified', 'Rejected')),
    payment_amount INTEGER NOT NULL CHECK (payment_amount >= 0),
    transaction_id TEXT NOT NULL,
    payment_screenshot_url TEXT NOT NULL,
    payment_status TEXT NOT NULL DEFAULT 'Pending'
        CHECK (payment_status IN ('Pending', 'Verified', 'Rejected')),
    registration_status TEXT NOT NULL DEFAULT 'Pending'
        CHECK (registration_status IN ('Pending', 'Approved', 'Rejected')),
    rejection_reason TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- 2. BACKEND VALIDATION FUNCTIONS & TRIGGERS
-- ============================================================================

-- Check if current authenticated user is an authorized admin
CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.admin_users
        WHERE user_id = auth.uid()
    );
$$;

-- Enforce safe defaults, registration availability, and duplicate prevention on INSERT
CREATE OR REPLACE FUNCTION public.enforce_registration_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_open BOOLEAN;
BEGIN
    SELECT registration_open INTO v_open FROM public.event_settings WHERE id = 1;
    IF COALESCE(v_open, TRUE) = FALSE THEN
        RAISE EXCEPTION 'Registrations are currently closed by the organizer.';
    END IF;

    -- Prevent duplicate registrations with same team name or contact numbers (unless previously rejected)
    IF EXISTS (
        SELECT 1 FROM public.registrations r
        WHERE r.registration_status IN ('Pending', 'Approved')
          AND (
              LOWER(TRIM(r.team_name)) = LOWER(TRIM(NEW.team_name))
              OR TRIM(r.team_leader_contact) = TRIM(NEW.team_leader_contact)
              OR (NEW.second_member_contact IS NOT NULL AND TRIM(NEW.second_member_contact) <> '' AND (
                  TRIM(r.team_leader_contact) = TRIM(NEW.second_member_contact)
                  OR TRIM(COALESCE(r.second_member_contact, '')) = TRIM(NEW.second_member_contact)
              ))
          )
    ) THEN
        RAISE EXCEPTION 'Duplicate registration detected: A registration with this team name or contact number already exists.';
    END IF;

    -- Force initial pending statuses (participants cannot spoof approval)
    NEW.payment_status := 'Pending';
    NEW.registration_status := 'Pending';
    NEW.rejection_reason := NULL;

    IF NEW.is_ieee_member THEN
        IF NEW.ieee_membership_id IS NULL OR LENGTH(TRIM(NEW.ieee_membership_id)) = 0 THEN
            RAISE EXCEPTION 'IEEE Membership ID is required when is_ieee_member is true.';
        END IF;
        NEW.ieee_verification_status := 'Pending';
    ELSE
        NEW.ieee_membership_id := NULL;
        NEW.ieee_verification_status := 'Not Applicable';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_enforce_registration_insert ON public.registrations;
CREATE TRIGGER trg_enforce_registration_insert
    BEFORE INSERT ON public.registrations
    FOR EACH ROW
    EXECUTE FUNCTION public.enforce_registration_insert();

-- Enforce backend approval rules on UPDATE
CREATE OR REPLACE FUNCTION public.enforce_registration_update()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF NEW.registration_status = 'Approved' THEN
        IF NEW.payment_status <> 'Verified' THEN
            RAISE EXCEPTION 'Cannot approve registration: payment must be Verified first.';
        END IF;
        IF NEW.is_ieee_member AND NEW.ieee_verification_status <> 'Verified' THEN
            RAISE EXCEPTION 'Cannot approve registration: IEEE membership must be Verified first.';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_enforce_registration_update ON public.registrations;
CREATE TRIGGER trg_enforce_registration_update
    BEFORE UPDATE ON public.registrations
    FOR EACH ROW
    EXECUTE FUNCTION public.enforce_registration_update();

-- Update timestamp on event_settings update
CREATE OR REPLACE FUNCTION public.update_event_settings_timestamp()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := NOW();
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_event_settings_updated_at ON public.event_settings;
CREATE TRIGGER trg_event_settings_updated_at
    BEFORE UPDATE ON public.event_settings
    FOR EACH ROW
    EXECUTE FUNCTION public.update_event_settings_timestamp();

-- ============================================================================
-- 3. ROW LEVEL SECURITY (RLS) POLICIES
-- ============================================================================

ALTER TABLE public.registrations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.admin_users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.event_settings ENABLE ROW LEVEL SECURITY;

-- registrations policies
DROP POLICY IF EXISTS "Public can submit registration" ON public.registrations;
CREATE POLICY "Public can submit registration"
    ON public.registrations
    FOR INSERT
    TO anon, authenticated
    WITH CHECK (true);

DROP POLICY IF EXISTS "Admins can view all registrations" ON public.registrations;
CREATE POLICY "Admins can view all registrations"
    ON public.registrations
    FOR SELECT
    TO authenticated
    USING (public.is_admin());

DROP POLICY IF EXISTS "Admins can update registrations" ON public.registrations;
CREATE POLICY "Admins can update registrations"
    ON public.registrations
    FOR UPDATE
    TO authenticated
    USING (public.is_admin())
    WITH CHECK (public.is_admin());

DROP POLICY IF EXISTS "Admins can delete registrations" ON public.registrations;
CREATE POLICY "Admins can delete registrations"
    ON public.registrations
    FOR DELETE
    TO authenticated
    USING (public.is_admin());

-- admin_users policies (no public registration or enumeration)
DROP POLICY IF EXISTS "Admins can view own admin record" ON public.admin_users;
CREATE POLICY "Admins can view own admin record"
    ON public.admin_users
    FOR SELECT
    TO authenticated
    USING (user_id = auth.uid() AND public.is_admin());

-- event_settings policies
DROP POLICY IF EXISTS "Public can read event settings" ON public.event_settings;
CREATE POLICY "Public can read event settings"
    ON public.event_settings
    FOR SELECT
    TO anon, authenticated
    USING (true);

DROP POLICY IF EXISTS "Admins can update event settings" ON public.event_settings;
CREATE POLICY "Admins can update event settings"
    ON public.event_settings
    FOR UPDATE
    TO authenticated
    USING (public.is_admin())
    WITH CHECK (public.is_admin());

-- ============================================================================
-- 4. STORAGE BUCKETS & POLICIES
-- ============================================================================

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
    'payment-screenshots',
    'payment-screenshots',
    false,
    10485760,
    ARRAY['image/jpeg', 'image/png', 'application/pdf']
) ON CONFLICT (id) DO NOTHING;

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
    'event-assets',
    'event-assets',
    true,
    10485760,
    ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/svg+xml']
) ON CONFLICT (id) DO NOTHING;

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
    'official-qr',
    'official-qr',
    true,
    5242880,
    ARRAY['image/jpeg', 'image/png', 'image/webp']
) ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS "Public can upload payment screenshots" ON storage.objects;
CREATE POLICY "Public can upload payment screenshots"
    ON storage.objects
    FOR INSERT
    TO anon, authenticated
    WITH CHECK (bucket_id = 'payment-screenshots');

DROP POLICY IF EXISTS "Admins can view payment screenshots" ON storage.objects;
CREATE POLICY "Admins can view payment screenshots"
    ON storage.objects
    FOR SELECT
    TO authenticated
    USING (bucket_id = 'payment-screenshots' AND public.is_admin());

DROP POLICY IF EXISTS "Admins can delete payment screenshots" ON storage.objects;
CREATE POLICY "Admins can delete payment screenshots"
    ON storage.objects
    FOR DELETE
    TO authenticated
    USING (bucket_id = 'payment-screenshots' AND public.is_admin());

DROP POLICY IF EXISTS "Public can view event assets and QR" ON storage.objects;
CREATE POLICY "Public can view event assets and QR"
    ON storage.objects
    FOR SELECT
    TO anon, authenticated
    USING (bucket_id IN ('event-assets', 'official-qr'));

DROP POLICY IF EXISTS "Admins can manage event assets and QR" ON storage.objects;
CREATE POLICY "Admins can manage event assets and QR"
    ON storage.objects
    FOR ALL
    TO authenticated
    USING (bucket_id IN ('event-assets', 'official-qr') AND public.is_admin())
    WITH CHECK (bucket_id IN ('event-assets', 'official-qr') AND public.is_admin());

-- ============================================================================
-- 5. POST-SETUP: ADD YOUR FIRST ADMIN USER
-- ============================================================================
-- 1. Create a user in Supabase Dashboard -> Authentication -> Users
-- 2. Copy their User UID and run:
--    INSERT INTO public.admin_users (user_id, email, role)
--    VALUES ('<USER-UUID-HERE>', 'admin@jeppiaar.edu', 'super_admin');
