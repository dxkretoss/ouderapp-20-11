-- ==============================================================================
-- Subscriptions (3 Dec 2026): plans, settings, subscriptions, webhook event log.
-- Additive and idempotent. See docs/SUBSCRIPTION_PLAN.md (section 2a = final rules).
-- Everything here is written ONLY by edge functions (service role). RLS is on with no policies,
-- so the browser can never read or change a subscription directly.
-- ==============================================================================
BEGIN;

-- Settings (prices live in subscription_plans, the rest here). Values are JSON.
CREATE TABLE IF NOT EXISTS public.billing_settings (
  key        text PRIMARY KEY,
  value      jsonb NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.billing_settings (key, value) VALUES
  ('trial_days',             '14'::jsonb),   -- applied in the Stripe checkout; keep equal to the trial in RevenueCat
  ('read_only_months',       '12'::jsonb),   -- read-only access after the paid period ends
  ('takeover_notice_days',   '7'::jsonb),    -- extra warning before a cancelled Family plan ends
  ('deletion_reminder_days', '30'::jsonb),   -- reminder before the data is deleted
  ('enforce',                'false'::jsonb) -- master switch: false = every user keeps full access (rollout)
ON CONFLICT (key) DO NOTHING;

-- The four plans. stripe_price_id is filled in from the Stripe dashboard (see DEPLOY-SUBSCRIPTIONS.md).
CREATE TABLE IF NOT EXISTS public.subscription_plans (
  id              text PRIMARY KEY,                       -- family_month | family_year | solo_month | solo_year
  plan            text NOT NULL CHECK (plan IN ('family', 'solo')),
  "interval"      text NOT NULL CHECK ("interval" IN ('month', 'year')),
  price_cents     integer NOT NULL CHECK (price_cents >= 0),
  currency        text NOT NULL DEFAULT 'eur',
  stripe_price_id text UNIQUE,
  active          boolean NOT NULL DEFAULT true,
  sort_order      integer NOT NULL DEFAULT 0,
  updated_at      timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.subscription_plans (id, plan, "interval", price_cents, sort_order) VALUES
  ('family_month', 'family', 'month', 1499, 1),
  ('family_year',  'family', 'year', 11999, 2),
  ('solo_month',   'solo',   'month',  999, 3),
  ('solo_year',    'solo',   'year',  7999, 4)
ON CONFLICT (id) DO NOTHING;

-- One row per paid relationship. The payer is the parent who bought it.
CREATE TABLE IF NOT EXISTS public.subscriptions (
  id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  payer_user_id         uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  plan                  text NOT NULL CHECK (plan IN ('family', 'solo')),
  "interval"            text NOT NULL CHECK ("interval" IN ('month', 'year')),
  status                text NOT NULL CHECK (status IN ('trialing', 'active', 'past_due', 'expired')),
  trial_ends_at         timestamptz,
  current_period_end    timestamptz,
  cancel_at_period_end  boolean NOT NULL DEFAULT false,
  ended_at              timestamptz,                       -- when access ended (EXPIRATION); read-only starts here
  source                text NOT NULL DEFAULT 'stripe',
  product_id            text,                              -- store / Stripe price id as RevenueCat reports it
  rc_transaction_id     text,                              -- RevenueCat original_transaction_id
  stripe_customer_id    text,
  last_event_ms         bigint NOT NULL DEFAULT 0,         -- ignore webhook events older than this (out-of-order delivery)
  created_at            timestamptz NOT NULL DEFAULT now(),
  updated_at            timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS subscriptions_payer_tx_uq ON public.subscriptions (payer_user_id, rc_transaction_id) WHERE rc_transaction_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS subscriptions_payer_idx ON public.subscriptions (payer_user_id);

-- Our own link user -> Stripe customer (created in billing-checkout, used by billing-portal).
CREATE TABLE IF NOT EXISTS public.billing_customers (
  user_id            uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  stripe_customer_id text NOT NULL UNIQUE,
  created_at         timestamptz NOT NULL DEFAULT now()
);

-- Append-only log of every provider event; event_id makes webhooks idempotent. Source for admin revenue figures.
CREATE TABLE IF NOT EXISTS public.subscription_events (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id     text NOT NULL UNIQUE,
  source       text NOT NULL,
  event_type   text NOT NULL,
  user_id      uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  plan         text,
  amount_cents integer,
  currency     text,
  payload      jsonb,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS subscription_events_user_idx ON public.subscription_events (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS subscription_events_type_idx ON public.subscription_events (event_type, created_at DESC);

ALTER TABLE public.billing_settings     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscription_plans   ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscriptions        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.billing_customers    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscription_events  ENABLE ROW LEVEL SECURITY;

COMMIT;
