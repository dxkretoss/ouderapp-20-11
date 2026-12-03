-- One free trial per person (3 Dec 2026). Remembers WHICH e-mail already used the trial, also after the account is deleted,
-- so a new account with the same e-mail does not get a second trial. Only a hash of the normalised e-mail is stored.
-- Normalised: lowercase, no "+tag", and for Gmail no dots (googlemail.com = gmail.com). Idempotent.
BEGIN;

-- Visible flag on the profile (admin panel, quick checks). The table below is what survives account deletion.
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS trial_used boolean NOT NULL DEFAULT false;

CREATE TABLE IF NOT EXISTS public.trial_claims (
  email_hash text PRIMARY KEY,
  user_id    uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  claimed_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.trial_claims ENABLE ROW LEVEL SECURITY;

-- Everyone who already had a trial (or any subscription) counts as used.
INSERT INTO public.trial_claims (email_hash, user_id)
SELECT encode(sha256(convert_to(
         (CASE WHEN b.dom = 'gmail.com' THEN replace(b.local_part, '.', '') ELSE b.local_part END) || '@' || b.dom, 'utf8')), 'hex'),
       b.id
FROM (
  SELECT p.id,
         split_part(split_part(lower(trim(p.email)), '@', 1), '+', 1) AS local_part,
         CASE WHEN split_part(lower(trim(p.email)), '@', 2) = 'googlemail.com' THEN 'gmail.com'
              ELSE split_part(lower(trim(p.email)), '@', 2) END AS dom
  FROM public.profiles p
  WHERE EXISTS (SELECT 1 FROM public.subscriptions s WHERE s.payer_user_id = p.id)
) AS b
ON CONFLICT (email_hash) DO NOTHING;

-- Everyone who already had a subscription has used the trial.
UPDATE public.profiles p SET trial_used = true
WHERE p.trial_used = false AND EXISTS (SELECT 1 FROM public.subscriptions s WHERE s.payer_user_id = p.id);

COMMIT;
