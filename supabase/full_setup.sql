-- ============================================================================
-- OUDERAPP — FULL SETUP FOR A NEW, EMPTY SUPABASE PROJECT (generated)
-- = schema.sql (baseline) + all migrations in order. Run ONCE in SQL Editor.
-- NEVER run this on a project that already has data.
-- ============================================================================

-- ===== PART 0: schema.sql (baseline) =====
-- ==============================================================================
-- Ouderschap & Co — Complete Master Database Schema
-- Ready for New Supabase Projects (Single execution in Supabase SQL Editor)
-- Includes: All Tables, Constraints, Storage Buckets & Policies, RPC Functions,
-- Indexes, Row Level Security, and Supabase Auth Synchronization.
-- ==============================================================================

-- 1. Enable cryptographic functions for UUIDs & password hashing
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ==============================================================================
-- 2. CORE DATABASE TABLES
-- ==============================================================================

-- A. Profiles Table (Master User Entity)
CREATE TABLE IF NOT EXISTS public.profiles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email TEXT UNIQUE,
  password TEXT,
  name TEXT NOT NULL DEFAULT 'Gebruiker',
  avatar_url TEXT,
  usage_mode TEXT NOT NULL DEFAULT 'together' CHECK (usage_mode IN ('together', 'solo', 'caregiver')),
  is_verified BOOLEAN NOT NULL DEFAULT false,
  verification_code TEXT,
  session_token TEXT,
  onboarding_completed BOOLEAN NOT NULL DEFAULT false,
  last_login_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Ensure all columns exist in case table already exists
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS email TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS password TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS name TEXT DEFAULT 'Gebruiker';
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS avatar_url TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS usage_mode TEXT DEFAULT 'together';
ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS profiles_usage_mode_check;
ALTER TABLE public.profiles ADD CONSTRAINT profiles_usage_mode_check CHECK (usage_mode IN ('together', 'solo', 'caregiver'));
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS is_verified BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS verification_code TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS session_token TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS onboarding_completed BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS last_login_at TIMESTAMPTZ;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS handover_initialized BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS role TEXT DEFAULT 'parent';
ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS profiles_role_check;
ALTER TABLE public.profiles ADD CONSTRAINT profiles_role_check CHECK (role IN ('parent', 'caregiver', 'superadmin', 'professional'));
ALTER TABLE public.profiles DROP COLUMN IF EXISTS full_name CASCADE;
ALTER TABLE public.profiles DROP COLUMN IF EXISTS password_hash CASCADE;
ALTER TABLE public.profiles DROP COLUMN IF EXISTS reset_token CASCADE;
DROP VIEW IF EXISTS public.users CASCADE;

-- Seed Super Admin user.
-- SECURITY (Phase 1): the original seed stored a plaintext password here (a backdoor).
-- It has been removed: the admin row is created WITHOUT a password (NULL = cannot log in).
-- The admin area is retired until Milestone 3 rebuilds it properly.
INSERT INTO public.profiles (
  email,
  password,
  name,
  role,
  usage_mode,
  is_verified,
  onboarding_completed
)
VALUES (
  'ouderschap@admin.com',
  NULL, -- password intentionally NULL (was a plaintext secret)
  'Super Admin',
  'superadmin',
  'together',
  true,
  true
)
ON CONFLICT (email) DO UPDATE
SET password = NULL,
    role = 'superadmin',
    is_verified = true,
    onboarding_completed = true,
    updated_at = now();


-- B. Children Table
CREATE TABLE IF NOT EXISTS public.children (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  last_name TEXT,
  date_of_birth DATE,
  avatar_url TEXT,
  school TEXT,
  daycare TEXT,
  doctor TEXT,
  medical_notes TEXT,
  care_schedule TEXT,
  clothes_size TEXT,
  shoe_size TEXT,
  bsn TEXT,
  allergies TEXT,
  dietary_notes TEXT,
  practical_notes TEXT,
  color_code TEXT DEFAULT '#3C6E71',
  created_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Ensure all children columns exist
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS last_name TEXT;
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS first_name TEXT;
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS school TEXT;
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS daycare TEXT;
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS doctor TEXT;
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS medical_notes TEXT;
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS care_schedule TEXT;
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS clothes_size TEXT;
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS shoe_size TEXT;
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS bsn TEXT;
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS allergies TEXT;
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS dietary_notes TEXT;
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS practical_notes TEXT;
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS color_code TEXT DEFAULT '#3C6E71';
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS custody TEXT DEFAULT 'gezamenlijk';
ALTER TABLE public.children DROP CONSTRAINT IF EXISTS children_gender_check;
ALTER TABLE public.children DROP COLUMN IF EXISTS gender CASCADE;

-- C. Child Parents Junction Table (Multi-parent permissions)
CREATE TABLE IF NOT EXISTS public.child_parents (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  child_id UUID NOT NULL REFERENCES public.children(id) ON DELETE CASCADE,
  parent_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  role TEXT NOT NULL DEFAULT 'parent' CHECK (role IN ('parent', 'guardian', 'stepparent', 'professional')),
  can_edit BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (child_id, parent_id)
);

-- D. Invitations Table (Co-Parent Onboarding)
CREATE TABLE IF NOT EXISTS public.invitations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  from_parent_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  to_email TEXT NOT NULL,
  token TEXT UNIQUE NOT NULL,
  status TEXT NOT NULL DEFAULT 'sent',
  child_ids JSONB NOT NULL DEFAULT '[]'::jsonb,
  role TEXT NOT NULL DEFAULT 'parent',
  to_parent_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  accepted_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at TIMESTAMPTZ NOT NULL DEFAULT (now() + interval '30 days')
);

ALTER TABLE public.invitations DROP CONSTRAINT IF EXISTS invitations_status_check;
ALTER TABLE public.invitations ADD CONSTRAINT invitations_status_check 
  CHECK (status IN ('pending', 'sent', 'viewed', 'accepted', 'rejected', 'declined', 'expired', 'cancelled', 'disconnected'));

-- E. Parent Connections Table (Linked Co-Parents)
CREATE TABLE IF NOT EXISTS public.parent_connections (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  parent_1_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  parent_2_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  invitation_id UUID REFERENCES public.invitations(id) ON DELETE SET NULL,
  status TEXT NOT NULL DEFAULT 'connected',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (parent_1_id, parent_2_id)
);

ALTER TABLE public.parent_connections DROP CONSTRAINT IF EXISTS parent_connections_status_check;
ALTER TABLE public.parent_connections ADD CONSTRAINT parent_connections_status_check 
  CHECK (status IN ('pending', 'active', 'connected', 'disconnected'));
ALTER TABLE public.parent_connections ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT now();

-- F. Shared Expenses Table
CREATE TABLE IF NOT EXISTS public.expenses (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  description TEXT NOT NULL,
  amount NUMERIC(10, 2) NOT NULL CHECK (amount > 0),
  category TEXT NOT NULL DEFAULT 'general',
  date DATE NOT NULL DEFAULT CURRENT_DATE,
  payer_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_id UUID REFERENCES public.children(id) ON DELETE SET NULL,
  split_type TEXT NOT NULL DEFAULT '50_50' CHECK (split_type IN ('50_50', '60_40', 'custom', 'sole_payer')),
  payer_share_percent NUMERIC(5, 2) NOT NULL DEFAULT 50.00,
  other_share_percent NUMERIC(5, 2) NOT NULL DEFAULT 50.00,
  receipt_url TEXT,
  settled BOOLEAN NOT NULL DEFAULT false,
  settled_at TIMESTAMPTZ,
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Ensure all expenses columns exist for drafts and approval status
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS is_draft BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'active';
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS approval_status TEXT DEFAULT 'pending';

-- G. Conversations Table
CREATE TABLE IF NOT EXISTS public.conversations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title TEXT,
  type TEXT NOT NULL DEFAULT 'parents' CHECK (type IN ('parents', 'topic', 'pro', 'emergency')),
  related_child_id UUID REFERENCES public.children(id) ON DELETE SET NULL,
  created_by UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
  other_parent_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  is_pinned BOOLEAN NOT NULL DEFAULT false,
  is_archived BOOLEAN NOT NULL DEFAULT false,
  last_message_text TEXT,
  last_message_at TIMESTAMPTZ DEFAULT now(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Ensure all conversations columns exist
ALTER TABLE public.conversations ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES public.profiles(id) ON DELETE CASCADE;
ALTER TABLE public.conversations ADD COLUMN IF NOT EXISTS other_parent_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.conversations ADD COLUMN IF NOT EXISTS is_pinned BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE public.conversations ADD COLUMN IF NOT EXISTS is_archived BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE public.conversations ADD COLUMN IF NOT EXISTS last_message_text TEXT;
ALTER TABLE public.conversations ADD COLUMN IF NOT EXISTS last_message_at TIMESTAMPTZ DEFAULT now();

-- H. Messages Table
CREATE TABLE IF NOT EXISTS public.messages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  conversation_id UUID NOT NULL REFERENCES public.conversations(id) ON DELETE CASCADE,
  sender_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  content TEXT NOT NULL,
  tone_level TEXT DEFAULT 'geen',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  is_system BOOLEAN NOT NULL DEFAULT false
);

-- Ensure all messages columns exist
ALTER TABLE public.messages ADD COLUMN IF NOT EXISTS tone_level TEXT DEFAULT 'geen';

-- I. Audit Events Table (Used by log-audit edge function)
CREATE TABLE IF NOT EXISTS public.audit_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  entity_type TEXT NOT NULL,
  entity_id TEXT,
  action TEXT NOT NULL,
  details JSONB DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- J. Device Tokens Table (Used by send-notification edge function for APNs/FCM)
CREATE TABLE IF NOT EXISTS public.device_tokens (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
  token TEXT NOT NULL UNIQUE,
  platform TEXT CHECK (platform IN ('ios', 'android', 'web')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ==============================================================================
-- 3. INDEXES FOR PERFORMANCE
-- ==============================================================================

CREATE UNIQUE INDEX IF NOT EXISTS idx_profiles_email_unique ON public.profiles (lower(email));
CREATE INDEX IF NOT EXISTS idx_profiles_session_token ON public.profiles (session_token);
CREATE INDEX IF NOT EXISTS idx_child_parents_parent ON public.child_parents (parent_id);
CREATE INDEX IF NOT EXISTS idx_child_parents_child ON public.child_parents (child_id);
CREATE INDEX IF NOT EXISTS idx_invitations_token ON public.invitations (token);
CREATE INDEX IF NOT EXISTS idx_expenses_payer ON public.expenses (payer_id);
CREATE INDEX IF NOT EXISTS idx_messages_conversation ON public.messages (conversation_id);
CREATE INDEX IF NOT EXISTS idx_audit_events_actor ON public.audit_events (actor_id);
CREATE INDEX IF NOT EXISTS idx_device_tokens_user ON public.device_tokens (user_id);

-- ==============================================================================
-- 4. ROW LEVEL SECURITY (RLS) & ACCESS POLICIES
-- ==============================================================================

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.children ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.child_parents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invitations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.parent_connections ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.expenses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.device_tokens ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  DROP POLICY IF EXISTS "Public profiles read" ON public.profiles;
  DROP POLICY IF EXISTS "Public profiles insert" ON public.profiles;
  DROP POLICY IF EXISTS "Public profiles update" ON public.profiles;
  DROP POLICY IF EXISTS "Public children all" ON public.children;
  DROP POLICY IF EXISTS "Public child_parents all" ON public.child_parents;
  DROP POLICY IF EXISTS "Public invitations all" ON public.invitations;
  DROP POLICY IF EXISTS "Public parent_connections all" ON public.parent_connections;
  DROP POLICY IF EXISTS "Public expenses all" ON public.expenses;
  DROP POLICY IF EXISTS "Public conversations all" ON public.conversations;
  DROP POLICY IF EXISTS "Public messages all" ON public.messages;
  DROP POLICY IF EXISTS "Public audit_events all" ON public.audit_events;
  DROP POLICY IF EXISTS "Public device_tokens all" ON public.device_tokens;
END $$;

CREATE POLICY "Public profiles read" ON public.profiles FOR SELECT USING (true);
CREATE POLICY "Public profiles insert" ON public.profiles FOR INSERT WITH CHECK (true);
CREATE POLICY "Public profiles update" ON public.profiles FOR UPDATE USING (true);
CREATE POLICY "Public children all" ON public.children FOR ALL USING (true);
CREATE POLICY "Public child_parents all" ON public.child_parents FOR ALL USING (true);
CREATE POLICY "Public invitations all" ON public.invitations FOR ALL USING (true);
CREATE POLICY "Public parent_connections all" ON public.parent_connections FOR ALL USING (true);
CREATE POLICY "Public expenses all" ON public.expenses FOR ALL USING (true);
CREATE POLICY "Public conversations all" ON public.conversations FOR ALL USING (true);
CREATE POLICY "Public messages all" ON public.messages FOR ALL USING (true);
CREATE POLICY "Public audit_events all" ON public.audit_events FOR ALL USING (true);
CREATE POLICY "Public device_tokens all" ON public.device_tokens FOR ALL USING (true);

-- ==============================================================================
-- 5. CUSTOM AUTHENTICATION RPC FUNCTIONS
-- ==============================================================================

-- A. Custom Sign In (Login)
CREATE OR REPLACE FUNCTION public.custom_login(
  p_email TEXT,
  p_password TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_clean_email TEXT;
  v_user RECORD;
  v_token TEXT;
BEGIN
  v_clean_email := lower(trim(p_email));

  SELECT * INTO v_user
  FROM public.profiles
  WHERE lower(email) = v_clean_email;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid email or password.');
  END IF;

  -- Verify bcrypt password hash (or plaintext fallback)
  IF v_user.password IS NULL OR (
    v_user.password != p_password AND
    v_user.password != crypt(p_password, v_user.password)
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid email or password.');
  END IF;

  -- Email Verification Login Guard
  IF NOT COALESCE(v_user.is_verified, false) THEN
    RETURN jsonb_build_object(
      'success', false,
      'needs_verification', true,
      'email', v_clean_email,
      'error', 'Email not verified. Please verify your email with the OTP sent to your inbox before logging in.'
    );
  END IF;

  -- Generate and store 30-day session token
  v_token := encode(gen_random_bytes(32), 'hex');
  UPDATE public.profiles 
  SET last_login_at = now(), session_token = v_token 
  WHERE id = v_user.id;

  RETURN jsonb_build_object(
    'success', true,
    'user', jsonb_build_object(
      'id', v_user.id,
      'email', v_user.email,
      'name', v_user.name,
      'usage_mode', v_user.usage_mode,
      'is_verified', v_user.is_verified,
      'onboarding_completed', v_user.onboarding_completed,
      'avatar_url', v_user.avatar_url
    ),
    'profile', jsonb_build_object(
      'id', v_user.id,
      'email', v_user.email,
      'name', v_user.name,
      'usage_mode', v_user.usage_mode,
      'is_verified', v_user.is_verified,
      'onboarding_completed', v_user.onboarding_completed,
      'avatar_url', v_user.avatar_url
    ),
    'session', jsonb_build_object(
      'token', v_token,
      'expires_at', (now() + interval '30 days')
    )
  );
END;
$$;

-- B. Custom Sign Up (Register)
CREATE OR REPLACE FUNCTION public.custom_signup(
  p_email TEXT,
  p_password TEXT,
  p_name TEXT,
  p_usage_mode TEXT DEFAULT 'together'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_clean_email TEXT;
  v_existing RECORD;
  v_user_id UUID;
  v_code TEXT;
  v_token TEXT;
BEGIN
  v_clean_email := lower(trim(p_email));

  SELECT * INTO v_existing FROM public.profiles WHERE lower(email) = v_clean_email;

  -- Only block if the account is ALREADY verified
  IF FOUND AND v_existing.is_verified = true THEN
    RETURN jsonb_build_object(
      'success', false,
      'error', 'A user with this email address already exists.'
    );
  END IF;

  v_code := lpad(floor(random() * 1000000)::text, 6, '0');
  v_token := encode(gen_random_bytes(32), 'hex');

  IF FOUND THEN
    UPDATE public.profiles
    SET
      password = crypt(p_password, gen_salt('bf', 10)),
      name = trim(p_name),
      usage_mode = COALESCE(p_usage_mode, 'together'),
      verification_code = v_code,
      session_token = v_token,
      last_login_at = now(),
      updated_at = now()
    WHERE id = v_existing.id
    RETURNING id INTO v_user_id;
  ELSE
    INSERT INTO public.profiles (
      email,
      password,
      name,
      usage_mode,
      is_verified,
      verification_code,
      session_token,
      last_login_at,
      onboarding_completed
    ) VALUES (
      v_clean_email,
      crypt(p_password, gen_salt('bf', 10)),
      trim(p_name),
      COALESCE(p_usage_mode, 'together'),
      false,
      v_code,
      v_token,
      now(),
      false
    )
    RETURNING id INTO v_user_id;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'message', 'Account created successfully. Verification code generated.',
    'verification_code', v_code,
    'token', v_token,
    'session_token', v_token,
    'user', jsonb_build_object(
      'id', v_user_id,
      'email', v_clean_email,
      'name', trim(p_name),
      'usage_mode', p_usage_mode,
      'is_verified', false,
      'onboarding_completed', false,
      'session_token', v_token
    ),
    'profile', jsonb_build_object(
      'id', v_user_id,
      'email', v_clean_email,
      'name', trim(p_name),
      'usage_mode', p_usage_mode,
      'is_verified', false,
      'onboarding_completed', false,
      'session_token', v_token
    )
  );
END;
$$;

-- C. Custom Email Verification
CREATE OR REPLACE FUNCTION public.custom_verify_email(
  p_email TEXT,
  p_code TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_clean_email TEXT;
  v_user RECORD;
  v_token TEXT;
BEGIN
  v_clean_email := lower(trim(p_email));

  SELECT * INTO v_user FROM public.profiles WHERE lower(email) = v_clean_email;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'User not found.');
  END IF;

  IF v_user.is_verified THEN
    v_token := COALESCE(v_user.session_token, encode(gen_random_bytes(32), 'hex'));
    UPDATE public.profiles
    SET session_token = v_token,
        last_login_at = now(),
        updated_at = now()
    WHERE id = v_user.id;

    RETURN jsonb_build_object(
      'success', true,
      'message', 'Email is already verified.',
      'token', v_token,
      'session_token', v_token,
      'user', jsonb_build_object(
        'id', v_user.id,
        'email', v_user.email,
        'name', v_user.name,
        'usage_mode', v_user.usage_mode,
        'is_verified', true,
        'onboarding_completed', v_user.onboarding_completed,
        'session_token', v_token
      ),
      'profile', jsonb_build_object(
        'id', v_user.id,
        'email', v_user.email,
        'name', v_user.name,
        'usage_mode', v_user.usage_mode,
        'is_verified', true,
        'onboarding_completed', v_user.onboarding_completed,
        'session_token', v_token
      )
    );
  END IF;

  IF v_user.verification_code IS NULL OR trim(v_user.verification_code) != trim(p_code) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid verification code.');
  END IF;

  v_token := encode(gen_random_bytes(32), 'hex');

  UPDATE public.profiles
  SET is_verified = true,
      verification_code = NULL,
      session_token = v_token,
      last_login_at = now(),
      updated_at = now()
  WHERE id = v_user.id;

  RETURN jsonb_build_object(
    'success', true,
    'message', 'Email verified successfully.',
    'token', v_token,
    'session_token', v_token,
    'user', jsonb_build_object(
      'id', v_user.id,
      'email', v_user.email,
      'name', v_user.name,
      'usage_mode', v_user.usage_mode,
      'is_verified', true,
      'onboarding_completed', v_user.onboarding_completed,
      'session_token', v_token
    ),
    'profile', jsonb_build_object(
      'id', v_user.id,
      'email', v_user.email,
      'name', v_user.name,
      'usage_mode', v_user.usage_mode,
      'is_verified', true,
      'onboarding_completed', v_user.onboarding_completed,
      'session_token', v_token
    )
  );
END;
$$;

-- D. Custom Resend Verification Code
CREATE OR REPLACE FUNCTION public.custom_resend_verification(
  p_email TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_clean_email TEXT;
  v_code TEXT;
BEGIN
  v_clean_email := lower(trim(p_email));
  v_code := lpad(floor(random() * 1000000)::text, 6, '0');

  UPDATE public.profiles
  SET verification_code = v_code,
      updated_at = now()
  WHERE lower(email) = v_clean_email;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'User not found.');
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'message', 'Verification code resent.',
    'verification_code', v_code
  );
END;
$$;

-- E. Custom Password Reset Request
CREATE OR REPLACE FUNCTION public.custom_request_password_reset(
  p_email TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_clean_email TEXT;
  v_code TEXT;
BEGIN
  v_clean_email := lower(trim(p_email));
  v_code := lpad(floor(random() * 1000000)::text, 6, '0');

  UPDATE public.profiles
  SET verification_code = v_code,
      updated_at = now()
  WHERE lower(email) = v_clean_email;

  RETURN jsonb_build_object(
    'success', true,
    'message', 'If an account exists, a reset code has been sent.',
    'reset_code', v_code
  );
END;
$$;

-- F. Custom Verify Reset OTP
CREATE OR REPLACE FUNCTION public.custom_verify_reset_otp(
  p_email TEXT,
  p_token TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_clean_email TEXT;
  v_user RECORD;
BEGIN
  v_clean_email := lower(trim(p_email));

  SELECT * INTO v_user FROM public.profiles WHERE lower(email) = v_clean_email;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid request.');
  END IF;

  IF v_user.verification_code IS NULL OR trim(v_user.verification_code) != trim(p_token) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid or incorrect reset code.');
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'message', 'Reset code verified successfully.'
  );
END;
$$;

-- G. Custom Password Reset Submission
CREATE OR REPLACE FUNCTION public.custom_reset_password(
  p_email TEXT,
  p_token TEXT,
  p_new_password TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_clean_email TEXT;
  v_user RECORD;
BEGIN
  v_clean_email := lower(trim(p_email));

  SELECT * INTO v_user FROM public.profiles WHERE lower(email) = v_clean_email;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid request.');
  END IF;

  IF v_user.verification_code IS NULL OR trim(v_user.verification_code) != trim(p_token) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid or expired reset code.');
  END IF;

  UPDATE public.profiles
  SET password = crypt(p_new_password, gen_salt('bf', 10)),
      verification_code = NULL,
      updated_at = now()
  WHERE id = v_user.id;

  RETURN jsonb_build_object(
    'success', true,
    'message', 'Password has been updated successfully.'
  );
END;
$$;

-- H. Custom Get Current User / Validate Session
CREATE OR REPLACE FUNCTION public.custom_get_current_user(
  p_token TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_user RECORD;
BEGIN
  IF p_token IS NULL OR trim(p_token) = '' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Session token is required.');
  END IF;

  SELECT * INTO v_user
  FROM public.profiles
  WHERE session_token = trim(p_token);

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid or expired session.');
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'user', jsonb_build_object(
      'id', v_user.id,
      'email', v_user.email,
      'name', v_user.name,
      'usage_mode', v_user.usage_mode,
      'is_verified', v_user.is_verified,
      'onboarding_completed', v_user.onboarding_completed,
      'avatar_url', v_user.avatar_url
    ),
    'profile', jsonb_build_object(
      'id', v_user.id,
      'email', v_user.email,
      'name', v_user.name,
      'usage_mode', v_user.usage_mode,
      'is_verified', v_user.is_verified,
      'onboarding_completed', v_user.onboarding_completed,
      'avatar_url', v_user.avatar_url
    ),
    'session', jsonb_build_object(
      'token', v_user.session_token,
      'expires_at', (now() + interval '30 days')
    )
  );
END;
$$;

-- I. Custom Logout Function
CREATE OR REPLACE FUNCTION public.custom_logout(
  p_token TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
  IF p_token IS NOT NULL THEN
    UPDATE public.profiles
    SET session_token = NULL
    WHERE session_token = trim(p_token);
  END IF;

  RETURN jsonb_build_object('success', true, 'message', 'Logged out successfully.');
END;
$$;

-- J. Custom Create Child
CREATE OR REPLACE FUNCTION public.custom_create_child(
  p_parent_id UUID,
  p_name TEXT,
  p_last_name TEXT DEFAULT NULL,
  p_date_of_birth DATE DEFAULT NULL,
  p_avatar_url TEXT DEFAULT NULL,
  p_school TEXT DEFAULT NULL,
  p_daycare TEXT DEFAULT NULL,
  p_doctor TEXT DEFAULT NULL,
  p_medical_notes TEXT DEFAULT NULL,
  p_care_schedule TEXT DEFAULT NULL,
  p_clothes_size TEXT DEFAULT NULL,
  p_shoe_size TEXT DEFAULT NULL,
  p_bsn TEXT DEFAULT NULL,
  p_allergies TEXT DEFAULT NULL,
  p_dietary_notes TEXT DEFAULT NULL,
  p_color_code TEXT DEFAULT '#3C6E71',
  p_practical_notes TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_child_id UUID;
  v_child_record RECORD;
BEGIN
  IF p_name IS NULL OR trim(p_name) = '' THEN
    RETURN jsonb_build_object('success', false, 'error', 'Child name is required.');
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_parent_id) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Parent profile not found.');
  END IF;

  INSERT INTO public.children (
    name,
    last_name,
    date_of_birth,
    avatar_url,
    school,
    daycare,
    doctor,
    medical_notes,
    care_schedule,
    clothes_size,
    shoe_size,
    bsn,
    allergies,
    dietary_notes,
    practical_notes,
    color_code,
    created_by
  ) VALUES (
    trim(p_name),
    NULLIF(trim(p_last_name), ''),
    p_date_of_birth,
    p_avatar_url,
    NULLIF(trim(p_school), ''),
    NULLIF(trim(p_daycare), ''),
    NULLIF(trim(p_doctor), ''),
    NULLIF(trim(p_medical_notes), ''),
    NULLIF(trim(p_care_schedule), ''),
    NULLIF(trim(p_clothes_size), ''),
    NULLIF(trim(p_shoe_size), ''),
    NULLIF(trim(p_bsn), ''),
    NULLIF(trim(p_allergies), ''),
    NULLIF(trim(p_dietary_notes), ''),
    NULLIF(trim(p_practical_notes), ''),
    COALESCE(p_color_code, '#3C6E71'),
    p_parent_id
  )
  RETURNING * INTO v_child_record;

  v_child_id := v_child_record.id;

  INSERT INTO public.child_parents (
    child_id,
    parent_id,
    role,
    can_edit
  ) VALUES (
    v_child_id,
    p_parent_id,
    'parent',
    true
  )
  ON CONFLICT (child_id, parent_id) DO NOTHING;

  RETURN jsonb_build_object(
    'success', true,
    'child', to_jsonb(v_child_record)
  );
END;
$$;

-- K. Custom Get My Children
CREATE OR REPLACE FUNCTION public.custom_get_my_children(
  p_parent_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_children JSONB;
BEGIN
  IF p_parent_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'p_parent_id is required', 'children', '[]'::jsonb);
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', k.id,
        'name', k.name,
        'last_name', k.last_name,
        'date_of_birth', k.date_of_birth,
        'avatar_url', k.avatar_url,
        'school', k.school,
        'daycare', k.daycare,
        'doctor', k.doctor,
        'medical_notes', k.medical_notes,
        'care_schedule', k.care_schedule,
        'clothes_size', k.clothes_size,
        'shoe_size', k.shoe_size,
        'bsn', k.bsn,
        'allergies', k.allergies,
        'dietary_notes', k.dietary_notes,
        'practical_notes', k.practical_notes,
        'color_code', COALESCE(k.color_code, '#3C6E71'),
        'created_by', k.created_by,
        'role', COALESCE(k.parent_role, 'parent'),
        'can_edit', true
      )
    ),
    '[]'::jsonb
  )
  INTO v_children
  FROM (
    SELECT DISTINCT ON (c.id)
      c.*,
      cp.role AS parent_role
    FROM children c
    LEFT JOIN child_parents cp ON cp.child_id = c.id
    WHERE c.created_by = p_parent_id OR cp.parent_id = p_parent_id
    ORDER BY c.id, c.created_at ASC
  ) k;

  RETURN jsonb_build_object(
    'success', true,
    'children', v_children
  );
END;
$$;

-- L. Custom Update Child
CREATE OR REPLACE FUNCTION public.custom_update_child(
  p_child_id UUID,
  p_parent_id UUID,
  p_name TEXT DEFAULT NULL,
  p_last_name TEXT DEFAULT NULL,
  p_date_of_birth DATE DEFAULT NULL,
  p_avatar_url TEXT DEFAULT NULL,
  p_school TEXT DEFAULT NULL,
  p_daycare TEXT DEFAULT NULL,
  p_doctor TEXT DEFAULT NULL,
  p_medical_notes TEXT DEFAULT NULL,
  p_care_schedule TEXT DEFAULT NULL,
  p_clothes_size TEXT DEFAULT NULL,
  p_shoe_size TEXT DEFAULT NULL,
  p_bsn TEXT DEFAULT NULL,
  p_allergies TEXT DEFAULT NULL,
  p_dietary_notes TEXT DEFAULT NULL,
  p_color_code TEXT DEFAULT NULL,
  p_practical_notes TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_child RECORD;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.children c
    LEFT JOIN public.child_parents cp ON cp.child_id = c.id
    WHERE c.id = p_child_id AND (c.created_by = p_parent_id OR (cp.parent_id = p_parent_id AND cp.can_edit = true))
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Permission denied or child not found.');
  END IF;

  UPDATE public.children
  SET
    name = COALESCE(NULLIF(trim(p_name), ''), name),
    last_name = COALESCE(trim(p_last_name), last_name),
    date_of_birth = COALESCE(p_date_of_birth, date_of_birth),
    avatar_url = COALESCE(p_avatar_url, avatar_url),
    school = COALESCE(trim(p_school), school),
    daycare = COALESCE(trim(p_daycare), daycare),
    doctor = COALESCE(trim(p_doctor), doctor),
    medical_notes = COALESCE(trim(p_medical_notes), medical_notes),
    care_schedule = COALESCE(trim(p_care_schedule), care_schedule),
    clothes_size = COALESCE(trim(p_clothes_size), clothes_size),
    shoe_size = COALESCE(trim(p_shoe_size), shoe_size),
    bsn = COALESCE(trim(p_bsn), bsn),
    allergies = COALESCE(trim(p_allergies), allergies),
    dietary_notes = COALESCE(trim(p_dietary_notes), dietary_notes),
    practical_notes = COALESCE(trim(p_practical_notes), practical_notes),
    color_code = COALESCE(p_color_code, color_code),
    updated_at = now()
  WHERE id = p_child_id
  RETURNING * INTO v_child;

  RETURN jsonb_build_object(
    'success', true,
    'child', to_jsonb(v_child)
  );
END;
$$;

-- M. Custom Delete Child
CREATE OR REPLACE FUNCTION public.custom_delete_child(
  p_child_id UUID,
  p_parent_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.children c
    WHERE c.id = p_child_id AND c.created_by = p_parent_id
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'Only the creator of the child profile can delete it.');
  END IF;

  DELETE FROM public.children WHERE id = p_child_id;

  RETURN jsonb_build_object('success', true, 'message', 'Child profile deleted.');
END;
$$;

-- N. Custom Update Usage Mode
CREATE OR REPLACE FUNCTION public.custom_update_usage_mode(
  p_user_id UUID,
  p_usage_mode TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
  IF p_usage_mode NOT IN ('together', 'solo', 'caregiver') THEN
    RETURN jsonb_build_object('success', false, 'error', 'Invalid usage mode. Must be together, solo, or caregiver.');
  END IF;

  UPDATE public.profiles
  SET usage_mode = p_usage_mode, updated_at = now()
  WHERE id = p_user_id;

  RETURN jsonb_build_object('success', true, 'usage_mode', p_usage_mode);
END;
$$;

-- O. Custom Disconnect Co-Parent & Revoke Shared Access (Migration 04)
CREATE OR REPLACE FUNCTION public.custom_disconnect_coparent(
  p_user_id UUID,
  p_coparent_id UUID,
  p_invitation_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
  -- 1. Update invitation status to disconnected
  IF p_invitation_id IS NOT NULL THEN
    UPDATE public.invitations
    SET status = 'disconnected'
    WHERE id = p_invitation_id;
  ELSE
    UPDATE public.invitations
    SET status = 'disconnected'
    WHERE (from_parent_id = p_user_id AND to_parent_id = p_coparent_id)
       OR (from_parent_id = p_coparent_id AND to_parent_id = p_user_id);
  END IF;

  -- 2. Update parent_connections status to disconnected
  UPDATE public.parent_connections
  SET status = 'disconnected', updated_at = now()
  WHERE (parent_1_id = p_user_id AND parent_2_id = p_coparent_id)
     OR (parent_1_id = p_coparent_id AND parent_2_id = p_user_id);

  -- 3. Revoke access in child_parents junction table
  DELETE FROM public.child_parents
  WHERE parent_id = p_coparent_id
    AND child_id IN (SELECT id FROM public.children WHERE created_by = p_user_id);

  DELETE FROM public.child_parents
  WHERE parent_id = p_user_id
    AND child_id IN (SELECT id FROM public.children WHERE created_by = p_coparent_id);

  IF p_invitation_id IS NOT NULL THEN
    DELETE FROM public.child_parents
    WHERE (parent_id = p_coparent_id OR parent_id = p_user_id)
      AND child_id IN (
        SELECT unnest(child_ids)
        FROM public.invitations 
        WHERE id = p_invitation_id AND child_ids IS NOT NULL
      )
      AND child_id NOT IN (
        SELECT id FROM public.children WHERE created_by = parent_id
      );
  END IF;

  -- 4. Revert usage_mode to 'solo' if no active connections remain
  IF NOT EXISTS (
    SELECT 1 FROM public.parent_connections
    WHERE (parent_1_id = p_user_id OR parent_2_id = p_user_id)
      AND status IN ('connected', 'active')
  ) THEN
    UPDATE public.profiles
    SET usage_mode = 'solo', updated_at = now()
    WHERE id = p_user_id;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.parent_connections
    WHERE (parent_1_id = p_coparent_id OR parent_2_id = p_coparent_id)
      AND status IN ('connected', 'active')
  ) THEN
    UPDATE public.profiles
    SET usage_mode = 'solo', updated_at = now()
    WHERE id = p_coparent_id;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'message', 'Co-parent connection removed successfully. Shared child access revoked.'
  );
END;
$$;

-- ==============================================================================
-- 6. GRANT API PERMISSIONS
-- ==============================================================================

GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
GRANT ALL ON ALL TABLES IN SCHEMA public TO anon, authenticated, service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.custom_login(TEXT, TEXT) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.custom_signup(TEXT, TEXT, TEXT, TEXT) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.custom_verify_email(TEXT, TEXT) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.custom_resend_verification(TEXT) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.custom_request_password_reset(TEXT) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.custom_verify_reset_otp(TEXT, TEXT) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.custom_reset_password(TEXT, TEXT, TEXT) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.custom_get_current_user(TEXT) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.custom_logout(TEXT) TO anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.custom_create_child(UUID, TEXT, TEXT, DATE, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.custom_get_my_children(UUID) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.custom_update_child(UUID, UUID, TEXT, TEXT, DATE, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.custom_delete_child(UUID, UUID) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.custom_update_usage_mode(UUID, TEXT) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.custom_disconnect_coparent(UUID, UUID, UUID) TO anon, authenticated, service_role;

-- ==============================================================================
-- 7. STORAGE BUCKETS & ACCESS POLICIES
-- ==============================================================================

-- A. Create buckets
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES 
  ('avatars', 'avatars', true, 5242880, ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/gif']),
  ('child-avatars', 'child-avatars', true, 5242880, ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/gif']),
  ('receipts', 'receipts', true, 10485760, ARRAY['image/jpeg', 'image/png', 'image/webp', 'application/pdf']),
  ('documents', 'documents', false, 20971520, ARRAY['image/jpeg', 'image/png', 'image/webp', 'application/pdf']),
  ('moments', 'moments', true, 10485760, ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/gif'])
ON CONFLICT (id) DO UPDATE SET
  public = EXCLUDED.public,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

-- B. Storage Policies for avatars, child-avatars, and receipts
DO $$
BEGIN
  -- Child avatars
  DROP POLICY IF EXISTS "Public child-avatars access" ON storage.objects;
  DROP POLICY IF EXISTS "Authenticated users upload child-avatars" ON storage.objects;
  DROP POLICY IF EXISTS "Authenticated users update child-avatars" ON storage.objects;
  DROP POLICY IF EXISTS "Users delete child-avatars" ON storage.objects;

  CREATE POLICY "Public child-avatars access" ON storage.objects FOR SELECT USING (bucket_id = 'child-avatars');
  CREATE POLICY "Authenticated users upload child-avatars" ON storage.objects FOR INSERT WITH CHECK (bucket_id = 'child-avatars');
  CREATE POLICY "Authenticated users update child-avatars" ON storage.objects FOR UPDATE USING (bucket_id = 'child-avatars');
  CREATE POLICY "Users delete child-avatars" ON storage.objects FOR DELETE USING (bucket_id = 'child-avatars');

  -- Profile avatars
  DROP POLICY IF EXISTS "Public avatars access" ON storage.objects;
  DROP POLICY IF EXISTS "Users upload avatars" ON storage.objects;
  DROP POLICY IF EXISTS "Users update avatars" ON storage.objects;
  DROP POLICY IF EXISTS "Users delete avatars" ON storage.objects;

  CREATE POLICY "Public avatars access" ON storage.objects FOR SELECT USING (bucket_id = 'avatars');
  CREATE POLICY "Users upload avatars" ON storage.objects FOR INSERT WITH CHECK (bucket_id = 'avatars');
  CREATE POLICY "Users update avatars" ON storage.objects FOR UPDATE USING (bucket_id = 'avatars');
  CREATE POLICY "Users delete avatars" ON storage.objects FOR DELETE USING (bucket_id = 'avatars');

  -- Receipts
  DROP POLICY IF EXISTS "Public receipts access" ON storage.objects;
  DROP POLICY IF EXISTS "Users upload receipts" ON storage.objects;
  DROP POLICY IF EXISTS "Users update receipts" ON storage.objects;
  DROP POLICY IF EXISTS "Users delete receipts" ON storage.objects;

  CREATE POLICY "Public receipts access" ON storage.objects FOR SELECT TO anon, authenticated, public USING (bucket_id = 'receipts');
  CREATE POLICY "Users upload receipts" ON storage.objects FOR INSERT TO anon, authenticated, public WITH CHECK (bucket_id = 'receipts');
  CREATE POLICY "Users update receipts" ON storage.objects FOR UPDATE TO anon, authenticated, public USING (bucket_id = 'receipts');
  CREATE POLICY "Users delete receipts" ON storage.objects FOR DELETE TO anon, authenticated, public USING (bucket_id = 'receipts');

  -- Moments
  DROP POLICY IF EXISTS "Public moments access" ON storage.objects;
  DROP POLICY IF EXISTS "Users upload moments" ON storage.objects;
  DROP POLICY IF EXISTS "Users update moments" ON storage.objects;
  DROP POLICY IF EXISTS "Users delete moments" ON storage.objects;

  CREATE POLICY "Public moments access" ON storage.objects FOR SELECT TO anon, authenticated, public USING (bucket_id = 'moments');
  CREATE POLICY "Users upload moments" ON storage.objects FOR INSERT TO anon, authenticated, public WITH CHECK (bucket_id = 'moments');
  CREATE POLICY "Users update moments" ON storage.objects FOR UPDATE TO anon, authenticated, public USING (bucket_id = 'moments');
  CREATE POLICY "Users delete moments" ON storage.objects FOR DELETE TO anon, authenticated, public USING (bucket_id = 'moments');
END $$;

-- ==============================================================================
-- 8. SUPABASE AUTH SYNCHRONIZATION (auth.users <-> public.profiles)
-- ==============================================================================

-- Trigger to sync users created via Supabase standard Auth to public.profiles
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger AS $$
BEGIN
  INSERT INTO public.profiles (
    id,
    email,
    name,
    usage_mode,
    is_verified,
    onboarding_completed
  ) VALUES (
    new.id,
    lower(trim(new.email)),
    COALESCE(new.raw_user_meta_data->>'name', new.raw_user_meta_data->>'full_name', 'Parent'),
    COALESCE(new.raw_user_meta_data->>'usage_mode', 'together'),
    COALESCE(new.email_confirmed_at IS NOT NULL, false),
    false
  )
  ON CONFLICT (id) DO UPDATE SET
    email = EXCLUDED.email,
    name = COALESCE(public.profiles.name, EXCLUDED.name);
  RETURN new;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- Trigger to sync any profile changes to auth.users
CREATE OR REPLACE FUNCTION public.sync_profile_to_auth_user()
RETURNS trigger AS $$
BEGIN
  IF NEW.email IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = NEW.id OR lower(email) = lower(NEW.email)) THEN
      INSERT INTO auth.users (
        instance_id,
        id,
        aud,
        role,
        email,
        encrypted_password,
        email_confirmed_at,
        raw_app_meta_data,
        raw_user_meta_data,
        confirmation_token,
        recovery_token,
        email_change_token_new,
        email_change,
        email_change_token_current,
        phone_change,
        phone_change_token,
        reauthentication_token,
        created_at,
        updated_at
      ) VALUES (
        '00000000-0000-0000-0000-000000000000'::uuid,
        NEW.id,
        'authenticated',
        'authenticated',
        lower(trim(NEW.email)),
        COALESCE(NEW.password, crypt('Password123!', gen_salt('bf', 10))),
        CASE WHEN NEW.is_verified THEN now() ELSE NULL END,
        '{"provider":"email","providers":["email"]}'::jsonb,
        jsonb_build_object('name', NEW.name, 'usage_mode', NEW.usage_mode),
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        '',
        NEW.created_at,
        NEW.updated_at
      );

      INSERT INTO auth.identities (
        id,
        user_id,
        identity_data,
        provider,
        provider_id,
        last_sign_in_at,
        created_at,
        updated_at
      ) VALUES (
        NEW.id,
        NEW.id,
        jsonb_build_object('sub', NEW.id::text, 'email', lower(trim(NEW.email))),
        'email',
        NEW.id::text,
        now(),
        NEW.created_at,
        NEW.updated_at
      ) ON CONFLICT (provider, provider_id) DO NOTHING;
    ELSE
      UPDATE auth.users
      SET
        email = lower(trim(NEW.email)),
        email_confirmed_at = CASE WHEN NEW.is_verified AND email_confirmed_at IS NULL THEN now() ELSE email_confirmed_at END,
        raw_user_meta_data = jsonb_build_object('name', NEW.name, 'usage_mode', NEW.usage_mode),
        updated_at = now()
      WHERE id = NEW.id OR lower(email) = lower(NEW.email);
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Fix missing auth.identities records for any existing users
INSERT INTO auth.identities (
  id,
  user_id,
  identity_data,
  provider,
  provider_id,
  last_sign_in_at,
  created_at,
  updated_at
)
SELECT 
  id,
  id,
  jsonb_build_object('sub', id::text, 'email', email),
  'email',
  id::text,
  now(),
  created_at,
  updated_at
FROM auth.users u
WHERE NOT EXISTS (
  SELECT 1 FROM auth.identities i WHERE i.user_id = u.id
);

-- Fix any NULL token columns in existing auth.users to prevent 'Database error loading user' in GoTrue
UPDATE auth.users
SET
  confirmation_token = COALESCE(confirmation_token, ''),
  recovery_token = COALESCE(recovery_token, ''),
  email_change = COALESCE(email_change, ''),
  email_change_token_new = COALESCE(email_change_token_new, ''),
  email_change_token_current = COALESCE(email_change_token_current, ''),
  phone_change = COALESCE(phone_change, ''),
  phone_change_token = COALESCE(phone_change_token, ''),
  reauthentication_token = COALESCE(reauthentication_token, '')
WHERE
  confirmation_token IS NULL
  OR recovery_token IS NULL
  OR email_change IS NULL
  OR email_change_token_new IS NULL;

DROP TRIGGER IF EXISTS trg_sync_profile_to_auth_user ON public.profiles;
CREATE TRIGGER trg_sync_profile_to_auth_user
  AFTER INSERT OR UPDATE ON public.profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.sync_profile_to_auth_user();

-- Trigger to cascade user deletion from auth.users to public.profiles, family_caregivers, and invitations
CREATE OR REPLACE FUNCTION public.handle_user_delete()
RETURNS trigger AS $$
BEGIN
  -- 1. Cascade delete family caregivers linked to this user (as creator or as caregiver email/id)
  DELETE FROM public.family_caregivers 
  WHERE created_by = OLD.id 
     OR connected_user_id = OLD.id 
     OR (OLD.email IS NOT NULL AND lower(email) = lower(OLD.email));

  -- 2. Cascade delete invitations linked to this user
  DELETE FROM public.invitations 
  WHERE from_parent_id = OLD.id 
     OR (OLD.email IS NOT NULL AND lower(to_email) = lower(OLD.email));

  -- 3. Cascade delete from public.profiles
  DELETE FROM public.profiles WHERE id = OLD.id OR (OLD.email IS NOT NULL AND lower(email) = lower(OLD.email));

  RETURN OLD;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS on_auth_user_deleted ON auth.users;
CREATE TRIGGER on_auth_user_deleted
  BEFORE DELETE ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_user_delete();

-- Clean up any orphaned profile records whose auth user was previously deleted
DELETE FROM public.profiles WHERE id NOT IN (SELECT id FROM auth.users);

-- Ensure profiles does not have a strict foreign key blocking custom_signup (deletion cascade handled by on_auth_user_deleted trigger)
ALTER TABLE public.profiles
  DROP CONSTRAINT IF EXISTS profiles_id_fkey;

-- ==============================================================================
-- 10. FAMILY CIRCLE (CAREGIVERS & PERMISSIONS)
-- ==============================================================================

CREATE TABLE IF NOT EXISTS public.family_caregivers (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    name TEXT NOT NULL,
    role TEXT NOT NULL DEFAULT 'Caregiver',
    phone TEXT,
    email TEXT,
    is_emergency_contact BOOLEAN DEFAULT FALSE,
    invite_token UUID DEFAULT gen_random_uuid() UNIQUE,
    status TEXT NOT NULL DEFAULT 'contact_only',
    connected_user_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    valid_until TIMESTAMPTZ,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

ALTER TABLE public.family_caregivers DROP CONSTRAINT IF EXISTS family_caregivers_created_by_fkey;
ALTER TABLE public.family_caregivers DROP CONSTRAINT IF EXISTS family_caregivers_connected_user_id_fkey;

CREATE INDEX IF NOT EXISTS idx_family_caregivers_creator ON public.family_caregivers(created_by);
CREATE INDEX IF NOT EXISTS idx_family_caregivers_token ON public.family_caregivers(invite_token);
CREATE INDEX IF NOT EXISTS idx_family_caregivers_connected ON public.family_caregivers(connected_user_id);

CREATE TABLE IF NOT EXISTS public.caregiver_permissions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    caregiver_id UUID NOT NULL REFERENCES public.family_caregivers(id) ON DELETE CASCADE,
    child_id UUID NOT NULL REFERENCES public.children(id) ON DELETE CASCADE,
    section TEXT NOT NULL,
    permission_level TEXT NOT NULL DEFAULT 'none',
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW(),
    UNIQUE(caregiver_id, child_id, section)
);

CREATE INDEX IF NOT EXISTS idx_caregiver_permissions_lookup ON public.caregiver_permissions(caregiver_id, child_id);

ALTER TABLE public.family_caregivers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.caregiver_permissions ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Public family_caregivers all" ON public.family_caregivers FOR ALL USING (true);
CREATE POLICY "Public caregiver_permissions all" ON public.caregiver_permissions FOR ALL USING (true);

-- Grant table privileges
GRANT ALL ON TABLE public.family_caregivers TO anon, authenticated, service_role;
GRANT ALL ON TABLE public.caregiver_permissions TO anon, authenticated, service_role;

-- ==============================================================================
-- 8. CALENDAR & BUDGET PROPOSALS TABLES
-- ==============================================================================

-- A. Calendar Events Table
CREATE TABLE IF NOT EXISTS public.calendar_events (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  family_id UUID,
  created_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_id UUID REFERENCES public.children(id) ON DELETE SET NULL,
  title TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT 'General' CHECK (category IN ('School', 'Sport', 'Care', 'Medical', 'Celebration', 'Vacation', 'General')),
  start_date DATE NOT NULL,
  start_time TIME,
  end_date DATE,
  end_time TIME,
  is_all_day BOOLEAN NOT NULL DEFAULT false,
  location TEXT,
  description TEXT,
  is_shared BOOLEAN NOT NULL DEFAULT true,
  recurrence JSONB,
  skipped_dates DATE[] DEFAULT ARRAY[]::DATE[],
  status TEXT NOT NULL DEFAULT 'confirmed' CHECK (status IN ('confirmed', 'proposal', 'cancelled')),
  pending_proposal JSONB,
  attendance_needed BOOLEAN NOT NULL DEFAULT false,
  attendance_status TEXT DEFAULT 'uncoordinated' CHECK (attendance_status IN ('uncoordinated', 'both', 'parent_1', 'parent_2', 'separate')),
  reminder TEXT DEFAULT 'geen',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_calendar_start_date ON public.calendar_events (start_date);
CREATE INDEX IF NOT EXISTS idx_calendar_child ON public.calendar_events (child_id);
CREATE INDEX IF NOT EXISTS idx_calendar_created_by ON public.calendar_events (created_by);

-- B. Budget Proposals Table
CREATE TABLE IF NOT EXISTS public.budget_proposals (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  family_id UUID,
  created_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_id UUID REFERENCES public.children(id) ON DELETE SET NULL,
  title TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT 'General',
  max_amount NUMERIC(10, 2) NOT NULL CHECK (max_amount > 0),
  payer_share_percent NUMERIC(5, 2) NOT NULL DEFAULT 50.00,
  other_share_percent NUMERIC(5, 2) NOT NULL DEFAULT 50.00,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'counterproposal', 'agreed', 'rejected', 'spent', 'withdrawn')),
  turn_to_respond UUID REFERENCES public.profiles(id),
  preferred_response_date DATE,
  period TEXT DEFAULT 'one_time' CHECK (period IN ('one_time', 'monthly', 'yearly')),
  valid_from DATE,
  valid_to DATE,
  terms TEXT,
  notes TEXT,
  attachment_url TEXT,
  reminders_sent TIMESTAMPTZ[] DEFAULT ARRAY[]::TIMESTAMPTZ[],
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_budget_proposals_child ON public.budget_proposals (child_id);
CREATE INDEX IF NOT EXISTS idx_budget_proposals_created_by ON public.budget_proposals (created_by);

-- C. Budget Proposal Steps (Append-only Audit Log)
CREATE TABLE IF NOT EXISTS public.budget_steps (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  budget_id UUID NOT NULL REFERENCES public.budget_proposals(id) ON DELETE CASCADE,
  actor_id UUID NOT NULL REFERENCES public.profiles(id),
  action_type TEXT NOT NULL,
  amount NUMERIC(10, 2),
  note TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_budget_steps_budget ON public.budget_steps (budget_id);

-- D. Expenses Column Updates
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS budget_id UUID REFERENCES public.budget_proposals(id) ON DELETE SET NULL;
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS approval_status TEXT NOT NULL DEFAULT 'agreed';
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS family_id UUID;

-- E. RLS & Permissions
ALTER TABLE public.calendar_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.budget_proposals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.budget_steps ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.budget_proposals DROP CONSTRAINT IF EXISTS budget_proposals_status_check;
ALTER TABLE public.budget_proposals ADD CONSTRAINT budget_proposals_status_check CHECK (status IN ('pending', 'counterproposal', 'agreed', 'rejected', 'spent', 'withdrawn', 'wacht', 'tegenvoorstel', 'akkoord', 'afgewezen', 'afgesproken', 'uitgegeven'));

DROP POLICY IF EXISTS "Public calendar_events all" ON public.calendar_events;
DROP POLICY IF EXISTS "calendar_events_select_privacy" ON public.calendar_events;
DROP POLICY IF EXISTS "calendar_events_modify_policy" ON public.calendar_events;
CREATE POLICY "Public calendar_events all" ON public.calendar_events FOR ALL USING (true);

DROP POLICY IF EXISTS "Public budget_proposals all" ON public.budget_proposals;
CREATE POLICY "Public budget_proposals all" ON public.budget_proposals FOR ALL USING (true);

DROP POLICY IF EXISTS "Public budget_steps all" ON public.budget_steps;
CREATE POLICY "Public budget_steps all" ON public.budget_steps FOR ALL USING (true);

GRANT ALL ON TABLE public.calendar_events TO anon, authenticated, service_role;
GRANT ALL ON TABLE public.budget_proposals TO anon, authenticated, service_role;
GRANT ALL ON TABLE public.budget_steps TO anon, authenticated, service_role;

-- Enable Supabase Realtime for instant messaging, calendar, and budgets
DO $$
BEGIN
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.messages;
  EXCEPTION WHEN others THEN NULL;
  END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.conversations;
  EXCEPTION WHEN others THEN NULL;
  END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.calendar_events;
  EXCEPTION WHEN others THEN NULL;
  END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.budget_proposals;
  EXCEPTION WHEN others THEN NULL;
  END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.budget_steps;
  EXCEPTION WHEN others THEN NULL;
  END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.expenses;
  EXCEPTION WHEN others THEN NULL;
  END;
END
$$;

-- Ensure reminder column exists on calendar_events
ALTER TABLE public.calendar_events ADD COLUMN IF NOT EXISTS reminder TEXT DEFAULT 'geen';

-- F. Notifications Table (Platform-wide notifications & reminders)
CREATE TABLE IF NOT EXISTS public.notifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
  actor_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  type TEXT NOT NULL DEFAULT 'reminder' CHECK (type IN ('reminder', 'appointment', 'message', 'proposal', 'cost', 'handover', 'system')),
  title TEXT NOT NULL,
  message TEXT NOT NULL,
  link TEXT,
  is_read BOOLEAN NOT NULL DEFAULT false,
  metadata JSONB DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_notifications_user ON public.notifications (user_id);
CREATE INDEX IF NOT EXISTS idx_notifications_created_at ON public.notifications (created_at DESC);

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public notifications all" ON public.notifications;
CREATE POLICY "Public notifications all" ON public.notifications FOR ALL USING (true);
GRANT ALL ON TABLE public.notifications TO anon, authenticated, service_role;

DO $$
BEGIN
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.notifications;
  EXCEPTION WHEN others THEN NULL;
  END;
END
$$;

-- G. Handover & Packing Tables (Fully dynamic checklist, fixed routines & changeover logs)

-- 1. Handover Checklist Items
CREATE TABLE IF NOT EXISTS public.handover_checklist_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_id UUID REFERENCES public.children(id) ON DELETE CASCADE,
  moment_id TEXT NOT NULL DEFAULT 'w1',
  item_name TEXT NOT NULL,
  is_packed BOOLEAN NOT NULL DEFAULT false,
  category TEXT DEFAULT 'general',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.handover_checklist_items DROP COLUMN IF EXISTS is_deleted;

CREATE INDEX IF NOT EXISTS idx_handover_checklist_user ON public.handover_checklist_items (user_id);
CREATE INDEX IF NOT EXISTS idx_handover_checklist_moment ON public.handover_checklist_items (moment_id);

ALTER TABLE public.handover_checklist_items ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public handover_checklist_items all" ON public.handover_checklist_items;
CREATE POLICY "Public handover_checklist_items all" ON public.handover_checklist_items FOR ALL USING (true);
GRANT ALL ON TABLE public.handover_checklist_items TO anon, authenticated, service_role;

-- 2. Fixed Routines (Gear to bring on specific recurring days)
CREATE TABLE IF NOT EXISTS public.fixed_routines (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_id UUID REFERENCES public.children(id) ON DELETE CASCADE,
  day_of_week TEXT NOT NULL,
  item_name TEXT NOT NULL,
  reason TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.fixed_routines DROP COLUMN IF EXISTS is_deleted;

CREATE INDEX IF NOT EXISTS idx_fixed_routines_user ON public.fixed_routines (user_id);

ALTER TABLE public.fixed_routines ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public fixed_routines all" ON public.fixed_routines;
CREATE POLICY "Public fixed_routines all" ON public.fixed_routines FOR ALL USING (true);
GRANT ALL ON TABLE public.fixed_routines TO anon, authenticated, service_role;

-- 3. Handover Logs (Notes, moods, sleep, transitions shared with co-parent)
CREATE TABLE IF NOT EXISTS public.handover_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_id UUID REFERENCES public.children(id) ON DELETE CASCADE,
  datum TEXT NOT NULL,
  richting_key TEXT NOT NULL DEFAULT 'handover.directionToOther',
  mood TEXT,
  sleep TEXT,
  transition TEXT,
  topics JSONB DEFAULT '[]'::jsonb,
  note TEXT,
  positive_note TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_handover_logs_user ON public.handover_logs (user_id);
CREATE INDEX IF NOT EXISTS idx_handover_logs_child ON public.handover_logs (child_id);
CREATE INDEX IF NOT EXISTS idx_handover_logs_created_at ON public.handover_logs (created_at DESC);

ALTER TABLE public.handover_logs ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public handover_logs all" ON public.handover_logs;
CREATE POLICY "Public handover_logs all" ON public.handover_logs FOR ALL USING (true);
GRANT ALL ON TABLE public.handover_logs TO anon, authenticated, service_role;

-- 4. Vacations & Planning (Holidays, proposals, and agreements)
CREATE TABLE IF NOT EXISTS public.vacations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  created_by UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  period TEXT NOT NULL,
  start_date DATE,
  end_date DATE,
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'voorstel', 'afgesproken')),
  assigned_to TEXT DEFAULT 'open',
  assigned_parent_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  proposed_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  details TEXT,
  travel_details JSONB DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_vacations_created_by ON public.vacations (created_by);
CREATE INDEX IF NOT EXISTS idx_vacations_assigned_parent_id ON public.vacations (assigned_parent_id);
CREATE INDEX IF NOT EXISTS idx_vacations_status ON public.vacations (status);

ALTER TABLE public.vacations ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public vacations all" ON public.vacations;
CREATE POLICY "Public vacations all" ON public.vacations FOR ALL USING (true);
GRANT ALL ON TABLE public.vacations TO anon, authenticated, service_role;

DO $$
BEGIN
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.handover_checklist_items;
  EXCEPTION WHEN others THEN NULL;
  END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.fixed_routines;
  EXCEPTION WHEN others THEN NULL;
  END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.handover_logs;
  EXCEPTION WHEN others THEN NULL;
  END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.vacations;
  EXCEPTION WHEN others THEN NULL;
  END;
END
$$;
-- ==============================================================================
-- MILESTONE 2: DYNAMIC PARENT FUNCTIONALITY TABLES
-- ==============================================================================

-- 1. Tasks Table (Shared & Individual Child Tasks)
CREATE TABLE IF NOT EXISTS public.tasks (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_id UUID REFERENCES public.children(id) ON DELETE SET NULL,
  title TEXT NOT NULL,
  assigned_to TEXT,
  deadline DATE,
  recurrence TEXT DEFAULT 'eenmalig',
  reminder_days INT DEFAULT 0,
  is_completed BOOLEAN NOT NULL DEFAULT false,
  transfer_to TEXT,
  caregiver_ids TEXT[] DEFAULT '{}',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Ensure all tasks columns exist
ALTER TABLE public.tasks ADD COLUMN IF NOT EXISTS caregiver_ids TEXT[] DEFAULT '{}';

CREATE INDEX IF NOT EXISTS idx_tasks_user_id ON public.tasks (user_id);
CREATE INDEX IF NOT EXISTS idx_tasks_child_id ON public.tasks (child_id);
CREATE INDEX IF NOT EXISTS idx_tasks_is_completed ON public.tasks (is_completed);

ALTER TABLE public.tasks ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public tasks all" ON public.tasks;
CREATE POLICY "Public tasks all" ON public.tasks FOR ALL USING (true);
GRANT ALL ON TABLE public.tasks TO anon, authenticated, service_role;

-- 2. Belongings & Packing Items Alterations
ALTER TABLE public.handover_checklist_items ADD COLUMN IF NOT EXISTS item_type TEXT DEFAULT 'mee';
ALTER TABLE public.handover_checklist_items ADD COLUMN IF NOT EXISTS location TEXT;

-- 3. Documents Table (Family & Child Documents)
CREATE TABLE IF NOT EXISTS public.documents (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_id UUID REFERENCES public.children(id) ON DELETE SET NULL,
  title TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT 'Algemeen',
  file_path TEXT NOT NULL,
  file_size INT DEFAULT 0,
  mime_type TEXT,
  is_shared BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_documents_user_id ON public.documents (user_id);
CREATE INDEX IF NOT EXISTS idx_documents_child_id ON public.documents (child_id);
CREATE INDEX IF NOT EXISTS idx_documents_category ON public.documents (category);

ALTER TABLE public.documents ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public documents all" ON public.documents;
CREATE POLICY "Public documents all" ON public.documents FOR ALL USING (true);
GRANT ALL ON TABLE public.documents TO anon, authenticated, service_role;

-- 4. Shared Moments Table (Positive Memories & Milestones)
CREATE TABLE IF NOT EXISTS public.shared_moments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_id UUID REFERENCES public.children(id) ON DELETE SET NULL,
  title TEXT NOT NULL,
  description TEXT,
  photo_url TEXT,
  is_milestone BOOLEAN NOT NULL DEFAULT false,
  is_private BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_shared_moments_user_id ON public.shared_moments (user_id);
CREATE INDEX IF NOT EXISTS idx_shared_moments_child_id ON public.shared_moments (child_id);

ALTER TABLE public.shared_moments ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public shared_moments all" ON public.shared_moments;
CREATE POLICY "Public shared_moments all" ON public.shared_moments FOR ALL USING (true);
GRANT ALL ON TABLE public.shared_moments TO anon, authenticated, service_role;

-- 5. Parent Agreements & Decisions Table
CREATE TABLE IF NOT EXISTS public.parent_agreements (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_id UUID REFERENCES public.children(id) ON DELETE SET NULL,
  title TEXT NOT NULL,
  description TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT 'Overig',
  agreement_type TEXT NOT NULL DEFAULT 'agreement',
  status TEXT NOT NULL DEFAULT 'active',
  proposed_by UUID REFERENCES public.profiles(id),
  proposal_type TEXT,
  proposal_text TEXT,
  co_parent_response TEXT,
  co_parent_responded_at TIMESTAMPTZ,
  history JSONB NOT NULL DEFAULT '[]'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_parent_agreements_user_id ON public.parent_agreements (user_id);
CREATE INDEX IF NOT EXISTS idx_parent_agreements_child_id ON public.parent_agreements (child_id);
CREATE INDEX IF NOT EXISTS idx_parent_agreements_status ON public.parent_agreements (status);

ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS child_id UUID REFERENCES public.children(id) ON DELETE SET NULL;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS proposed_by UUID REFERENCES public.profiles(id);
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS proposal_type TEXT;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS proposal_text TEXT;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS co_parent_response TEXT;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS co_parent_responded_at TIMESTAMPTZ;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS history JSONB NOT NULL DEFAULT '[]'::jsonb;

ALTER TABLE public.parent_agreements ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public parent_agreements all" ON public.parent_agreements;
CREATE POLICY "Public parent_agreements all" ON public.parent_agreements FOR ALL USING (true);
GRANT ALL ON TABLE public.parent_agreements TO anon, authenticated, service_role;

DO $$
BEGIN
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.tasks;
  EXCEPTION WHEN others THEN NULL;
  END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.documents;
  EXCEPTION WHEN others THEN NULL;
  END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.shared_moments;
  EXCEPTION WHEN others THEN NULL;
  END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.parent_agreements;
  EXCEPTION WHEN others THEN NULL;
  END;
END
$$;

-- ==============================================================================
-- MILESTONE 3: CALENDAR, SETTLEMENTS, CARE PROPOSALS & EXPENSES
-- ==============================================================================

-- 1. Ensure all modern Calendar Events columns exist
ALTER TABLE public.calendar_events ADD COLUMN IF NOT EXISTS is_all_day BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE public.calendar_events ADD COLUMN IF NOT EXISTS is_shared BOOLEAN NOT NULL DEFAULT true;
ALTER TABLE public.calendar_events ADD COLUMN IF NOT EXISTS end_date DATE;
ALTER TABLE public.calendar_events ADD COLUMN IF NOT EXISTS end_time TIME;
ALTER TABLE public.calendar_events ADD COLUMN IF NOT EXISTS attendance_needed BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE public.calendar_events ADD COLUMN IF NOT EXISTS attendance_status TEXT DEFAULT 'uncoordinated';
ALTER TABLE public.calendar_events ADD COLUMN IF NOT EXISTS reminder TEXT DEFAULT 'geen';

-- 2. Settlements Table (Afrekenen & expense settlement tracking)
CREATE TABLE IF NOT EXISTS public.settlements (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  family_id UUID,
  created_by UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
  payer_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  receiver_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  amount NUMERIC(10, 2) NOT NULL,
  period TEXT DEFAULT 'maand',
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'nog-te-betalen', 'betaalverzoek-gedeeld', 'aangegeven', 'wacht-op-ontvanger', 'ontvangst-bevestigd', 'afgerond')),
  payment_link TEXT,
  reference_code TEXT,
  expense_ids UUID[] DEFAULT ARRAY[]::UUID[],
  paid_at TIMESTAMPTZ,
  confirmed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.settlements DROP CONSTRAINT IF EXISTS settlements_status_check;
ALTER TABLE public.settlements ADD CONSTRAINT settlements_status_check CHECK (status IN ('open', 'nog-te-betalen', 'betaalverzoek-gedeeld', 'aangegeven', 'wacht-op-ontvanger', 'ontvangst-bevestigd', 'afgerond'));

CREATE INDEX IF NOT EXISTS idx_settlements_payer ON public.settlements (payer_id);
CREATE INDEX IF NOT EXISTS idx_settlements_receiver ON public.settlements (receiver_id);
CREATE INDEX IF NOT EXISTS idx_settlements_status ON public.settlements (status);

ALTER TABLE public.settlements ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public settlements all" ON public.settlements;
CREATE POLICY "Public settlements all" ON public.settlements FOR ALL USING (true);
GRANT ALL ON TABLE public.settlements TO anon, authenticated, service_role;

-- 3. Care Schedule Proposals Table (Verzoeken om te wijzigen)
CREATE TABLE IF NOT EXISTS public.care_schedule_proposals (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  family_id UUID,
  created_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_ids UUID[] DEFAULT ARRAY[]::UUID[],
  type TEXT NOT NULL DEFAULT 'onetime' CHECK (type IN ('onetime', 'recurring', 'swap')),
  proposal_date DATE NOT NULL,
  swap_with_date DATE,
  proposing_parent_name TEXT,
  target_parent_name TEXT,
  target_parent_id UUID,
  note TEXT,
  impact_note TEXT,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted', 'counterproposal', 'declined')),
  counter_date DATE,
  counter_note TEXT,
  responded_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  responded_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.care_schedule_proposals ADD COLUMN IF NOT EXISTS target_parent_name TEXT;
ALTER TABLE public.care_schedule_proposals ADD COLUMN IF NOT EXISTS target_parent_id UUID;

CREATE INDEX IF NOT EXISTS idx_care_schedule_proposals_created_by ON public.care_schedule_proposals (created_by);
CREATE INDEX IF NOT EXISTS idx_care_schedule_proposals_status ON public.care_schedule_proposals (status);

ALTER TABLE public.care_schedule_proposals ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public care_schedule_proposals all" ON public.care_schedule_proposals;
CREATE POLICY "Public care_schedule_proposals all" ON public.care_schedule_proposals FOR ALL USING (true);
GRANT ALL ON TABLE public.care_schedule_proposals TO anon, authenticated, service_role;

-- 4. Savings Pots Table (Spaarpotjes)
CREATE TABLE IF NOT EXISTS public.savings_pots (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  family_id UUID,
  created_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_id UUID REFERENCES public.children(id) ON DELETE SET NULL,
  title TEXT NOT NULL,
  target_amount NUMERIC(10, 2) NOT NULL DEFAULT 0.00,
  current_amount NUMERIC(10, 2) NOT NULL DEFAULT 0.00,
  account_name TEXT,
  iban TEXT,
  color TEXT DEFAULT '#3C6E71',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.savings_pots ADD COLUMN IF NOT EXISTS account_name TEXT;
ALTER TABLE public.savings_pots ADD COLUMN IF NOT EXISTS iban TEXT;

CREATE INDEX IF NOT EXISTS idx_savings_pots_child ON public.savings_pots (child_id);

ALTER TABLE public.savings_pots ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public savings_pots all" ON public.savings_pots;
CREATE POLICY "Public savings_pots all" ON public.savings_pots FOR ALL USING (true);
GRANT ALL ON TABLE public.savings_pots TO anon, authenticated, service_role;

-- 5. Recurring Expenses Table (Vaste lasten)
CREATE TABLE IF NOT EXISTS public.recurring_expenses (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  family_id UUID,
  created_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_id UUID REFERENCES public.children(id) ON DELETE SET NULL,
  title TEXT NOT NULL,
  amount NUMERIC(10, 2) NOT NULL,
  interval TEXT NOT NULL DEFAULT 'monthly' CHECK (interval IN ('weekly', 'monthly', 'quarterly', 'yearly')),
  payer_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  split_ratio NUMERIC(5, 2) DEFAULT 50.00,
  category TEXT DEFAULT 'Overig',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_recurring_expenses_payer ON public.recurring_expenses (payer_id);

ALTER TABLE public.recurring_expenses ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public recurring_expenses all" ON public.recurring_expenses;
CREATE POLICY "Public recurring_expenses all" ON public.recurring_expenses FOR ALL USING (true);
GRANT ALL ON TABLE public.recurring_expenses TO anon, authenticated, service_role;

-- 22. Still Needed Items Table ("Nog nodig")
CREATE TABLE IF NOT EXISTS public.still_needed_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_id UUID REFERENCES public.children(id) ON DELETE SET NULL,
  child_name TEXT,
  title TEXT NOT NULL,
  category TEXT DEFAULT 'Nodig',
  is_purchased BOOLEAN NOT NULL DEFAULT false,
  purchased_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  purchased_at TIMESTAMPTZ,
  budget_id UUID REFERENCES public.budget_proposals(id) ON DELETE SET NULL,
  deadline TEXT,
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_still_needed_items_user_id ON public.still_needed_items (user_id);
CREATE INDEX IF NOT EXISTS idx_still_needed_items_child_id ON public.still_needed_items (child_id);
CREATE INDEX IF NOT EXISTS idx_still_needed_items_is_purchased ON public.still_needed_items (is_purchased);

ALTER TABLE public.still_needed_items ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public still_needed_items all" ON public.still_needed_items;
CREATE POLICY "Public still_needed_items all" ON public.still_needed_items FOR ALL USING (true);
GRANT ALL ON TABLE public.still_needed_items TO anon, authenticated, service_role;

-- Enable Realtime for Milestone 3 tables
DO $$
BEGIN
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.settlements;
  EXCEPTION WHEN others THEN NULL;
  END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.care_schedule_proposals;
  EXCEPTION WHEN others THEN NULL;
  END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.savings_pots;
  EXCEPTION WHEN others THEN NULL;
  END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.recurring_expenses;
  EXCEPTION WHEN others THEN NULL;
  END;
  BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.still_needed_items;
  EXCEPTION WHEN others THEN NULL;
  END;
END
$$;

-- Reload PostgREST schema cache
NOTIFY pgrst, 'reload schema';





-- ===== PART: migrations/20261123000001_phase1_lockdown.sql =====
-- ==============================================================================
-- Ouderschap & Co — Phase 1 (Milestone 1): security lockdown + profile/child model
-- ==============================================================================
-- Baseline: supabase/schema.sql (copied from the old repo, backdoor password removed).
-- Contract: PHASE1-CONTRACT.md §3.
--
-- After this migration the browser (anon / authenticated roles) can no longer read
-- or write ANY table, RPC or storage object directly. Every data call goes through an
-- edge function that verifies the session token and uses the service role.
--
-- Safe to run more than once (idempotent). Runs in a single transaction.
-- ==============================================================================

BEGIN;

-- pgcrypto lives in the "extensions" schema on Supabase.
SET LOCAL search_path = public, extensions;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ------------------------------------------------------------------------------
-- Helper (session-local, disappears at the end of the session)
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION pg_temp.try_jsonb(t text)
RETURNS jsonb
LANGUAGE plpgsql
AS $$
BEGIN
  IF t IS NULL OR btrim(t) = '' THEN
    RETURN NULL;
  END IF;
  RETURN t::jsonb;
EXCEPTION WHEN others THEN
  RETURN NULL;
END;
$$;

-- ==============================================================================
-- 0. Normalise e-mail addresses to lower case (functions match with exact equality,
--    never with LIKE patterns). The unique index on lower(email) guarantees no clashes.
-- ==============================================================================
UPDATE public.profiles SET email = lower(btrim(email))
WHERE email IS NOT NULL AND email <> lower(btrim(email));
UPDATE public.invitations SET to_email = lower(btrim(to_email))
WHERE to_email <> lower(btrim(to_email));

-- ==============================================================================
-- 3. Sessions
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.user_sessions (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id      UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  token_hash   TEXT NOT NULL UNIQUE,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at   TIMESTAMPTZ NOT NULL DEFAULT (now() + interval '30 days'),
  revoked_at   TIMESTAMPTZ,
  user_agent   TEXT
);
CREATE INDEX IF NOT EXISTS idx_user_sessions_user ON public.user_sessions (user_id);
ALTER TABLE public.user_sessions ENABLE ROW LEVEL SECURITY;

-- The old single-token column is no longer used: invalidate every old session.
UPDATE public.profiles SET session_token = NULL WHERE session_token IS NOT NULL;

-- ==============================================================================
-- 4. Hashed one-time codes (verify / reset)
-- ==============================================================================
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS code_hash TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS code_purpose TEXT;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS code_expires_at TIMESTAMPTZ;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS code_attempts INT NOT NULL DEFAULT 0;
ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS profiles_code_purpose_check;
ALTER TABLE public.profiles ADD CONSTRAINT profiles_code_purpose_check
  CHECK (code_purpose IS NULL OR code_purpose IN ('verify', 'reset'));

-- Stop storing plaintext codes.
UPDATE public.profiles SET verification_code = NULL WHERE verification_code IS NOT NULL;

-- Rate-limit log for e-mail codes and failed logins (used by custom-auth).
-- (Addition to contract §3: needed for "max 5 codes / hour / email".)
CREATE TABLE IF NOT EXISTS public.auth_rate_events (
  id         BIGSERIAL PRIMARY KEY,
  email      TEXT NOT NULL,
  kind       TEXT NOT NULL,   -- 'verify' | 'reset' | 'login_fail'
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_auth_rate_events_lookup
  ON public.auth_rate_events (email, kind, created_at DESC);
ALTER TABLE public.auth_rate_events ENABLE ROW LEVEL SECURITY;

-- ==============================================================================
-- 5. Passwords: re-hash every non-bcrypt (plaintext / legacy) password
-- ==============================================================================
UPDATE public.profiles
SET password = crypt(password, gen_salt('bf', 10))
WHERE password IS NOT NULL
  AND password !~ '^\$2[aby]\$';

-- ==============================================================================
-- 6. Backdoor removal (seeded super admin with a public plaintext password)
-- ==============================================================================
UPDATE public.profiles
SET password = NULL, code_hash = NULL, code_purpose = NULL, code_expires_at = NULL
WHERE lower(email) = 'ouderschap@admin.com'
  AND (password IS NOT NULL OR code_hash IS NOT NULL);

-- The old custom-auth also created a GoTrue (auth.users) account for the admin with
-- that same public password. Scramble it so it cannot be used to obtain a Supabase JWT.
DO $$
BEGIN
  IF to_regclass('auth.users') IS NOT NULL THEN
    UPDATE auth.users
    SET encrypted_password = crypt(encode(gen_random_bytes(32), 'hex'), gen_salt('bf', 10))
    WHERE lower(email) = 'ouderschap@admin.com';
  END IF;
EXCEPTION WHEN insufficient_privilege THEN
  RAISE WARNING 'Could not scramble the admin password in auth.users (insufficient privilege). Do it manually, see DEPLOY-PHASE1.md.';
END;
$$;

-- The profile -> auth.users sync trigger used a well-known default password
-- ('Password123!') for profiles without a password. Replace it with a random one.
-- (Otherwise identical to the baseline function.)
CREATE OR REPLACE FUNCTION public.sync_profile_to_auth_user()
RETURNS trigger AS $$
BEGIN
  IF NEW.email IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = NEW.id OR lower(email) = lower(NEW.email)) THEN
      INSERT INTO auth.users (
        instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
        raw_app_meta_data, raw_user_meta_data,
        confirmation_token, recovery_token, email_change_token_new, email_change,
        email_change_token_current, phone_change, phone_change_token, reauthentication_token,
        created_at, updated_at
      ) VALUES (
        '00000000-0000-0000-0000-000000000000'::uuid,
        NEW.id,
        'authenticated',
        'authenticated',
        lower(trim(NEW.email)),
        CASE WHEN NEW.password ~ '^\$2[aby]\$' THEN NEW.password
             ELSE crypt(encode(gen_random_bytes(32), 'hex'), gen_salt('bf', 10)) END,
        CASE WHEN NEW.is_verified THEN now() ELSE NULL END,
        '{"provider":"email","providers":["email"]}'::jsonb,
        jsonb_build_object('name', NEW.name, 'usage_mode', NEW.usage_mode),
        '', '', '', '', '', '', '', '',
        NEW.created_at,
        NEW.updated_at
      );

      INSERT INTO auth.identities (
        id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at
      ) VALUES (
        NEW.id,
        NEW.id,
        jsonb_build_object('sub', NEW.id::text, 'email', lower(trim(NEW.email))),
        'email',
        NEW.id::text,
        now(),
        NEW.created_at,
        NEW.updated_at
      ) ON CONFLICT (provider, provider_id) DO NOTHING;
    ELSE
      UPDATE auth.users
      SET
        email = lower(trim(NEW.email)),
        email_confirmed_at = CASE WHEN NEW.is_verified AND email_confirmed_at IS NULL THEN now() ELSE email_confirmed_at END,
        raw_user_meta_data = jsonb_build_object('name', NEW.name, 'usage_mode', NEW.usage_mode),
        updated_at = now()
      WHERE id = NEW.id OR lower(email) = lower(NEW.email);
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, extensions, auth;

-- ==============================================================================
-- 7. Preferences (onboarding flags, later app settings)
-- ==============================================================================
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS preferences JSONB NOT NULL DEFAULT '{}'::jsonb;

-- ==============================================================================
-- 8. Child profile
-- ==============================================================================
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS description TEXT;
ALTER TABLE public.children ADD COLUMN IF NOT EXISTS profile JSONB NOT NULL DEFAULT '{}'::jsonb;

-- ==============================================================================
-- 9. Private notes (were stored on the SHARED child row, readable by the co-parent)
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.child_private_notes (
  child_id   UUID NOT NULL REFERENCES public.children(id) ON DELETE CASCADE,
  parent_id  UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  note       TEXT NOT NULL DEFAULT '',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (child_id, parent_id)
);
CREATE INDEX IF NOT EXISTS idx_child_private_notes_parent ON public.child_private_notes (parent_id);
ALTER TABLE public.child_private_notes ENABLE ROW LEVEL SECURITY;

-- Move practical_notes.private_notes[<parent_id>] into the new table ...
WITH parsed AS (
  SELECT c.id AS child_id, pg_temp.try_jsonb(c.practical_notes) AS j
  FROM public.children c
  WHERE c.practical_notes LIKE '%private_notes%'
),
notes AS (
  SELECT p.child_id,
         CASE WHEN e.key ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
              THEN e.key::uuid END AS parent_id,
         e.value AS val
  FROM parsed p
  CROSS JOIN LATERAL jsonb_each(
    CASE WHEN jsonb_typeof(p.j) = 'object' AND jsonb_typeof(p.j -> 'private_notes') = 'object'
         THEN p.j -> 'private_notes' ELSE '{}'::jsonb END
  ) AS e
)
INSERT INTO public.child_private_notes (child_id, parent_id, note)
SELECT n.child_id,
       n.parent_id,
       CASE WHEN jsonb_typeof(n.val) = 'string' THEN n.val #>> '{}' ELSE n.val::text END
FROM notes n
JOIN public.profiles pr ON pr.id = n.parent_id
WHERE n.parent_id IS NOT NULL
  AND jsonb_typeof(n.val) <> 'null'
ON CONFLICT (child_id, parent_id) DO NOTHING;

-- ... and remove the key from the shared row.
UPDATE public.children c
SET practical_notes = (pg_temp.try_jsonb(c.practical_notes) - 'private_notes')::text
WHERE c.practical_notes LIKE '%private_notes%'
  AND jsonb_typeof(pg_temp.try_jsonb(c.practical_notes)) = 'object'
  AND pg_temp.try_jsonb(c.practical_notes) ? 'private_notes';

-- ==============================================================================
-- 10. Invitations: allow 'revoked', index for lookups by recipient
-- ==============================================================================
ALTER TABLE public.invitations DROP CONSTRAINT IF EXISTS invitations_status_check;
ALTER TABLE public.invitations ADD CONSTRAINT invitations_status_check
  CHECK (status IN ('pending', 'sent', 'viewed', 'accepted', 'rejected', 'declined',
                    'expired', 'cancelled', 'disconnected', 'revoked'));
CREATE INDEX IF NOT EXISTS idx_invitations_to_email_status
  ON public.invitations (lower(to_email), status);
CREATE INDEX IF NOT EXISTS idx_invitations_from_parent
  ON public.invitations (from_parent_id);

-- ==============================================================================
-- 11. parent_connections is undirected: dedupe (keep most recent) + unique pair
-- ==============================================================================
DELETE FROM public.parent_connections pc
USING (
  SELECT id,
         row_number() OVER (
           PARTITION BY least(parent_1_id, parent_2_id), greatest(parent_1_id, parent_2_id)
           ORDER BY COALESCE(updated_at, created_at) DESC, created_at DESC, id DESC
         ) AS rn
  FROM public.parent_connections
) d
WHERE pc.id = d.id
  AND d.rn > 1;

CREATE UNIQUE INDEX IF NOT EXISTS uq_parent_connections_pair
  ON public.parent_connections (least(parent_1_id, parent_2_id), greatest(parent_1_id, parent_2_id));

-- ==============================================================================
-- 12. updated_at triggers
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_profiles_updated_at ON public.profiles;
CREATE TRIGGER trg_profiles_updated_at
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_children_updated_at ON public.children;
CREATE TRIGGER trg_children_updated_at
  BEFORE UPDATE ON public.children
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_child_private_notes_updated_at ON public.child_private_notes;
CREATE TRIGGER trg_child_private_notes_updated_at
  BEFORE UPDATE ON public.child_private_notes
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- ==============================================================================
-- 2. Storage: all app buckets private, no anon/public storage policies
--    (files are served through signed URLs created by edge functions)
-- ==============================================================================
DO $$
DECLARE
  r record;
BEGIN
  IF to_regclass('storage.buckets') IS NOT NULL THEN
    UPDATE storage.buckets
    SET public = false
    WHERE id IN ('avatars', 'child-avatars', 'receipts', 'documents', 'moments')
      AND public IS DISTINCT FROM false;
  END IF;

  IF to_regclass('storage.objects') IS NOT NULL THEN
    FOR r IN
      SELECT policyname
      FROM pg_policies
      WHERE schemaname = 'storage'
        AND tablename = 'objects'
        AND (
          policyname IN (
            'Public child-avatars access', 'Authenticated users upload child-avatars',
            'Authenticated users update child-avatars', 'Users delete child-avatars',
            'Public avatars access', 'Users upload avatars', 'Users update avatars', 'Users delete avatars',
            'Public receipts access', 'Users upload receipts', 'Users update receipts', 'Users delete receipts',
            'Public moments access', 'Users upload moments', 'Users update moments', 'Users delete moments'
          )
          OR COALESCE(qual, '') || ' ' || COALESCE(with_check, '')
             ~ '(avatars|child-avatars|receipts|documents|moments)'
        )
    LOOP
      BEGIN
        EXECUTE format('DROP POLICY IF EXISTS %I ON storage.objects', r.policyname);
      EXCEPTION WHEN insufficient_privilege THEN
        RAISE WARNING 'Could not drop storage policy "%" (insufficient privilege) - delete it in Dashboard > Storage > Policies.', r.policyname;
      END;
    END LOOP;
  END IF;
END;
$$;

-- ==============================================================================
-- 1. LOCK DOWN (runs last so it also covers the tables created above)
-- ==============================================================================

-- a) Drop every policy on public tables (all of them were USING (true)).
--    No policies + RLS enabled = deny for anon/authenticated; service_role bypasses RLS.
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN SELECT schemaname, tablename, policyname FROM pg_policies WHERE schemaname = 'public'
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON %I.%I', r.policyname, r.schemaname, r.tablename);
  END LOOP;

  -- b) Make sure RLS is on for every public table.
  FOR r IN SELECT schemaname, tablename FROM pg_tables WHERE schemaname = 'public'
  LOOP
    EXECUTE format('ALTER TABLE %I.%I ENABLE ROW LEVEL SECURITY', r.schemaname, r.tablename);
  END LOOP;
END;
$$;

-- c) Revoke all direct access from the browser roles.
REVOKE ALL ON ALL TABLES    IN SCHEMA public FROM anon, authenticated, PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon, authenticated, PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA public FROM anon, authenticated, PUBLIC;

-- d) Explicitly revoke the old custom_* RPCs (covered by c), kept for clarity/robustness).
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS sig
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname LIKE 'custom\_%'
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM anon, authenticated, PUBLIC', r.sig);
  END LOOP;
END;
$$;

-- e) service_role keeps full access (edge functions).
GRANT USAGE ON SCHEMA public TO service_role;
GRANT ALL ON ALL TABLES    IN SCHEMA public TO service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO service_role;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO service_role;

-- f) Future tables/functions created by this role are not auto-granted to the browser roles.
DO $$
BEGIN
  ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES    FROM anon, authenticated;
  ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON SEQUENCES FROM anon, authenticated;
  ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON FUNCTIONS FROM anon, authenticated, PUBLIC;
EXCEPTION WHEN others THEN
  RAISE WARNING 'Could not change default privileges: % - new tables must be revoked manually.', SQLERRM;
END;
$$;

COMMIT;

-- Reload PostgREST schema cache
NOTIFY pgrst, 'reload schema';

-- ===== PART: migrations/20261123000002_custody_default.sql =====
-- Phase 1 follow-up: custody is only "filled in" once a parent chose it.
-- The old app never wrote children.custody (it stored the choice in practical_notes JSON as "custody"),
-- so existing 'gezamenlijk' values are just the column default. New children are created with
-- custody NULL (manage-children create); this migration fixes existing rows and drops the default.
BEGIN;

ALTER TABLE public.children ALTER COLUMN custody DROP DEFAULT;

CREATE OR REPLACE FUNCTION pg_temp.safe_jsonb(t text) RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
  IF t IS NULL OR btrim(t) = '' THEN RETURN NULL; END IF;
  RETURN t::jsonb;
EXCEPTION WHEN others THEN
  RETURN NULL;
END $$;

-- Rows whose custody was never chosen through the new save-custody (no custody_meta):
-- take the old app's choice from practical_notes.custody when present, else clear it.
UPDATE public.children c
SET custody = NULLIF(btrim(pg_temp.safe_jsonb(c.practical_notes) ->> 'custody'), '')
WHERE c.custody IS NOT NULL
  AND (pg_temp.safe_jsonb(c.practical_notes) -> 'custody_meta') IS NULL;

COMMIT;

-- ===== PART: migrations/20261124000001_family.sql =====
-- Phase 2 / domain 1 (family): circle members & caregivers.
-- Additive only: new columns on family_caregivers, indexes and updated_at triggers. No data is dropped.
-- * child_ids: which children a circle member belongs to (also contact-only entries without permissions)
-- * valid_from / valid_to: access period (dates, inclusive), enforced by manage-caregivers
-- * address, photo_url (private bucket "avatars/caregivers/<id>/..."), invited_at, accepted_at, revoked_at/by, updated_by
-- Status values used by the app: contact_only | invited | active | revoked (old rows keep theirs).
BEGIN;

ALTER TABLE public.family_caregivers
  ADD COLUMN IF NOT EXISTS child_ids uuid[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS address text,
  ADD COLUMN IF NOT EXISTS photo_url text,
  ADD COLUMN IF NOT EXISTS valid_from date,
  ADD COLUMN IF NOT EXISTS valid_to date,
  ADD COLUMN IF NOT EXISTS invited_at timestamptz,
  ADD COLUMN IF NOT EXISTS accepted_at timestamptz,
  ADD COLUMN IF NOT EXISTS revoked_at timestamptz,
  ADD COLUMN IF NOT EXISTS revoked_by uuid,
  ADD COLUMN IF NOT EXISTS updated_by uuid;

-- Existing members: their children follow from the permission rows they already have.
UPDATE public.family_caregivers f
SET child_ids = sub.ids
FROM (
  SELECT caregiver_id, array_agg(DISTINCT child_id) AS ids
  FROM public.caregiver_permissions
  GROUP BY caregiver_id
) sub
WHERE sub.caregiver_id = f.id
  AND cardinality(f.child_ids) = 0;

-- The old timestamp end becomes the inclusive end date (Dutch calendar day).
UPDATE public.family_caregivers
SET valid_to = (valid_until AT TIME ZONE 'Europe/Amsterdam')::date
WHERE valid_to IS NULL AND valid_until IS NOT NULL;

-- A link only ever works for an invited member: existing tokens of active members are rotated so
-- old e-mail links (and the old "caregiver id as token" shortcut) stop granting anything.
UPDATE public.family_caregivers
SET invite_token = gen_random_uuid()
WHERE status IS DISTINCT FROM 'invited';

CREATE INDEX IF NOT EXISTS idx_family_caregivers_child_ids ON public.family_caregivers USING gin (child_ids);
CREATE INDEX IF NOT EXISTS idx_caregiver_permissions_child ON public.caregiver_permissions (child_id);

DROP TRIGGER IF EXISTS trg_family_caregivers_updated_at ON public.family_caregivers;
CREATE TRIGGER trg_family_caregivers_updated_at
  BEFORE UPDATE ON public.family_caregivers
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_caregiver_permissions_updated_at ON public.caregiver_permissions;
CREATE TRIGGER trg_caregiver_permissions_updated_at
  BEFORE UPDATE ON public.caregiver_permissions
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- Still locked down: only the service role (edge functions) touches these tables.
REVOKE ALL ON TABLE public.family_caregivers FROM anon, authenticated, public;
REVOKE ALL ON TABLE public.caregiver_permissions FROM anon, authenticated, public;

COMMIT;

-- ===== PART: migrations/20261124000002_agenda.sql =====
-- Phase 2 · Domain 2 (Agenda & care): appointments with proposals, care-schedule change proposals with
-- exceptions/versions, holidays as proposals, handover packing list / notes / routines, attendance and
-- "Nu afstemmen". Additive and idempotent: only new columns/tables/indexes, never drops data.
--
-- Parent references inside agenda records are stored as ABSOLUTE tokens so they stay correct for both
-- parents and survive a later connection of a second parent:
--   'is:<profile uuid>'  = that parent
--   'not:<profile uuid>' = the other parent of that profile (used while no second parent is linked)
--   'samen' / 'open'     = together / not decided
-- The edge functions translate these to viewer-relative values ('ik' / 'ander') per request.
BEGIN;

-- ---------------------------------------------------------------- appointments
ALTER TABLE public.calendar_events ADD COLUMN IF NOT EXISTS child_ids UUID[] NOT NULL DEFAULT ARRAY[]::UUID[];
ALTER TABLE public.calendar_events ADD COLUMN IF NOT EXISTS category_key TEXT;
ALTER TABLE public.calendar_events ADD COLUMN IF NOT EXISTS take_along JSONB NOT NULL DEFAULT '[]'::jsonb;
ALTER TABLE public.calendar_events ADD COLUMN IF NOT EXISTS meta JSONB NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE public.calendar_events ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ;
ALTER TABLE public.calendar_events ADD COLUMN IF NOT EXISTS deleted_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL;
-- old single child column → array (keeps the old column)
UPDATE public.calendar_events SET child_ids = ARRAY[child_id]
  WHERE child_id IS NOT NULL AND (child_ids IS NULL OR cardinality(child_ids) = 0);
CREATE INDEX IF NOT EXISTS idx_calendar_child_ids ON public.calendar_events USING GIN (child_ids);

-- Proposed changes to shared appointments (create / update / delete). Final statuses are immutable.
CREATE TABLE IF NOT EXISTS public.calendar_event_proposals (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id UUID REFERENCES public.calendar_events(id) ON DELETE SET NULL,
  created_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  kind TEXT NOT NULL CHECK (kind IN ('create', 'update', 'delete')),
  scope TEXT NOT NULL DEFAULT 'reeks' CHECK (scope IN ('alleen', 'toekomst', 'reeks')),
  occurrence_date DATE,
  child_ids UUID[] NOT NULL DEFAULT ARRAY[]::UUID[],
  fields JSONB NOT NULL DEFAULT '{}'::jsonb,
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'geaccepteerd', 'afgewezen', 'alternatief', 'ingetrokken')),
  reply_by DATE,
  more_time JSONB,
  reminders JSONB NOT NULL DEFAULT '[]'::jsonb,
  response_note TEXT,
  responded_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  responded_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_event_proposals_event ON public.calendar_event_proposals (event_id);
CREATE INDEX IF NOT EXISTS idx_event_proposals_child_ids ON public.calendar_event_proposals USING GIN (child_ids);
CREATE INDEX IF NOT EXISTS idx_event_proposals_created_by ON public.calendar_event_proposals (created_by);
-- one open proposal per appointment (R-6)
CREATE UNIQUE INDEX IF NOT EXISTS uq_event_proposals_open ON public.calendar_event_proposals (event_id)
  WHERE status = 'open' AND event_id IS NOT NULL;

-- Attendance coordination: one current state per appointment, history kept inside the row (append-only list).
CREATE TABLE IF NOT EXISTS public.appointment_attendance (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id UUID NOT NULL UNIQUE REFERENCES public.calendar_events(id) ON DELETE CASCADE,
  created_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  proposed_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  keuze TEXT NOT NULL CHECK (keuze IN ('samen', 'een', 'afzonderlijk', 'later')),
  fase TEXT NOT NULL CHECK (fase IN ('open', 'voorstel', 'afgestemd')),
  wie_gaat TEXT,
  contact_wie TEXT,
  uitkomst TEXT,
  uitkomst_toelichting TEXT,
  nabespreking JSONB,
  history JSONB NOT NULL DEFAULT '[]'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------- care schedule
ALTER TABLE public.care_schedule_proposals DROP CONSTRAINT IF EXISTS care_schedule_proposals_status_check;
ALTER TABLE public.care_schedule_proposals ADD CONSTRAINT care_schedule_proposals_status_check
  CHECK (status IN ('pending', 'accepted', 'counterproposal', 'declined', 'withdrawn'));
ALTER TABLE public.care_schedule_proposals ADD COLUMN IF NOT EXISTS soort TEXT;
ALTER TABLE public.care_schedule_proposals ADD COLUMN IF NOT EXISTS dates DATE[] NOT NULL DEFAULT ARRAY[]::DATE[];
ALTER TABLE public.care_schedule_proposals ADD COLUMN IF NOT EXISTS naar TEXT;
ALTER TABLE public.care_schedule_proposals ADD COLUMN IF NOT EXISTS wisseltijd TEXT;
ALTER TABLE public.care_schedule_proposals ADD COLUMN IF NOT EXISTS plek TEXT;
ALTER TABLE public.care_schedule_proposals ADD COLUMN IF NOT EXISTS aanleiding TEXT;
ALTER TABLE public.care_schedule_proposals ADD COLUMN IF NOT EXISTS datum_label TEXT;
ALTER TABLE public.care_schedule_proposals ADD COLUMN IF NOT EXISTS reply_by DATE;
ALTER TABLE public.care_schedule_proposals ADD COLUMN IF NOT EXISTS more_time JSONB;
ALTER TABLE public.care_schedule_proposals ADD COLUMN IF NOT EXISTS reminders JSONB NOT NULL DEFAULT '[]'::jsonb;
ALTER TABLE public.care_schedule_proposals ADD COLUMN IF NOT EXISTS alternative TEXT;
ALTER TABLE public.care_schedule_proposals ADD COLUMN IF NOT EXISTS moment JSONB;
ALTER TABLE public.care_schedule_proposals ADD COLUMN IF NOT EXISTS reason TEXT;
CREATE INDEX IF NOT EXISTS idx_care_proposals_child_ids ON public.care_schedule_proposals USING GIN (child_ids);

-- Accepted one-off changes: exact-date exceptions, append-only (the newest row for a child/date wins).
CREATE TABLE IF NOT EXISTS public.care_schedule_exceptions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  child_id UUID NOT NULL REFERENCES public.children(id) ON DELETE CASCADE,
  date DATE NOT NULL,
  parent TEXT NOT NULL,
  reason TEXT,
  proposal_id UUID REFERENCES public.care_schedule_proposals(id) ON DELETE SET NULL,
  created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_care_exceptions_child_date ON public.care_schedule_exceptions (child_id, date);

-- Accepted structural changes: a new version of the base schedule from a date on (base schedule never deleted).
CREATE TABLE IF NOT EXISTS public.care_schedule_versions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  child_id UUID NOT NULL REFERENCES public.children(id) ON DELETE CASCADE,
  valid_from DATE NOT NULL,
  schedule JSONB NOT NULL,
  proposal_id UUID REFERENCES public.care_schedule_proposals(id) ON DELETE SET NULL,
  created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_care_versions_child ON public.care_schedule_versions (child_id, valid_from);

-- ---------------------------------------------------------------- holidays & special days
ALTER TABLE public.vacations DROP CONSTRAINT IF EXISTS vacations_status_check;
ALTER TABLE public.vacations ADD CONSTRAINT vacations_status_check
  CHECK (status IN ('open', 'voorstel', 'afgesproken', 'ingetrokken'));
ALTER TABLE public.vacations ADD COLUMN IF NOT EXISTS child_ids UUID[] NOT NULL DEFAULT ARRAY[]::UUID[];
ALTER TABLE public.vacations ADD COLUMN IF NOT EXISTS fields JSONB NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE public.vacations ADD COLUMN IF NOT EXISTS confirmed JSONB;
ALTER TABLE public.vacations ADD COLUMN IF NOT EXISTS history JSONB NOT NULL DEFAULT '[]'::jsonb;
ALTER TABLE public.vacations ADD COLUMN IF NOT EXISTS reply_by DATE;
ALTER TABLE public.vacations ADD COLUMN IF NOT EXISTS response TEXT;
ALTER TABLE public.vacations ADD COLUMN IF NOT EXISTS more_time JSONB;
CREATE INDEX IF NOT EXISTS idx_vacations_child_ids ON public.vacations USING GIN (child_ids);

-- ---------------------------------------------------------------- handover
ALTER TABLE public.handover_checklist_items ADD COLUMN IF NOT EXISTS child_ids UUID[] NOT NULL DEFAULT ARRAY[]::UUID[];
ALTER TABLE public.handover_checklist_items ADD COLUMN IF NOT EXISTS source TEXT NOT NULL DEFAULT 'toegevoegd';
ALTER TABLE public.handover_checklist_items ADD COLUMN IF NOT EXISTS source_ref TEXT;
ALTER TABLE public.handover_checklist_items ADD COLUMN IF NOT EXISTS packed_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.handover_checklist_items ADD COLUMN IF NOT EXISTS packed_at TIMESTAMPTZ;
ALTER TABLE public.handover_checklist_items ADD COLUMN IF NOT EXISTS received BOOLEAN;
ALTER TABLE public.handover_checklist_items ADD COLUMN IF NOT EXISTS removed BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE public.handover_checklist_items ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ;
UPDATE public.handover_checklist_items SET child_ids = ARRAY[child_id]
  WHERE child_id IS NOT NULL AND cardinality(child_ids) = 0;
CREATE INDEX IF NOT EXISTS idx_handover_checklist_child_ids ON public.handover_checklist_items USING GIN (child_ids);

ALTER TABLE public.handover_logs ADD COLUMN IF NOT EXISTS moment_id TEXT;
ALTER TABLE public.handover_logs ADD COLUMN IF NOT EXISTS content JSONB;
ALTER TABLE public.handover_logs ADD COLUMN IF NOT EXISTS to_parent TEXT;
ALTER TABLE public.handover_logs ADD COLUMN IF NOT EXISTS child_ids UUID[] NOT NULL DEFAULT ARRAY[]::UUID[];
ALTER TABLE public.handover_logs ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT now();
UPDATE public.handover_logs SET child_ids = ARRAY[child_id]
  WHERE child_id IS NOT NULL AND cardinality(child_ids) = 0;

-- ---------------------------------------------------------------- Nu afstemmen (same-day urgent)
CREATE TABLE IF NOT EXISTS public.urgent_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  created_by UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_ids UUID[] NOT NULL DEFAULT ARRAY[]::UUID[],
  categorie TEXT NOT NULL,
  titel TEXT NOT NULL,
  toelichting TEXT,
  reactie_gewenst TEXT,
  old_time TEXT,
  new_time TEXT,
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'opgelost')),
  antwoord TEXT,
  answered_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  answered_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_urgent_child_ids ON public.urgent_requests USING GIN (child_ids);

-- ---------------------------------------------------------------- lock-down (same as Phase 1)
ALTER TABLE public.calendar_event_proposals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.appointment_attendance ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.care_schedule_exceptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.care_schedule_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.urgent_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.calendar_event_proposals, public.appointment_attendance, public.care_schedule_exceptions,
  public.care_schedule_versions, public.urgent_requests FROM anon, authenticated, public;
GRANT ALL ON public.calendar_event_proposals, public.appointment_attendance, public.care_schedule_exceptions,
  public.care_schedule_versions, public.urgent_requests TO service_role;

DROP TRIGGER IF EXISTS trg_event_proposals_updated ON public.calendar_event_proposals;
CREATE TRIGGER trg_event_proposals_updated BEFORE UPDATE ON public.calendar_event_proposals
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
DROP TRIGGER IF EXISTS trg_attendance_updated ON public.appointment_attendance;
CREATE TRIGGER trg_attendance_updated BEFORE UPDATE ON public.appointment_attendance
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- Final statuses never change again (also enforced in the edge functions).
CREATE OR REPLACE FUNCTION public.agenda_final_status_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF OLD.status = ANY (TG_ARGV) AND NEW.status IS DISTINCT FROM OLD.status THEN
    RAISE EXCEPTION 'final status % cannot change', OLD.status USING ERRCODE = 'check_violation';
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_event_proposals_final ON public.calendar_event_proposals;
CREATE TRIGGER trg_event_proposals_final BEFORE UPDATE ON public.calendar_event_proposals
  FOR EACH ROW EXECUTE FUNCTION public.agenda_final_status_guard('geaccepteerd', 'afgewezen', 'alternatief', 'ingetrokken');
DROP TRIGGER IF EXISTS trg_care_proposals_final ON public.care_schedule_proposals;
CREATE TRIGGER trg_care_proposals_final BEFORE UPDATE ON public.care_schedule_proposals
  FOR EACH ROW EXECUTE FUNCTION public.agenda_final_status_guard('accepted', 'declined', 'counterproposal', 'withdrawn');
REVOKE ALL ON FUNCTION public.agenda_final_status_guard() FROM anon, authenticated, public;

COMMIT;

-- ===== PART: migrations/20261124000003_costs.sql =====
-- Phase 2 / domain 3 (Costs): expenses, receipts, budgets + steps, settlements, fixed costs,
-- still-needed items and the shared family cost agreement.
-- Additive and idempotent: only new columns/tables/indexes/triggers; no data is dropped.
-- Family scope for cost records is the PAIR of parents: `created_by` (or legacy payer/user) and
-- `other_parent_id` (the connected co-parent at creation time; NULL = only for the creator).
BEGIN;

-- ---------------------------------------------------------------- expenses
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS other_parent_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS child_ids uuid[] NOT NULL DEFAULT '{}';
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS paid_from text NOT NULL DEFAULT 'eigen';
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS split_choice text;
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS turn_to_respond uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS counter_pending boolean NOT NULL DEFAULT false;
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS confirmed_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS confirmed_at timestamptz;
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS settlement_id uuid REFERENCES public.settlements(id) ON DELETE SET NULL;
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS over_budget_amount numeric(10, 2);
ALTER TABLE public.expenses ADD COLUMN IF NOT EXISTS over_budget_approved boolean;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'expenses_paid_from_check') THEN
    ALTER TABLE public.expenses ADD CONSTRAINT expenses_paid_from_check CHECK (paid_from IN ('eigen', 'kindrekening'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'expenses_split_choice_check') THEN
    ALTER TABLE public.expenses ADD CONSTRAINT expenses_split_choice_check CHECK (split_choice IS NULL OR split_choice IN ('standaard', '50', 'anders', 'volledig'));
  END IF;
END $$;

-- Legacy rows: the payer created them; a single child becomes the child list.
UPDATE public.expenses SET created_by = payer_id WHERE created_by IS NULL AND payer_id IS NOT NULL;
UPDATE public.expenses SET child_ids = ARRAY[child_id] WHERE child_id IS NOT NULL AND cardinality(child_ids) = 0;

CREATE INDEX IF NOT EXISTS idx_expenses_created_by ON public.expenses (created_by);
CREATE INDEX IF NOT EXISTS idx_expenses_other_parent ON public.expenses (other_parent_id);
CREATE INDEX IF NOT EXISTS idx_expenses_budget ON public.expenses (budget_id);
CREATE INDEX IF NOT EXISTS idx_expenses_settlement ON public.expenses (settlement_id);

-- Append-only response/comment history per expense.
CREATE TABLE IF NOT EXISTS public.expense_steps (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  expense_id uuid NOT NULL REFERENCES public.expenses(id) ON DELETE CASCADE,
  actor_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  step_type text NOT NULL CHECK (step_type IN ('toegevoegd', 'akkoord', 'ander_voorstel', 'niet_akkoord', 'meer_tijd', 'opmerking', 'verrekend')),
  amount numeric(10, 2),
  payer_pct numeric(5, 2),
  note text,
  review_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_expense_steps_expense ON public.expense_steps (expense_id);

-- Receipts / attachments in the private `receipts` bucket (served as 1 h signed URLs).
CREATE TABLE IF NOT EXISTS public.expense_attachments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  expense_id uuid NOT NULL REFERENCES public.expenses(id) ON DELETE CASCADE,
  kind text NOT NULL DEFAULT 'bon' CHECK (kind IN ('bon', 'bijlage')),
  storage_path text NOT NULL,
  file_name text,
  mime text,
  uploaded_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_expense_attachments_expense ON public.expense_attachments (expense_id);

-- ---------------------------------------------------------------- budgets
ALTER TABLE public.budget_proposals ADD COLUMN IF NOT EXISTS other_parent_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.budget_proposals ADD COLUMN IF NOT EXISTS child_ids uuid[] NOT NULL DEFAULT '{}';
ALTER TABLE public.budget_proposals ADD COLUMN IF NOT EXISTS expense_id uuid REFERENCES public.expenses(id) ON DELETE SET NULL;
UPDATE public.budget_proposals SET child_ids = ARRAY[child_id] WHERE child_id IS NOT NULL AND cardinality(child_ids) = 0;
CREATE INDEX IF NOT EXISTS idx_budget_proposals_other_parent ON public.budget_proposals (other_parent_id);

ALTER TABLE public.budget_steps ADD COLUMN IF NOT EXISTS creator_pct numeric(5, 2);
ALTER TABLE public.budget_steps ADD COLUMN IF NOT EXISTS review_at timestamptz;

-- ---------------------------------------------------------------- settlements
ALTER TABLE public.settlements ADD COLUMN IF NOT EXISTS description text;
ALTER TABLE public.settlements ADD COLUMN IF NOT EXISTS bank_account_name text;
ALTER TABLE public.settlements ADD COLUMN IF NOT EXISTS bank_iban text;
ALTER TABLE public.settlements ADD COLUMN IF NOT EXISTS requested_at timestamptz;
ALTER TABLE public.settlements ADD COLUMN IF NOT EXISTS finished_at timestamptz;
CREATE INDEX IF NOT EXISTS idx_settlements_created_by ON public.settlements (created_by);

CREATE TABLE IF NOT EXISTS public.settlement_steps (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  settlement_id uuid NOT NULL REFERENCES public.settlements(id) ON DELETE CASCADE,
  actor_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  status text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_settlement_steps_settlement ON public.settlement_steps (settlement_id);

-- ---------------------------------------------------------------- fixed costs / still needed
ALTER TABLE public.recurring_expenses ADD COLUMN IF NOT EXISTS other_parent_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.recurring_expenses ADD COLUMN IF NOT EXISTS child_ids uuid[] NOT NULL DEFAULT '{}';
UPDATE public.recurring_expenses SET child_ids = ARRAY[child_id] WHERE child_id IS NOT NULL AND cardinality(child_ids) = 0;
CREATE INDEX IF NOT EXISTS idx_recurring_expenses_created_by ON public.recurring_expenses (created_by);

ALTER TABLE public.still_needed_items ADD COLUMN IF NOT EXISTS other_parent_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.still_needed_items ADD COLUMN IF NOT EXISTS child_ids uuid[] NOT NULL DEFAULT '{}';
ALTER TABLE public.still_needed_items ADD COLUMN IF NOT EXISTS buyer_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.still_needed_items ADD COLUMN IF NOT EXISTS expense_id uuid REFERENCES public.expenses(id) ON DELETE SET NULL;
UPDATE public.still_needed_items SET child_ids = ARRAY[child_id] WHERE child_id IS NOT NULL AND cardinality(child_ids) = 0;
CREATE INDEX IF NOT EXISTS idx_still_needed_items_other_parent ON public.still_needed_items (other_parent_id);

-- ---------------------------------------------------------------- family cost agreement
-- Versioned: every save is a new row. Solo (no co-parent) applies directly ('bevestigd');
-- with a co-parent it is 'voorgesteld' until the partner confirms. Percentages are the proposer's share.
CREATE TABLE IF NOT EXISTS public.cost_agreements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  proposed_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  partner_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  split_mode text NOT NULL DEFAULT 'alleen' CHECK (split_mode IN ('alleen', '50', 'eigen', 'per-uitgave')),
  proposer_pct numeric(5, 2) NOT NULL DEFAULT 50 CHECK (proposer_pct >= 0 AND proposer_pct <= 100),
  settle_moment text NOT NULL DEFAULT 'maand' CHECK (settle_moment IN ('direct', 'week', 'maand', 'kwartaal', 'zelf')),
  approval_threshold numeric(10, 2) CHECK (approval_threshold IS NULL OR approval_threshold >= 0),
  status text NOT NULL DEFAULT 'voorgesteld' CHECK (status IN ('voorgesteld', 'bevestigd', 'afgewezen', 'vervangen')),
  decided_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  decided_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_cost_agreements_proposed_by ON public.cost_agreements (proposed_by);
CREATE INDEX IF NOT EXISTS idx_cost_agreements_partner ON public.cost_agreements (partner_id);

-- ---------------------------------------------------------------- append-only guards
CREATE OR REPLACE FUNCTION public.costs_forbid_update() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'append-only table %: rows cannot be changed', TG_TABLE_NAME;
END $$;

DROP TRIGGER IF EXISTS expense_steps_append_only ON public.expense_steps;
CREATE TRIGGER expense_steps_append_only BEFORE UPDATE ON public.expense_steps FOR EACH ROW EXECUTE FUNCTION public.costs_forbid_update();
DROP TRIGGER IF EXISTS budget_steps_append_only ON public.budget_steps;
CREATE TRIGGER budget_steps_append_only BEFORE UPDATE ON public.budget_steps FOR EACH ROW EXECUTE FUNCTION public.costs_forbid_update();
DROP TRIGGER IF EXISTS settlement_steps_append_only ON public.settlement_steps;
CREATE TRIGGER settlement_steps_append_only BEFORE UPDATE ON public.settlement_steps FOR EACH ROW EXECUTE FUNCTION public.costs_forbid_update();

-- ---------------------------------------------------------------- lockdown for the new tables
ALTER TABLE public.expense_steps ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.expense_attachments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.settlement_steps ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cost_agreements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.expense_steps, public.expense_attachments, public.settlement_steps, public.cost_agreements FROM anon, authenticated, public;
GRANT ALL ON TABLE public.expense_steps, public.expense_attachments, public.settlement_steps, public.cost_agreements TO service_role;
REVOKE ALL ON FUNCTION public.costs_forbid_update() FROM anon, authenticated, public;

COMMIT;

-- ===== PART: migrations/20261124000004_messages.sql =====
-- Phase 2 / domain 4: messages between the two connected parents + server-side AI.
-- Additive and idempotent: never drops data, keeps every old column.
--  * conversations: a conversation belongs to its creator and (once connected) the other parent.
--    other_parent_id IS NULL = a prepared topic ("onderwerp") of a parent without a connected co-parent;
--    manage-messages attaches it to the co-parent once one is connected.
--  * conversation_reads: per-user read marker, pin and mute (so unread counts and preferences follow the account).
--  * messages: append-only (no UPDATE); client_id makes a retried send idempotent.
--  * ai_requests: per-user rate limit for the AI edge functions (only timestamps + feature name, never content).
BEGIN;

-- ---------------------------------------------------------------- conversations
ALTER TABLE public.conversations ADD COLUMN IF NOT EXISTS last_message_sender_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS idx_conversations_created_by ON public.conversations (created_by);
CREATE INDEX IF NOT EXISTS idx_conversations_other_parent ON public.conversations (other_parent_id);

DROP TRIGGER IF EXISTS trg_conversations_updated_at ON public.conversations;
CREATE TRIGGER trg_conversations_updated_at
  BEFORE UPDATE ON public.conversations
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- Fill the new column for existing conversations from their latest message.
UPDATE public.conversations c
SET last_message_sender_id = m.sender_id
FROM (
  SELECT DISTINCT ON (conversation_id) conversation_id, sender_id
  FROM public.messages
  ORDER BY conversation_id, created_at DESC
) m
WHERE m.conversation_id = c.id
  AND c.last_message_sender_id IS NULL;

-- ---------------------------------------------------------------- messages
ALTER TABLE public.messages ADD COLUMN IF NOT EXISTS client_id TEXT;
CREATE INDEX IF NOT EXISTS idx_messages_conversation_created ON public.messages (conversation_id, created_at);
CREATE UNIQUE INDEX IF NOT EXISTS uq_messages_client_id
  ON public.messages (conversation_id, sender_id, client_id)
  WHERE client_id IS NOT NULL;

-- Messages are history: once written they never change (deleting only happens through cascades,
-- e.g. when an account is deleted).
CREATE OR REPLACE FUNCTION public.messages_no_update()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'messages are append-only';
END;
$$;

DROP TRIGGER IF EXISTS trg_messages_no_update ON public.messages;
CREATE TRIGGER trg_messages_no_update
  BEFORE UPDATE ON public.messages
  FOR EACH ROW EXECUTE FUNCTION public.messages_no_update();

-- ---------------------------------------------------------------- per-user state
CREATE TABLE IF NOT EXISTS public.conversation_reads (
  conversation_id UUID NOT NULL REFERENCES public.conversations(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  last_read_at TIMESTAMPTZ,
  pinned BOOLEAN NOT NULL DEFAULT false,
  muted_until TIMESTAMPTZ,
  archived BOOLEAN NOT NULL DEFAULT false,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (conversation_id, user_id)
);
CREATE INDEX IF NOT EXISTS idx_conversation_reads_user ON public.conversation_reads (user_id);

DROP TRIGGER IF EXISTS trg_conversation_reads_updated_at ON public.conversation_reads;
CREATE TRIGGER trg_conversation_reads_updated_at
  BEFORE UPDATE ON public.conversation_reads
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- The old shared is_pinned flag becomes the creator's own pin (the other parent never chose it).
INSERT INTO public.conversation_reads (conversation_id, user_id, pinned, archived, last_read_at)
SELECT c.id, c.created_by, c.is_pinned, c.is_archived, now()
FROM public.conversations c
WHERE c.created_by IS NOT NULL
  AND (c.is_pinned OR c.is_archived)
ON CONFLICT (conversation_id, user_id) DO NOTHING;

-- ---------------------------------------------------------------- AI rate limit
CREATE TABLE IF NOT EXISTS public.ai_requests (
  id BIGSERIAL PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  feature TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_ai_requests_user_time ON public.ai_requests (user_id, created_at DESC);

-- ---------------------------------------------------------------- lock down (same as Phase 1)
ALTER TABLE public.conversation_reads ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.conversation_reads FROM anon, authenticated, public;
REVOKE ALL ON public.ai_requests FROM anon, authenticated, public;
REVOKE ALL ON SEQUENCE public.ai_requests_id_seq FROM anon, authenticated, public;
REVOKE ALL ON FUNCTION public.messages_no_update() FROM anon, authenticated, public;
GRANT ALL ON public.conversation_reads TO service_role;
GRANT ALL ON public.ai_requests TO service_role;
GRANT USAGE, SELECT ON SEQUENCE public.ai_requests_id_seq TO service_role;

COMMIT;

-- ===== PART: migrations/20261124000005_practical.sql =====
-- ==============================================================================
-- Ouderschap & Co — Phase 2, domain 5: practical & agreements
-- Tasks, belongings, moments (+ reactions), documents, agreements/decisions,
-- family-scoped append-only audit, notifications + activity read-marks, evaluations.
-- ==============================================================================
-- Additive only (new columns / tables / indexes), never drops data. Idempotent.
-- All access goes through edge functions with the service role (RLS on, no policies).
-- ==============================================================================

BEGIN;

-- ------------------------------------------------------------------------------
-- 1. Tasks
-- ------------------------------------------------------------------------------
ALTER TABLE public.tasks ADD COLUMN IF NOT EXISTS child_ids uuid[] NOT NULL DEFAULT '{}';
ALTER TABLE public.tasks ADD COLUMN IF NOT EXISTS assignee_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.tasks ADD COLUMN IF NOT EXISTS requested_to uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.tasks ADD COLUMN IF NOT EXISTS requested_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.tasks ADD COLUMN IF NOT EXISTS recurrence_text text;
ALTER TABLE public.tasks ADD COLUMN IF NOT EXISTS contact_status text;
ALTER TABLE public.tasks ADD COLUMN IF NOT EXISTS source jsonb NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE public.tasks ADD COLUMN IF NOT EXISTS completed_at timestamptz;
ALTER TABLE public.tasks ADD COLUMN IF NOT EXISTS completed_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.tasks ADD COLUMN IF NOT EXISTS deleted_at timestamptz;

DO $$ BEGIN
  ALTER TABLE public.tasks ADD CONSTRAINT tasks_contact_status_check
    CHECK (contact_status IS NULL OR contact_status IN ('nog-te-regelen','contact-opgenomen','wacht-op-reactie','afgerond','niet-mogelijk'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- Backfill: single child_id -> child_ids; assigned_to/transfer_to that hold a profile uuid.
UPDATE public.tasks SET child_ids = ARRAY[child_id]
 WHERE child_id IS NOT NULL AND (child_ids IS NULL OR child_ids = '{}');
UPDATE public.tasks t SET assignee_id = p.id
  FROM public.profiles p
 WHERE t.assignee_id IS NULL AND t.assigned_to ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
   AND p.id = t.assigned_to::uuid;
UPDATE public.tasks SET assignee_id = user_id
 WHERE assignee_id IS NULL AND assigned_to = 'self';
UPDATE public.tasks t SET requested_to = p.id, requested_by = t.user_id
  FROM public.profiles p
 WHERE t.requested_to IS NULL AND t.transfer_to ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
   AND p.id = t.transfer_to::uuid AND NOT t.is_completed;

CREATE INDEX IF NOT EXISTS idx_tasks_child_ids ON public.tasks USING gin (child_ids);
CREATE INDEX IF NOT EXISTS idx_tasks_assignee ON public.tasks (assignee_id);
CREATE INDEX IF NOT EXISTS idx_tasks_requested_to ON public.tasks (requested_to);

-- ------------------------------------------------------------------------------
-- 2. Belongings (Spullen): items per child that travel along, have a fixed place,
--    exist in both homes, or must go back to the other home ("Niet vergeten").
--    Separate from handover_checklist_items (per-handover packing list, domain 2).
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.belongings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  created_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_id uuid NOT NULL REFERENCES public.children(id) ON DELETE CASCADE,
  name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 200),
  item_type text NOT NULL DEFAULT 'mee' CHECK (item_type IN ('mee','vast','dubbel','terug')),
  location_parent_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  location_text text,
  responsible_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  is_done boolean NOT NULL DEFAULT false,
  deleted_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_belongings_child ON public.belongings (child_id);
CREATE INDEX IF NOT EXISTS idx_belongings_created_by ON public.belongings (created_by);
ALTER TABLE public.belongings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.belongings FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.belongings TO service_role;

-- ------------------------------------------------------------------------------
-- 3. Moments + reactions
-- ------------------------------------------------------------------------------
ALTER TABLE public.shared_moments ADD COLUMN IF NOT EXISTS visibility text NOT NULL DEFAULT 'parents';
ALTER TABLE public.shared_moments ADD COLUMN IF NOT EXISTS circle_ids text[] NOT NULL DEFAULT '{}';
ALTER TABLE public.shared_moments ADD COLUMN IF NOT EXISTS phase text NOT NULL DEFAULT 'geen';
ALTER TABLE public.shared_moments ADD COLUMN IF NOT EXISTS milestone text;
ALTER TABLE public.shared_moments ADD COLUMN IF NOT EXISTS entry_kind text NOT NULL DEFAULT 'moment';
ALTER TABLE public.shared_moments ADD COLUMN IF NOT EXISTS happened_on date;
ALTER TABLE public.shared_moments ADD COLUMN IF NOT EXISTS deleted_at timestamptz;
DO $$ BEGIN
  ALTER TABLE public.shared_moments ADD CONSTRAINT shared_moments_visibility_check CHECK (visibility IN ('private','parents','circle'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  ALTER TABLE public.shared_moments ADD CONSTRAINT shared_moments_phase_check CHECK (phase IN ('geen','vooraf','tijdens','na'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  ALTER TABLE public.shared_moments ADD CONSTRAINT shared_moments_entry_kind_check CHECK (entry_kind IN ('moment','mijlpaal'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
-- Old rows: is_private decides the visibility.
UPDATE public.shared_moments SET visibility = 'private' WHERE is_private AND visibility <> 'private';
UPDATE public.shared_moments SET happened_on = created_at::date WHERE happened_on IS NULL;

CREATE TABLE IF NOT EXISTS public.moment_reactions (
  moment_id uuid NOT NULL REFERENCES public.shared_moments(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  reaction text NOT NULL CHECK (reaction IN ('leuk','lief','trots','watGoed','tekst','duim')),
  reaction_text text CHECK (reaction_text IS NULL OR char_length(reaction_text) <= 80),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (moment_id, user_id)
);
ALTER TABLE public.moment_reactions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.moment_reactions FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.moment_reactions TO service_role;

-- ------------------------------------------------------------------------------
-- 4. Documents
-- ------------------------------------------------------------------------------
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS source text NOT NULL DEFAULT 'upload';
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS file_name text;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS deleted_at timestamptz;
DO $$ BEGIN
  ALTER TABLE public.documents ADD CONSTRAINT documents_source_check CHECK (source IN ('upload','ouderschapsplan','bon','school'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
-- Allow the formats the upload UI offers (pdf, images, Word, plain text) in the private bucket.
UPDATE storage.buckets
   SET public = false,
       allowed_mime_types = ARRAY['image/jpeg','image/png','image/webp','application/pdf','text/plain',
                                  'application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document']
 WHERE id = 'documents';
UPDATE storage.buckets SET public = false WHERE id = 'moments';

-- ------------------------------------------------------------------------------
-- 5. Agreements & decisions (one source: parent_agreements, agreement_type agreement|decision)
-- ------------------------------------------------------------------------------
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS child_ids uuid[] NOT NULL DEFAULT '{}';
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS proposal jsonb;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS versions jsonb NOT NULL DEFAULT '[]'::jsonb;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS agreed_by uuid[] NOT NULL DEFAULT '{}';
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS agreed_at timestamptz;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS valid_from timestamptz;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS stopped_at timestamptz;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS source jsonb;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS is_safety boolean NOT NULL DEFAULT false;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS is_formal boolean NOT NULL DEFAULT false;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS evaluation_date date;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS link_note text;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS revision int NOT NULL DEFAULT 1;
-- decisions: kind (Schoolkeuze/Medisch/...), mode (goedkeuring/mening/informatie), responses {profile_id: akkoord|niet}
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS decision_kind text;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS decision_mode text;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS responses jsonb NOT NULL DEFAULT '{}'::jsonb;
DO $$ BEGIN
  ALTER TABLE public.parent_agreements ADD CONSTRAINT parent_agreements_decision_mode_check
    CHECK (decision_mode IS NULL OR decision_mode IN ('goedkeuring','mening','informatie'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
UPDATE public.parent_agreements SET child_ids = ARRAY[child_id]
 WHERE child_id IS NOT NULL AND (child_ids IS NULL OR child_ids = '{}');
CREATE INDEX IF NOT EXISTS idx_parent_agreements_type ON public.parent_agreements (agreement_type);
CREATE INDEX IF NOT EXISTS idx_parent_agreements_child_ids ON public.parent_agreements USING gin (child_ids);

-- ------------------------------------------------------------------------------
-- 6. Audit: family-scoped, append-only
--    Scope = actor + child_ids: visible to the actor, and to the actor's active
--    co-parents when child_ids is empty or overlaps the children they share.
-- ------------------------------------------------------------------------------
ALTER TABLE public.audit_events ADD COLUMN IF NOT EXISTS child_ids uuid[] NOT NULL DEFAULT '{}';
ALTER TABLE public.audit_events ADD COLUMN IF NOT EXISTS item_label text;
ALTER TABLE public.audit_events ADD COLUMN IF NOT EXISTS changes jsonb NOT NULL DEFAULT '[]'::jsonb;
ALTER TABLE public.audit_events ADD COLUMN IF NOT EXISTS meta jsonb NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE public.audit_events ADD COLUMN IF NOT EXISTS origin text NOT NULL DEFAULT 'server';
DO $$ BEGIN
  ALTER TABLE public.audit_events ADD CONSTRAINT audit_events_origin_check CHECK (origin IN ('server','client'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE INDEX IF NOT EXISTS idx_audit_events_actor_created ON public.audit_events (actor_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_audit_events_child_ids ON public.audit_events USING gin (child_ids);
CREATE INDEX IF NOT EXISTS idx_audit_events_entity ON public.audit_events (entity_type, entity_id);

-- Append-only: no DELETE; the only UPDATE allowed is the FK clearing actor_id on profile deletion.
CREATE OR REPLACE FUNCTION public.audit_events_append_only()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'audit_events is append-only';
  END IF;
  IF NEW.actor_id IS NULL AND OLD.actor_id IS NOT NULL
     AND NEW.id = OLD.id AND NEW.entity_type = OLD.entity_type AND NEW.entity_id IS NOT DISTINCT FROM OLD.entity_id
     AND NEW.action = OLD.action AND NEW.details IS NOT DISTINCT FROM OLD.details AND NEW.created_at = OLD.created_at
     AND NEW.child_ids = OLD.child_ids AND NEW.item_label IS NOT DISTINCT FROM OLD.item_label
     AND NEW.changes = OLD.changes AND NEW.meta = OLD.meta AND NEW.origin = OLD.origin THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'audit_events is append-only';
END $$;
REVOKE ALL ON FUNCTION public.audit_events_append_only() FROM anon, authenticated, PUBLIC;
DROP TRIGGER IF EXISTS audit_events_append_only ON public.audit_events;
CREATE TRIGGER audit_events_append_only BEFORE UPDATE OR DELETE ON public.audit_events
  FOR EACH ROW EXECUTE FUNCTION public.audit_events_append_only();

-- ------------------------------------------------------------------------------
-- 7. Notifications (server-created when the other parent acts) + activity read-marks
-- ------------------------------------------------------------------------------
ALTER TABLE public.notifications ADD COLUMN IF NOT EXISTS category text NOT NULL DEFAULT 'info';
ALTER TABLE public.notifications ADD COLUMN IF NOT EXISTS read_at timestamptz;
ALTER TABLE public.notifications ADD COLUMN IF NOT EXISTS entity_type text;
ALTER TABLE public.notifications ADD COLUMN IF NOT EXISTS entity_id text;
ALTER TABLE public.notifications ADD COLUMN IF NOT EXISTS child_ids uuid[] NOT NULL DEFAULT '{}';
DO $$ BEGIN
  ALTER TABLE public.notifications ADD CONSTRAINT notifications_category_check CHECK (category IN ('actie','wijziging','info'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
-- Widen the type list (additive): keep the old values, add the practical sources.
ALTER TABLE public.notifications DROP CONSTRAINT IF EXISTS notifications_type_check;
ALTER TABLE public.notifications ADD CONSTRAINT notifications_type_check CHECK (type IN (
  'reminder','appointment','message','proposal','cost','handover','system',
  'task','belonging','moment','document','agreement','decision','evaluation','care','vacation','budget','attendance'));
CREATE INDEX IF NOT EXISTS idx_notifications_user_created ON public.notifications (user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.activity_reads (
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  item_id text NOT NULL CHECK (char_length(item_id) BETWEEN 1 AND 300),
  read_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, item_id)
);
ALTER TABLE public.activity_reads ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.activity_reads FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.activity_reads TO service_role;

-- ------------------------------------------------------------------------------
-- 8. Evaluations (half-yearly). The content is private to its author; the date
--    drives the "time for an evaluation" reminder.
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.evaluations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  evaluated_on date NOT NULL DEFAULT current_date,
  answers jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_evaluations_user ON public.evaluations (user_id, evaluated_on DESC);
ALTER TABLE public.evaluations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.evaluations FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.evaluations TO service_role;

-- updated_at triggers (function from the Phase 1 migration)
DROP TRIGGER IF EXISTS set_updated_at ON public.belongings;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON public.belongings FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- Lock down again (tables created above) — browser roles never touch tables directly.
REVOKE ALL ON public.tasks, public.documents, public.shared_moments, public.parent_agreements,
              public.audit_events, public.notifications FROM anon, authenticated, PUBLIC;

COMMIT;

-- ===== PART: migrations/20261127000002_release_2026_11.sql =====
-- ==============================================================================
-- RELEASE November 2026 — ALL database changes in one script (run once, in the SQL Editor).
-- Combines these migrations, in order:
--   1. (was) 20261125000001_hardening.sql
--   2. (was) 20261125000002_per_child_pairs.sql
--   3. (was) 20261126000001_circle_pickups.sql
--   4. (was) 20261126000002_personal_and_drafts.sql
--   5. (was) 20261126000004_costs_pots_edit.sql
--   6. (was) 20261126000005_child_access_handover.sql
--   7. (was) 20261127000001_review_fixes.sql
-- Runs as ONE transaction: if any statement fails, NOTHING is applied (fix and re-run).
-- Safe to run twice. Make a database backup first.
-- Deploy the edge functions AFTER this script succeeded.
-- ==============================================================================
BEGIN;


-- ############################################################################
-- ### 20261125000001_hardening.sql
-- ############################################################################
-- ==============================================================================
-- Hardening after the Milestone 1-2 security audit (25 Nov 2026).
-- One transaction, additive, safe to run twice. Run after the Phase 2 migrations.
-- ==============================================================================

-- ------------------------------------------------------------------------------
-- 1. Atomic code attempts (verify / reset codes).
--    The edge function claims an attempt BEFORE comparing the code, so parallel
--    guesses cannot get past the 5-attempt cap.
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.claim_code_attempt(p_id uuid, p_purpose text, p_max int)
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  WITH upd AS (
    UPDATE public.profiles
    SET code_attempts = COALESCE(code_attempts, 0) + 1
    WHERE id = p_id
      AND code_purpose = p_purpose
      AND COALESCE(code_attempts, 0) < p_max
    RETURNING 1
  )
  SELECT EXISTS (SELECT 1 FROM upd);
$$;
REVOKE ALL ON FUNCTION public.claim_code_attempt(uuid, text, int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_code_attempt(uuid, text, int) TO service_role;

-- ------------------------------------------------------------------------------
-- 2. GoTrue mirror: never copy the app's password hash into auth.users.
--    The app uses its own auth; a mirrored hash kept old passwords working on
--    /auth/v1/token after a reset. Always store a random, unusable password.
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.sync_profile_to_auth_user()
RETURNS trigger AS $$
BEGIN
  IF NEW.email IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = NEW.id OR lower(email) = lower(NEW.email)) THEN
      INSERT INTO auth.users (
        instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
        raw_app_meta_data, raw_user_meta_data,
        confirmation_token, recovery_token, email_change_token_new, email_change,
        email_change_token_current, phone_change, phone_change_token, reauthentication_token,
        created_at, updated_at
      ) VALUES (
        '00000000-0000-0000-0000-000000000000'::uuid,
        NEW.id,
        'authenticated',
        'authenticated',
        lower(trim(NEW.email)),
        extensions.crypt(encode(extensions.gen_random_bytes(32), 'hex'), extensions.gen_salt('bf', 10)),
        CASE WHEN NEW.is_verified THEN now() ELSE NULL END,
        '{"provider":"email","providers":["email"]}'::jsonb,
        jsonb_build_object('name', NEW.name, 'usage_mode', NEW.usage_mode),
        '', '', '', '', '', '', '', '',
        NEW.created_at,
        NEW.updated_at
      );

      INSERT INTO auth.identities (
        id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at
      ) VALUES (
        NEW.id,
        NEW.id,
        jsonb_build_object('sub', NEW.id::text, 'email', lower(trim(NEW.email))),
        'email',
        NEW.id::text,
        now(),
        NEW.created_at,
        NEW.updated_at
      ) ON CONFLICT (provider, provider_id) DO NOTHING;
    ELSE
      UPDATE auth.users
      SET
        email = lower(trim(NEW.email)),
        email_confirmed_at = CASE WHEN NEW.is_verified AND email_confirmed_at IS NULL THEN now() ELSE email_confirmed_at END,
        raw_user_meta_data = jsonb_build_object('name', NEW.name, 'usage_mode', NEW.usage_mode),
        updated_at = now()
      WHERE id = NEW.id OR lower(email) = lower(NEW.email);
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, extensions, auth;

-- Scramble every password hash that was already mirrored.
DO $$
BEGIN
  IF to_regclass('auth.users') IS NOT NULL THEN
    UPDATE auth.users u
    SET encrypted_password = extensions.crypt(encode(extensions.gen_random_bytes(32), 'hex'), extensions.gen_salt('bf', 10))
    FROM public.profiles p
    WHERE p.id = u.id;
  END IF;
EXCEPTION WHEN insufficient_privilege THEN
  RAISE WARNING 'Could not scramble auth.users passwords (insufficient privilege). Do it manually, see DEPLOY-HARDENING.md.';
END;
$$;

-- ------------------------------------------------------------------------------
-- 3. Account deletion.
--    Append-only step tables blocked the FK "ON DELETE SET NULL" (which is an UPDATE),
--    so deleting an account with cost history failed. Allow exactly that: an update
--    whose only changes are columns becoming NULL. Everything else stays forbidden.
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.costs_forbid_update() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  only_nulled boolean;
BEGIN
  SELECT COALESCE(bool_and(n.value = 'null'::jsonb), false)
  INTO only_nulled
  FROM jsonb_each(to_jsonb(NEW)) n
  JOIN jsonb_each(to_jsonb(OLD)) o USING (key)
  WHERE n.value IS DISTINCT FROM o.value;
  IF only_nulled THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'append-only table %: rows cannot be changed', TG_TABLE_NAME;
END $$;
REVOKE ALL ON FUNCTION public.costs_forbid_update() FROM anon, authenticated, PUBLIC;

-- budget_steps keep the shared history; the actor is anonymised instead of deleted.
ALTER TABLE public.budget_steps ALTER COLUMN actor_id DROP NOT NULL;

-- Deleting a profile must not wipe the other parent's messages: the conversation stays,
-- only the creator reference becomes NULL.
DO $$
DECLARE
  c record;
BEGIN
  FOR c IN
    SELECT con.conname
    FROM pg_constraint con
    JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = ANY (con.conkey)
    WHERE con.conrelid = 'public.conversations'::regclass
      AND con.contype = 'f'
      AND a.attname = 'created_by'
  LOOP
    EXECUTE format('ALTER TABLE public.conversations DROP CONSTRAINT %I', c.conname);
  END LOOP;
  ALTER TABLE public.conversations
    ADD CONSTRAINT conversations_created_by_fkey
    FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL;
END;
$$;

-- ------------------------------------------------------------------------------
-- 4. Old rate-limit rows are pruned by the functions; index for that delete.
-- ------------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_auth_rate_events_created_at ON public.auth_rate_events (created_at);


-- ############################################################################
-- ### 20261125000002_per_child_pairs.sql
-- ############################################################################
-- ==============================================================================
-- Per-child co-parents (25 Nov 2026).
-- A parent can share child 1 with father A and child 2 with father B. Every shared record is
-- addressed to exactly ONE other parent (other_parent_id) and is only visible to that parent when
-- every child of the record is linked to both parents (enforced in the edge functions).
--
-- Client rules applied to EXISTING data (approved 25 Nov 2026):
--  * Items made while Solo (before the parents connected) stay private until the user shares them.
--  * Items without a child, or with children of different co-parents, become private.
-- Every row that changes visibility is written to public.per_child_backfill_log.
-- One transaction, safe to run twice (the backfill only touches rows not handled before).
-- Run after 20261125000001_hardening.sql.
-- ==============================================================================

-- ------------------------------------------------------------------ 1. columns
ALTER TABLE public.tasks             ADD COLUMN IF NOT EXISTS other_parent_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.belongings        ADD COLUMN IF NOT EXISTS other_parent_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.documents         ADD COLUMN IF NOT EXISTS other_parent_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.shared_moments    ADD COLUMN IF NOT EXISTS other_parent_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.parent_agreements ADD COLUMN IF NOT EXISTS other_parent_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_tasks_other_parent             ON public.tasks (other_parent_id);
CREATE INDEX IF NOT EXISTS idx_belongings_other_parent        ON public.belongings (other_parent_id);
CREATE INDEX IF NOT EXISTS idx_documents_other_parent         ON public.documents (other_parent_id);
CREATE INDEX IF NOT EXISTS idx_shared_moments_other_parent    ON public.shared_moments (other_parent_id);
CREATE INDEX IF NOT EXISTS idx_parent_agreements_other_parent ON public.parent_agreements (other_parent_id);

-- ------------------------------------------------------------------ 2. backfill log
CREATE TABLE IF NOT EXISTS public.per_child_backfill_log (
  id         bigserial PRIMARY KEY,
  table_name text NOT NULL,
  row_id     uuid NOT NULL,
  change     text NOT NULL,          -- 'addressed' | 'private' | 'unaddressed'
  other_parent_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (table_name, row_id)
);
ALTER TABLE public.per_child_backfill_log ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.per_child_backfill_log FROM anon, authenticated, PUBLIC;
REVOKE ALL ON SEQUENCE public.per_child_backfill_log_id_seq FROM anon, authenticated, PUBLIC;

-- ------------------------------------------------------------------ 3. helper
-- The one co-parent who (a) was actively connected with `owner` at time `at` and (b) is linked to
-- EVERY child in `kids`. NULL when there is none or more than one, or when kids is empty.
CREATE OR REPLACE FUNCTION public.per_child_pair(owner uuid, kids uuid[], at timestamptz)
RETURNS uuid
LANGUAGE plpgsql STABLE
SET search_path = public
AS $$
DECLARE
  found uuid[];
BEGIN
  IF owner IS NULL OR kids IS NULL OR coalesce(array_length(kids, 1), 0) = 0 THEN
    RETURN NULL;
  END IF;
  SELECT array_agg(DISTINCT x.other) INTO found
  FROM (
    SELECT CASE WHEN pc.parent_1_id = owner THEN pc.parent_2_id ELSE pc.parent_1_id END AS other
    FROM public.parent_connections pc
    WHERE (pc.parent_1_id = owner OR pc.parent_2_id = owner)
      AND pc.status IN ('active', 'connected')
      AND pc.created_at <= coalesce(at, now())
  ) x
  WHERE x.other IS NOT NULL AND x.other <> owner
    AND NOT EXISTS (
      SELECT 1 FROM unnest(kids) k
      WHERE NOT EXISTS (SELECT 1 FROM public.child_parents cp WHERE cp.child_id = k AND cp.parent_id = x.other)
        AND NOT EXISTS (SELECT 1 FROM public.children c WHERE c.id = k AND c.created_by = x.other)
    );
  IF found IS NULL OR array_length(found, 1) <> 1 THEN
    RETURN NULL;
  END IF;
  RETURN found[1];
END;
$$;
REVOKE ALL ON FUNCTION public.per_child_pair(uuid, uuid[], timestamptz) FROM PUBLIC, anon, authenticated;

-- ------------------------------------------------------------------ 4. backfill: practical tables
-- Only shared, not-yet-handled rows. A row that gets no pair simply stays private (other_parent_id NULL).

-- tasks (user_id, child_ids)
WITH c AS (
  SELECT t.id, public.per_child_pair(t.user_id, coalesce(t.child_ids, CASE WHEN t.child_id IS NULL THEN '{}'::uuid[] ELSE ARRAY[t.child_id] END), t.created_at) AS p
  FROM public.tasks t
  WHERE t.other_parent_id IS NULL
    AND NOT EXISTS (SELECT 1 FROM public.per_child_backfill_log l WHERE l.table_name = 'tasks' AND l.row_id = t.id)
), u AS (
  UPDATE public.tasks t SET other_parent_id = c.p FROM c WHERE t.id = c.id AND c.p IS NOT NULL RETURNING t.id, t.other_parent_id
)
INSERT INTO public.per_child_backfill_log (table_name, row_id, change, other_parent_id)
SELECT 'tasks', c.id, CASE WHEN c.p IS NULL THEN 'private' ELSE 'addressed' END, c.p FROM c
ON CONFLICT DO NOTHING;

-- belongings (created_by, child_id)
WITH c AS (
  SELECT b.id, public.per_child_pair(b.created_by, ARRAY[b.child_id], b.created_at) AS p
  FROM public.belongings b
  WHERE b.other_parent_id IS NULL
    AND NOT EXISTS (SELECT 1 FROM public.per_child_backfill_log l WHERE l.table_name = 'belongings' AND l.row_id = b.id)
), u AS (
  UPDATE public.belongings b SET other_parent_id = c.p FROM c WHERE b.id = c.id AND c.p IS NOT NULL RETURNING b.id
)
INSERT INTO public.per_child_backfill_log (table_name, row_id, change, other_parent_id)
SELECT 'belongings', c.id, CASE WHEN c.p IS NULL THEN 'private' ELSE 'addressed' END, c.p FROM c
ON CONFLICT DO NOTHING;

-- documents (user_id, child_id, is_shared): private documents stay private
WITH c AS (
  SELECT d.id, CASE WHEN d.is_shared IS DISTINCT FROM false AND d.child_id IS NOT NULL
               THEN public.per_child_pair(d.user_id, ARRAY[d.child_id], d.created_at) END AS p
  FROM public.documents d
  WHERE d.other_parent_id IS NULL
    AND NOT EXISTS (SELECT 1 FROM public.per_child_backfill_log l WHERE l.table_name = 'documents' AND l.row_id = d.id)
), u AS (
  UPDATE public.documents d SET other_parent_id = c.p FROM c WHERE d.id = c.id AND c.p IS NOT NULL RETURNING d.id
)
INSERT INTO public.per_child_backfill_log (table_name, row_id, change, other_parent_id)
SELECT 'documents', c.id, CASE WHEN c.p IS NULL THEN 'private' ELSE 'addressed' END, c.p FROM c
ON CONFLICT DO NOTHING;

-- shared_moments (user_id, child_id, visibility / is_private)
WITH c AS (
  SELECT m.id, CASE WHEN coalesce(m.visibility, '') <> 'private' AND NOT coalesce(m.is_private, false) AND m.child_id IS NOT NULL
               THEN public.per_child_pair(m.user_id, ARRAY[m.child_id], m.created_at) END AS p
  FROM public.shared_moments m
  WHERE m.other_parent_id IS NULL
    AND NOT EXISTS (SELECT 1 FROM public.per_child_backfill_log l WHERE l.table_name = 'shared_moments' AND l.row_id = m.id)
), u AS (
  UPDATE public.shared_moments m SET other_parent_id = c.p FROM c WHERE m.id = c.id AND c.p IS NOT NULL RETURNING m.id
)
INSERT INTO public.per_child_backfill_log (table_name, row_id, change, other_parent_id)
SELECT 'shared_moments', c.id, CASE WHEN c.p IS NULL THEN 'private' ELSE 'addressed' END, c.p FROM c
ON CONFLICT DO NOTHING;

-- parent_agreements (user_id, child_ids): agreements and decisions
WITH c AS (
  SELECT a.id, public.per_child_pair(a.user_id, coalesce(a.child_ids, CASE WHEN a.child_id IS NULL THEN '{}'::uuid[] ELSE ARRAY[a.child_id] END), a.created_at) AS p
  FROM public.parent_agreements a
  WHERE a.other_parent_id IS NULL
    AND NOT EXISTS (SELECT 1 FROM public.per_child_backfill_log l WHERE l.table_name = 'parent_agreements' AND l.row_id = a.id)
), u AS (
  UPDATE public.parent_agreements a SET other_parent_id = c.p FROM c WHERE a.id = c.id AND c.p IS NOT NULL RETURNING a.id
)
INSERT INTO public.per_child_backfill_log (table_name, row_id, change, other_parent_id)
SELECT 'parent_agreements', c.id, CASE WHEN c.p IS NULL THEN 'private' ELSE 'addressed' END, c.p FROM c
ON CONFLICT DO NOTHING;

-- ------------------------------------------------------------------ 5. backfill: agenda
-- Appointments made while Solo (no pair at creation time) become private.
WITH c AS (
  SELECT e.id FROM public.calendar_events e
  WHERE e.is_shared IS DISTINCT FROM false AND e.deleted_at IS NULL
    AND public.per_child_pair(e.created_by, coalesce(e.child_ids, '{}'::uuid[]), e.created_at) IS NULL
    AND NOT EXISTS (SELECT 1 FROM public.per_child_backfill_log l WHERE l.table_name = 'calendar_events' AND l.row_id = e.id)
), u AS (
  UPDATE public.calendar_events e SET is_shared = false FROM c WHERE e.id = c.id RETURNING e.id
)
INSERT INTO public.per_child_backfill_log (table_name, row_id, change)
SELECT 'calendar_events', u.id, 'private' FROM u
ON CONFLICT DO NOTHING;

-- ------------------------------------------------------------------ 6. costs: wrong pair (old "first co-parent" rule)
-- A cost record addressed to a co-parent who is not linked to all of its children is taken back
-- to its creator (private). Records already settled are left alone.
WITH c AS (
  SELECT x.id FROM public.expenses x
  WHERE x.other_parent_id IS NOT NULL AND coalesce(array_length(x.child_ids, 1), 0) > 0
    AND x.settlement_id IS NULL AND x.status NOT IN ('verrekend')
    AND EXISTS (
      SELECT 1 FROM unnest(x.child_ids) k
      WHERE NOT EXISTS (SELECT 1 FROM public.child_parents cp WHERE cp.child_id = k AND cp.parent_id = x.other_parent_id)
        AND NOT EXISTS (SELECT 1 FROM public.children ch WHERE ch.id = k AND ch.created_by = x.other_parent_id))
    AND NOT EXISTS (SELECT 1 FROM public.per_child_backfill_log l WHERE l.table_name = 'expenses' AND l.row_id = x.id)
), u AS (
  UPDATE public.expenses x SET other_parent_id = NULL, turn_to_respond = NULL,
    status = CASE WHEN x.status = 'wacht' THEN 'opgeslagen' ELSE x.status END
  FROM c WHERE x.id = c.id RETURNING x.id
)
INSERT INTO public.per_child_backfill_log (table_name, row_id, change)
SELECT 'expenses', u.id, 'unaddressed' FROM u
ON CONFLICT DO NOTHING;

WITH c AS (
  SELECT x.id FROM public.still_needed_items x
  WHERE x.other_parent_id IS NOT NULL AND coalesce(array_length(x.child_ids, 1), 0) > 0
    AND EXISTS (
      SELECT 1 FROM unnest(x.child_ids) k
      WHERE NOT EXISTS (SELECT 1 FROM public.child_parents cp WHERE cp.child_id = k AND cp.parent_id = x.other_parent_id)
        AND NOT EXISTS (SELECT 1 FROM public.children ch WHERE ch.id = k AND ch.created_by = x.other_parent_id))
    AND NOT EXISTS (SELECT 1 FROM public.per_child_backfill_log l WHERE l.table_name = 'still_needed_items' AND l.row_id = x.id)
), u AS (
  UPDATE public.still_needed_items x SET other_parent_id = NULL FROM c WHERE x.id = c.id RETURNING x.id
)
INSERT INTO public.per_child_backfill_log (table_name, row_id, change)
SELECT 'still_needed_items', u.id, 'unaddressed' FROM u
ON CONFLICT DO NOTHING;


-- ############################################################################
-- ### 20261126000001_circle_pickups.sql
-- ############################################################################
-- ==============================================================================
-- Circle, pick-ups and help requests (26 Nov 2026) — used by manage-pickups.
--  * pickup_assignments: who picks up / drops off at a handover or appointment moment
--    (a parent, the other parent, a circle member with the app, or a contact without the app),
--    with the assignee's answer (requested/accepted/declined), "onderweg"/arrival and packed items.
--  * pickup_checkins: "Ik ben onderweg" / arrival confirmations of a parent per moment.
--  * help_requests + help_request_recipients: "Hulp vragen" to chosen circle members.
-- Moments are derived in the app (moment_key = date for handovers, "<event>|<date>" for appointments);
-- a snapshot of date/time/place/title is stored so a caregiver sees the assignment itself.
-- Per-child co-parents: every row stores other_parent_id (the one other parent of its children, or
-- NULL for Solo children); visibility is enforced in the edge function.
-- Additive and idempotent. RLS on, no policies: only the service role (edge functions) has access.
-- ==============================================================================

-- ------------------------------------------------------------------ 1. pick-up assignments
CREATE TABLE IF NOT EXISTS public.pickup_assignments (
  id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  created_by         uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  other_parent_id    uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  moment_key         text NOT NULL CHECK (char_length(moment_key) BETWEEN 1 AND 120),
  moment_type        text NOT NULL DEFAULT 'wissel' CHECK (moment_type IN ('wissel','afspraak')),
  moment_date        date NOT NULL,
  moment_time        text CHECK (moment_time IS NULL OR moment_time ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  place              text CHECK (place IS NULL OR char_length(place) <= 200),
  title              text CHECK (title IS NULL OR char_length(title) <= 200),
  child_ids          uuid[] NOT NULL CHECK (cardinality(child_ids) BETWEEN 1 AND 20),
  assignee_type      text NOT NULL CHECK (assignee_type IN ('parent','caregiver','contact')),
  assignee_parent_id uuid REFERENCES public.profiles(id) ON DELETE CASCADE,
  caregiver_id       uuid REFERENCES public.family_caregivers(id) ON DELETE CASCADE,
  status             text NOT NULL DEFAULT 'requested' CHECK (status IN ('requested','accepted','declined','withdrawn','done')),
  responded_at       timestamptz,
  reason             text CHECK (reason IS NULL OR char_length(reason) <= 300),
  packed_items       text[] NOT NULL DEFAULT '{}',
  on_the_way_at      timestamptz,
  arrived_at         timestamptz,
  withdrawn_by       uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  withdrawn_at       timestamptz,
  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT pickup_assignments_assignee_check CHECK (
    (assignee_type = 'parent' AND assignee_parent_id IS NOT NULL AND caregiver_id IS NULL)
    OR (assignee_type IN ('caregiver','contact') AND caregiver_id IS NOT NULL AND assignee_parent_id IS NULL)
  )
);
CREATE INDEX IF NOT EXISTS idx_pickup_assignments_created_by   ON public.pickup_assignments (created_by);
CREATE INDEX IF NOT EXISTS idx_pickup_assignments_other_parent ON public.pickup_assignments (other_parent_id);
CREATE INDEX IF NOT EXISTS idx_pickup_assignments_caregiver    ON public.pickup_assignments (caregiver_id);
CREATE INDEX IF NOT EXISTS idx_pickup_assignments_moment       ON public.pickup_assignments (moment_key, moment_date);
CREATE INDEX IF NOT EXISTS idx_pickup_assignments_child_ids    ON public.pickup_assignments USING gin (child_ids);
ALTER TABLE public.pickup_assignments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.pickup_assignments FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.pickup_assignments TO service_role;

-- ------------------------------------------------------------------ 2. parent check-ins
CREATE TABLE IF NOT EXISTS public.pickup_checkins (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id         uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  other_parent_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  moment_key      text NOT NULL CHECK (char_length(moment_key) BETWEEN 1 AND 120),
  moment_date     date NOT NULL,
  moment_time     text CHECK (moment_time IS NULL OR moment_time ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  child_ids       uuid[] NOT NULL CHECK (cardinality(child_ids) BETWEEN 1 AND 20),
  kind            text NOT NULL CHECK (kind IN ('onderweg','aangekomen')),
  created_at      timestamptz NOT NULL DEFAULT now()
);
-- once per parent, moment, kind and other parent (children of different co-parents get one each)
CREATE UNIQUE INDEX IF NOT EXISTS uq_pickup_checkins_once
  ON public.pickup_checkins (user_id, moment_key, kind, coalesce(other_parent_id, '00000000-0000-0000-0000-000000000000'::uuid));
CREATE INDEX IF NOT EXISTS idx_pickup_checkins_other_parent ON public.pickup_checkins (other_parent_id);
CREATE INDEX IF NOT EXISTS idx_pickup_checkins_moment       ON public.pickup_checkins (moment_key, moment_date);
ALTER TABLE public.pickup_checkins ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.pickup_checkins FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.pickup_checkins TO service_role;

-- ------------------------------------------------------------------ 3. help requests to the circle
CREATE TABLE IF NOT EXISTS public.help_requests (
  id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  created_by            uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  other_parent_id       uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  child_ids             uuid[] NOT NULL CHECK (cardinality(child_ids) BETWEEN 1 AND 20),
  what                  text NOT NULL CHECK (char_length(what) BETWEEN 1 AND 200),
  req_date              date NOT NULL,
  req_time              text CHECK (req_time IS NULL OR req_time ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  status                text NOT NULL DEFAULT 'open' CHECK (status IN ('open','accepted','declined','withdrawn')),
  accepted_caregiver_id uuid REFERENCES public.family_caregivers(id) ON DELETE SET NULL,
  accepted_at           timestamptz,
  withdrawn_at          timestamptz,
  created_at            timestamptz NOT NULL DEFAULT now(),
  updated_at            timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_help_requests_created_by   ON public.help_requests (created_by);
CREATE INDEX IF NOT EXISTS idx_help_requests_other_parent ON public.help_requests (other_parent_id);
CREATE INDEX IF NOT EXISTS idx_help_requests_date         ON public.help_requests (req_date);
ALTER TABLE public.help_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.help_requests FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.help_requests TO service_role;

CREATE TABLE IF NOT EXISTS public.help_request_recipients (
  request_id   uuid NOT NULL REFERENCES public.help_requests(id) ON DELETE CASCADE,
  caregiver_id uuid NOT NULL REFERENCES public.family_caregivers(id) ON DELETE CASCADE,
  status       text NOT NULL DEFAULT 'requested' CHECK (status IN ('requested','accepted','declined','closed')),
  responded_at timestamptz,
  reason       text CHECK (reason IS NULL OR char_length(reason) <= 300),
  created_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (request_id, caregiver_id)
);
CREATE INDEX IF NOT EXISTS idx_help_request_recipients_caregiver ON public.help_request_recipients (caregiver_id);
ALTER TABLE public.help_request_recipients ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.help_request_recipients FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.help_request_recipients TO service_role;


-- ############################################################################
-- ### 20261126000002_personal_and_drafts.sql
-- ############################################################################
-- ==============================================================================
-- WP2 (26 Nov 2026): personal data, message drafts and chat agreements.
--  * conversation_reads.draft: the user's own unsent text per conversation (private; only the
--    owner of the read row ever sees it, through manage-messages save-draft / list).
--  * message_agreements: "Akkoord geven" on a question in a conversation. Messages are append-only,
--    so the agreement is its own row (one per message); both parents of the conversation see it.
--  * personal_entries: owner-only personal data (Mijn houvast, wissel-log, solo logbook, safety
--    reports, the saved Co conversation). Never shared, never read by another user; manage-personal
--    only ever filters on the session user.
-- One transaction, idempotent. No policies: only the edge functions (service role) read these tables.
-- ==============================================================================

-- ------------------------------------------------------------------ 1. drafts
ALTER TABLE public.conversation_reads ADD COLUMN IF NOT EXISTS draft text;
ALTER TABLE public.conversation_reads ADD COLUMN IF NOT EXISTS draft_updated_at timestamptz;
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'conversation_reads_draft_len') THEN
    ALTER TABLE public.conversation_reads
      ADD CONSTRAINT conversation_reads_draft_len CHECK (draft IS NULL OR char_length(draft) <= 4000);
  END IF;
END $$;

-- ------------------------------------------------------------------ 2. agreements in a conversation
CREATE TABLE IF NOT EXISTS public.message_agreements (
  message_id uuid PRIMARY KEY REFERENCES public.messages(id) ON DELETE CASCADE,
  conversation_id uuid NOT NULL REFERENCES public.conversations(id) ON DELETE CASCADE,
  agreed_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  label text NOT NULL CHECK (char_length(label) BETWEEN 1 AND 200),
  event_id uuid REFERENCES public.calendar_events(id) ON DELETE SET NULL,
  confirmation_message_id uuid REFERENCES public.messages(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_message_agreements_conversation ON public.message_agreements (conversation_id);
ALTER TABLE public.message_agreements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.message_agreements FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.message_agreements TO service_role;

-- ------------------------------------------------------------------ 3. personal (owner-only) entries
CREATE TABLE IF NOT EXISTS public.personal_entries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('houvast_zin','houvast_moment','wissel_log','solo_note','safety_report','co_chat')),
  data jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(data) = 'object' AND pg_column_size(data) <= 131072),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_personal_entries_user_kind ON public.personal_entries (user_id, kind, created_at);
-- At most one saved Co conversation per user.
CREATE UNIQUE INDEX IF NOT EXISTS uq_personal_entries_co_chat ON public.personal_entries (user_id) WHERE kind = 'co_chat';

DROP TRIGGER IF EXISTS trg_personal_entries_updated_at ON public.personal_entries;
CREATE TRIGGER trg_personal_entries_updated_at
  BEFORE UPDATE ON public.personal_entries
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

ALTER TABLE public.personal_entries ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.personal_entries FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.personal_entries TO service_role;


-- ############################################################################
-- ### 20261126000004_costs_pots_edit.sql
-- ############################################################################
-- ==============================================================================
-- WP4 Kosten (26 Nov 2026): expense edit / withdraw / share / reminder steps, and savings pots
-- ("Spaarpotjes") with deposits, per child, per pair (other_parent_id) or private (NULL).
-- Additive and idempotent. Run after 20261125000002_per_child_pairs.sql.
-- All tables are reached only through the manage-expenses edge function (service role):
-- RLS on, no policies, no grants for anon/authenticated.
-- ==============================================================================

-- ------------------------------------------------------------------ 1. expense steps: new step types
-- 'gewijzigd' (creator edited before the other parent responded), 'ingetrokken' (withdrawn),
-- 'gedeeld' (a private expense was shared later), 'herinnering' (reminder sent).
ALTER TABLE public.expense_steps DROP CONSTRAINT IF EXISTS expense_steps_step_type_check;
ALTER TABLE public.expense_steps ADD CONSTRAINT expense_steps_step_type_check CHECK (step_type IN (
  'toegevoegd', 'akkoord', 'ander_voorstel', 'niet_akkoord', 'meer_tijd', 'opmerking', 'verrekend',
  'gewijzigd', 'ingetrokken', 'gedeeld', 'herinnering'
));

-- ------------------------------------------------------------------ 2. savings pots
CREATE TABLE IF NOT EXISTS public.savings_pots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  family_id uuid,
  created_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  child_id uuid REFERENCES public.children(id) ON DELETE SET NULL,
  title text NOT NULL,
  target_amount numeric(10, 2) NOT NULL DEFAULT 0.00,
  current_amount numeric(10, 2) NOT NULL DEFAULT 0.00,
  account_name text,
  iban text,
  color text DEFAULT '#3C6E71',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
-- Pair of a shared pot (NULL = "Alleen jij") and its children.
ALTER TABLE public.savings_pots ADD COLUMN IF NOT EXISTS other_parent_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.savings_pots ADD COLUMN IF NOT EXISTS child_ids uuid[] NOT NULL DEFAULT '{}';
ALTER TABLE public.savings_pots ADD COLUMN IF NOT EXISTS note text;
UPDATE public.savings_pots SET child_ids = ARRAY[child_id] WHERE child_id IS NOT NULL AND cardinality(child_ids) = 0;
-- iban / account_name are legacy columns: the app neither reads nor writes them.

CREATE INDEX IF NOT EXISTS idx_savings_pots_child ON public.savings_pots (child_id);
CREATE INDEX IF NOT EXISTS idx_savings_pots_created_by ON public.savings_pots (created_by);
CREATE INDEX IF NOT EXISTS idx_savings_pots_other_parent ON public.savings_pots (other_parent_id);

-- Deposits: append/delete only (no edits); the pot's current_amount is kept equal to their sum.
CREATE TABLE IF NOT EXISTS public.savings_pot_deposits (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  pot_id uuid NOT NULL REFERENCES public.savings_pots(id) ON DELETE CASCADE,
  created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  amount numeric(10, 2) NOT NULL CHECK (amount > 0),
  date date NOT NULL DEFAULT CURRENT_DATE,
  note text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_savings_pot_deposits_pot ON public.savings_pot_deposits (pot_id);

-- Legacy pots with a balance but no deposits get one opening deposit (idempotent).
INSERT INTO public.savings_pot_deposits (pot_id, created_by, amount, date, note)
SELECT p.id, p.created_by, p.current_amount, p.created_at::date, 'start'
FROM public.savings_pots p
WHERE p.current_amount > 0
  AND NOT EXISTS (SELECT 1 FROM public.savings_pot_deposits d WHERE d.pot_id = p.id);

-- ------------------------------------------------------------------ 3. lockdown
-- schema.sql once created savings_pots with a public policy and grants: remove them.
DROP POLICY IF EXISTS "Public savings_pots all" ON public.savings_pots;
ALTER TABLE public.savings_pots ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.savings_pots FROM anon, authenticated, PUBLIC;
ALTER TABLE public.savings_pot_deposits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.savings_pot_deposits FROM anon, authenticated, PUBLIC;
-- The edge functions use the service role (uuid keys: no sequences to grant).
GRANT ALL ON TABLE public.savings_pots, public.savings_pot_deposits TO service_role;


-- ############################################################################
-- ### 20261126000005_child_access_handover.sql
-- ############################################################################
-- ==============================================================================
-- WP5 (26 Nov 2026): per-child parent access ("Gezag en toegang"), custody provenance,
-- per-child schedule confirmation, handover drafts + timed handover notifications.
--
-- Product decision (approved): the DEFAULT stays exactly what the app allowed before this migration.
-- Every linked parent of a child gets a `legacy_baseline` row with view/propose/edit for every section.
-- Self-reported custody (gezag) NEVER grants or removes access. Changes to another parent's access
-- only become effective after that parent's response (child_permission_requests); see
-- supabase/functions/_shared/parent-permissions.ts for the full rule.
--
-- Additive and idempotent. One transaction. Run after 20261125000002_per_child_pairs.sql.
-- All access goes through edge functions with the service role (RLS on, no policies).
-- ==============================================================================

-- ------------------------------------------------------------------ 1. effective access per child / parent / section
CREATE TABLE IF NOT EXISTS public.child_parent_permissions (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  child_id    uuid NOT NULL REFERENCES public.children(id) ON DELETE CASCADE,
  parent_id   uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  section     text NOT NULL CHECK (char_length(section) BETWEEN 1 AND 40),
  can_view    boolean NOT NULL DEFAULT true,
  can_propose boolean NOT NULL DEFAULT true,
  can_edit    boolean NOT NULL DEFAULT true,
  granted_by  uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  -- legacy_baseline = default (same as before); self_restriction = the parent limited their own access;
  -- agreed = changed after the affected parent / the other parent agreed (child_permission_requests);
  -- reviewed = set by an approved legal/privacy review procedure (never by the app itself).
  basis       text NOT NULL DEFAULT 'legacy_baseline' CHECK (basis IN ('legacy_baseline','self_restriction','agreed','reviewed')),
  approved_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (child_id, parent_id, section),
  -- seeing nothing means proposing/editing nothing
  CHECK (can_view OR (NOT can_propose AND NOT can_edit))
);
CREATE INDEX IF NOT EXISTS idx_child_parent_permissions_parent ON public.child_parent_permissions (parent_id);
ALTER TABLE public.child_parent_permissions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.child_parent_permissions FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.child_parent_permissions TO service_role;

-- Pending changes: never effective until answered by the parent who must agree.
CREATE TABLE IF NOT EXISTS public.child_permission_requests (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  child_id        uuid NOT NULL REFERENCES public.children(id) ON DELETE CASCADE,
  target_parent_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  requested_by    uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  approver_id     uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  section         text NOT NULL CHECK (char_length(section) BETWEEN 1 AND 40),
  can_view        boolean NOT NULL,
  can_propose     boolean NOT NULL,
  can_edit        boolean NOT NULL,
  status          text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','accepted','declined','withdrawn','expired')),
  responded_at    timestamptz,
  created_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_child_permission_requests_child ON public.child_permission_requests (child_id, status);
CREATE INDEX IF NOT EXISTS idx_child_permission_requests_approver ON public.child_permission_requests (approver_id, status);
-- at most one open request per child / target / section
CREATE UNIQUE INDEX IF NOT EXISTS uq_child_permission_requests_open
  ON public.child_permission_requests (child_id, target_parent_id, section) WHERE status = 'pending';
ALTER TABLE public.child_permission_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.child_permission_requests FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.child_permission_requests TO service_role;

-- Baseline backfill: every linked parent (child_parents + creator) x every section, full rights.
-- Keep in sync with SECTIONS in _shared/parent-permissions.ts.
WITH parents AS (
  SELECT cp.child_id, cp.parent_id FROM public.child_parents cp
  UNION
  SELECT c.id, c.created_by FROM public.children c WHERE c.created_by IS NOT NULL
), sections(section) AS (
  VALUES ('basis'), ('school'), ('gezondheid'), ('praktisch'), ('personen'), ('noodkaart'),
         ('agenda'), ('overdracht'), ('kosten'), ('documenten'), ('momentjes'), ('beslissingen'), ('berichten')
)
INSERT INTO public.child_parent_permissions (child_id, parent_id, section, can_view, can_propose, can_edit, granted_by, basis)
SELECT p.child_id, p.parent_id, s.section, true, true, true, NULL, 'legacy_baseline'
FROM parents p CROSS JOIN sections s
ON CONFLICT (child_id, parent_id, section) DO NOTHING;

-- ------------------------------------------------------------------ 2. custody provenance per parent-child relationship
-- Display information only: reported (by one parent) / acknowledged (by the other parent) /
-- verified (independent review, never set by the app) / disputed (the other parent said it is not right).
ALTER TABLE public.child_parents ADD COLUMN IF NOT EXISTS gezag_status text;
ALTER TABLE public.child_parents ADD COLUMN IF NOT EXISTS gezag_provenance text;
ALTER TABLE public.child_parents ADD COLUMN IF NOT EXISTS reported_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.child_parents ADD COLUMN IF NOT EXISTS reported_at timestamptz;
ALTER TABLE public.child_parents ADD COLUMN IF NOT EXISTS acknowledged_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.child_parents ADD COLUMN IF NOT EXISTS acknowledged_at timestamptz;
ALTER TABLE public.child_parents ADD COLUMN IF NOT EXISTS restrictions_note text;
DO $$ BEGIN
  ALTER TABLE public.child_parents ADD CONSTRAINT child_parents_gezag_status_check
    CHECK (gezag_status IS NULL OR gezag_status IN ('gezamenlijk','eenhoofdig','geen','voogd','anders','onbekend'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  ALTER TABLE public.child_parents ADD CONSTRAINT child_parents_gezag_provenance_check
    CHECK (gezag_provenance IS NULL OR gezag_provenance IN ('reported','acknowledged','verified','disputed'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
  ALTER TABLE public.child_parents ADD CONSTRAINT child_parents_restrictions_note_len
    CHECK (restrictions_note IS NULL OR char_length(restrictions_note) <= 2000);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- Backfill from children.custody + practical_notes.custody_meta (text JSON; invalid JSON is skipped).
DO $$
DECLARE
  r record;
  meta jsonb;
  holder text;
  rep uuid;
  status_for text;
  rep_at timestamptz;
BEGIN
  FOR r IN
    SELECT cp.id AS link_id, cp.parent_id, c.custody, c.practical_notes
    FROM public.child_parents cp JOIN public.children c ON c.id = cp.child_id
    WHERE c.custody IS NOT NULL AND cp.gezag_provenance IS NULL
  LOOP
    meta := NULL;
    rep_at := now();
    BEGIN
      meta := (r.practical_notes::jsonb) -> 'custody_meta';
      rep_at := coalesce((meta ->> 'updated_at')::timestamptz, now());
    EXCEPTION WHEN others THEN rep_at := now();
    END;
    holder := meta ->> 'houder';
    rep := NULL;
    IF (meta ->> 'ingevuldDoor') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
      rep := (meta ->> 'ingevuldDoor')::uuid;
      IF NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = rep) THEN rep := NULL; END IF;
    END IF;
    status_for := CASE
      WHEN r.custody = 'gezamenlijk' THEN 'gezamenlijk'
      WHEN r.custody = 'een-ouder' AND holder = r.parent_id::text THEN 'eenhoofdig'
      WHEN r.custody = 'een-ouder' AND holder ~* '^[0-9a-f-]{36}$' THEN 'geen'
      WHEN r.custody = 'anders' AND meta ->> 'detail' = 'voogd' THEN 'voogd'
      WHEN r.custody = 'anders' THEN 'anders'
      ELSE 'onbekend' END;
    UPDATE public.child_parents SET
      gezag_status = status_for,
      gezag_provenance = CASE WHEN coalesce(meta ->> 'bevestigdDoorAnder', '') = 'true' THEN 'acknowledged' ELSE 'reported' END,
      reported_by = rep,
      reported_at = rep_at
    WHERE id = r.link_id;
  END LOOP;
EXCEPTION WHEN others THEN
  RAISE NOTICE 'custody backfill skipped: %', SQLERRM;
END $$;

-- ------------------------------------------------------------------ 3. handover: unshared note drafts (author only)
CREATE TABLE IF NOT EXISTS public.handover_note_drafts (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  moment_id  text NOT NULL CHECK (moment_id ~ '^\d{4}-\d{2}-\d{2}$'),
  content    jsonb NOT NULL DEFAULT '{}'::jsonb,
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, moment_id)
);
ALTER TABLE public.handover_note_drafts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.handover_note_drafts FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.handover_note_drafts TO service_role;

-- ------------------------------------------------------------------ 4. handover: one fixed item per routine per handover
-- Remove duplicate "vast" rows (same handover, same routine), keeping the packed one or else the oldest.
WITH ranked AS (
  SELECT id, row_number() OVER (PARTITION BY moment_id, source_ref ORDER BY is_packed DESC, removed DESC, created_at ASC, id ASC) AS n
  FROM public.handover_checklist_items
  WHERE source = 'vast' AND source_ref IS NOT NULL
)
DELETE FROM public.handover_checklist_items h USING ranked r WHERE h.id = r.id AND r.n > 1;
CREATE UNIQUE INDEX IF NOT EXISTS uq_handover_items_vast
  ON public.handover_checklist_items (moment_id, source_ref) WHERE source = 'vast' AND source_ref IS NOT NULL;

-- ------------------------------------------------------------------ 5. handover: sent-log for timed notifications
-- handover-reminders inserts a row BEFORE sending; the unique key makes every notification at-most-once.
CREATE TABLE IF NOT EXISTS public.handover_notification_log (
  id           bigserial PRIMARY KEY,
  kind         text NOT NULL CHECK (kind IN ('list_ready','evening','received_check')),
  moment_id    text NOT NULL,
  child_key    text NOT NULL,            -- sorted child ids joined with ','
  recipient_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  sent_at      timestamptz NOT NULL DEFAULT now(),
  UNIQUE (kind, moment_id, child_key, recipient_id)
);
CREATE INDEX IF NOT EXISTS idx_handover_notification_log_sent ON public.handover_notification_log (sent_at);
ALTER TABLE public.handover_notification_log ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.handover_notification_log FROM anon, authenticated, PUBLIC;
REVOKE ALL ON SEQUENCE public.handover_notification_log_id_seq FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.handover_notification_log TO service_role;
GRANT ALL ON SEQUENCE public.handover_notification_log_id_seq TO service_role;


-- ############################################################################
-- ### 20261127000001_review_fixes.sql
-- ############################################################################
-- ==============================================================================
-- Review fixes (27 Nov 2026). One transaction, additive, safe to run twice.
-- Run after 20261126000005_child_access_handover.sql and BEFORE deploying the changed functions
-- (custom-auth, manage-expenses and manage-handover use what is created here).
--   1. start_settlement(): atomic start of a settlement (no duplicates on a double tap / parallel calls).
--   2. handover_note_drafts: one draft per author, handover date AND pair (a parent with two co-parents
--      no longer overwrites the note for the other family).
--   3. profiles.password_must_be_set: set when verify-email ran without a password (the stored,
--      possibly attacker-chosen, pre-registration password was replaced by an unusable one).
-- Everything is reached only through the edge functions (service role).
-- ==============================================================================

-- ------------------------------------------------------------------ 1. atomic settlement start
-- Serialises starts per pair (transaction advisory lock), returns an open settlement that already holds
-- one of these expenses instead of inserting a second one, refuses expenses that are settled already,
-- and writes the first settlement step in the same transaction.
CREATE OR REPLACE FUNCTION public.start_settlement(
  p_created_by  uuid,
  p_payer       uuid,
  p_receiver    uuid,
  p_amount      numeric,
  p_period      text,
  p_expense_ids uuid[],
  p_reference   text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF p_payer IS NULL OR p_receiver IS NULL OR p_payer = p_receiver THEN
    RAISE EXCEPTION 'start_settlement: invalid pair' USING ERRCODE = '22023';
  END IF;
  IF p_expense_ids IS NULL OR cardinality(p_expense_ids) = 0 THEN
    RAISE EXCEPTION 'start_settlement: no expenses' USING ERRCODE = '22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtext(
    'settlement:' || least(p_payer, p_receiver)::text || ':' || greatest(p_payer, p_receiver)::text
  ));

  SELECT s.id INTO v_id
  FROM public.settlements s
  WHERE s.status IN ('open', 'nog-te-betalen', 'betaalverzoek-gedeeld', 'aangegeven', 'wacht-op-ontvanger')
    AND s.expense_ids && p_expense_ids
  ORDER BY s.created_at
  LIMIT 1;
  IF v_id IS NOT NULL THEN
    RETURN jsonb_build_object('id', v_id, 'created', false);
  END IF;

  IF EXISTS (SELECT 1 FROM public.expenses e WHERE e.id = ANY (p_expense_ids) AND e.settlement_id IS NOT NULL) THEN
    RAISE EXCEPTION 'start_settlement: an expense is already settled' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.settlements (created_by, payer_id, receiver_id, amount, period, status, expense_ids, reference_code)
  VALUES (p_created_by, p_payer, p_receiver, p_amount, COALESCE(p_period, 'maand'), 'nog-te-betalen', p_expense_ids, p_reference)
  RETURNING id INTO v_id;

  INSERT INTO public.settlement_steps (settlement_id, actor_id, status)
  VALUES (v_id, p_created_by, 'nog-te-betalen');

  RETURN jsonb_build_object('id', v_id, 'created', true);
END;
$$;
REVOKE ALL ON FUNCTION public.start_settlement(uuid, uuid, uuid, numeric, text, uuid[], text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.start_settlement(uuid, uuid, uuid, numeric, text, uuid[], text) TO service_role;

-- ------------------------------------------------------------------ 2. handover note drafts per pair
-- pair_key = the other parent of the note's children ('' = Solo / older app versions); child_ids lets the
-- app show the draft with the right children.
ALTER TABLE public.handover_note_drafts ADD COLUMN IF NOT EXISTS pair_key text NOT NULL DEFAULT '';
ALTER TABLE public.handover_note_drafts ADD COLUMN IF NOT EXISTS child_ids uuid[] NOT NULL DEFAULT '{}';
ALTER TABLE public.handover_note_drafts DROP CONSTRAINT IF EXISTS handover_note_drafts_user_id_moment_id_key;
CREATE UNIQUE INDEX IF NOT EXISTS uq_handover_note_drafts_pair
  ON public.handover_note_drafts (user_id, moment_id, pair_key);
ALTER TABLE public.handover_note_drafts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.handover_note_drafts FROM anon, authenticated, PUBLIC;
GRANT ALL ON TABLE public.handover_note_drafts TO service_role;

-- ------------------------------------------------------------------ 3. password must be set
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS password_must_be_set boolean NOT NULL DEFAULT false;


COMMIT;

-- ===== PART: migrations/20261128000001_invitation_email_status.sql =====
-- ==============================================================================
-- Invitation e-mail delivery status (28 Nov 2026).
-- An invitation row could exist while its e-mail was never sent (e.g. missing PUBLIC_APP_URL or an
-- SMTP error). The app now shows "Niet verstuurd" and offers "Opnieuw versturen".
-- Additive and idempotent. Run after 20261127000002_release_2026_11.sql.
-- ==============================================================================
BEGIN;

ALTER TABLE public.invitations ADD COLUMN IF NOT EXISTS email_status text;        -- 'sent' | 'failed' | NULL (unknown, older rows)
ALTER TABLE public.invitations ADD COLUMN IF NOT EXISTS email_sent_at timestamptz;  -- last successful send
ALTER TABLE public.invitations ADD COLUMN IF NOT EXISTS email_attempts int NOT NULL DEFAULT 0;
DO $$ BEGIN
  ALTER TABLE public.invitations ADD CONSTRAINT invitations_email_status_check
    CHECK (email_status IS NULL OR email_status IN ('sent', 'failed'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

COMMIT;

-- ===== PART: migrations/20261128000002_admin_panel.sql =====
-- =====================================================================
-- Super admin panel (separate project: ouderapp_admin_react)
--
-- 1. profiles.disabled_at / disabled_reason: an admin can disable an account.
--    A disabled account cannot log in and every session is refused (see _shared/session.ts).
-- 2. admin_sessions: admin panel sessions, SEPARATE from user_sessions.
--    Short-lived (8 h absolute, 30 min idle; enforced in admin-api), only the sha256 of the token is stored.
--    A normal app token never works in the admin panel and an admin token never works in the app.
-- 3. admin_audit_log: every admin action (login, logout, view user, disable, enable, revoke sessions…).
--
-- Like every other table: RLS on, no policies, no grants for anon/authenticated.
-- Only the service role (edge function admin-api) can read or write.
--
-- Run BEFORE deploying the updated edge functions (session.ts selects profiles.disabled_at).
-- =====================================================================

-- 1. Disable accounts -------------------------------------------------
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS disabled_at timestamptz;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS disabled_reason text;
CREATE INDEX IF NOT EXISTS idx_profiles_created_at ON public.profiles (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_profiles_last_login ON public.profiles (last_login_at DESC);

-- 2. Admin sessions ---------------------------------------------------
CREATE TABLE IF NOT EXISTS public.admin_sessions (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  admin_id     uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  token_hash   text NOT NULL UNIQUE,
  created_at   timestamptz NOT NULL DEFAULT now(),
  last_seen_at timestamptz NOT NULL DEFAULT now(),
  expires_at   timestamptz NOT NULL,
  revoked_at   timestamptz,
  ip           text,
  user_agent   text
);
CREATE INDEX IF NOT EXISTS idx_admin_sessions_admin ON public.admin_sessions (admin_id);
ALTER TABLE public.admin_sessions ENABLE ROW LEVEL SECURITY;

-- 3. Admin audit log --------------------------------------------------
CREATE TABLE IF NOT EXISTS public.admin_audit_log (
  id         bigserial PRIMARY KEY,
  admin_id   uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  action     text NOT NULL,
  target_id  uuid,
  meta       jsonb NOT NULL DEFAULT '{}'::jsonb,
  ip         text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_admin_audit_created ON public.admin_audit_log (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_admin_audit_target ON public.admin_audit_log (target_id);
ALTER TABLE public.admin_audit_log ENABLE ROW LEVEL SECURITY;

-- Browser roles: nothing. Service role: everything.
REVOKE ALL ON TABLE public.admin_sessions, public.admin_audit_log FROM anon, authenticated;
REVOKE ALL ON SEQUENCE public.admin_audit_log_id_seq FROM anon, authenticated;
GRANT ALL ON TABLE public.admin_sessions, public.admin_audit_log TO service_role;
GRANT USAGE, SELECT ON SEQUENCE public.admin_audit_log_id_seq TO service_role;

-- The super admin never uses the parent app: revoke any app sessions it may still have.
UPDATE public.user_sessions s
   SET revoked_at = now()
  FROM public.profiles p
 WHERE p.id = s.user_id AND p.role = 'superadmin' AND s.revoked_at IS NULL;
