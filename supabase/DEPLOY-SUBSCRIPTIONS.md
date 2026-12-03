# Deploy: subscriptions, phase 1 (3 Dec 2026)

Backend only. Nothing changes for users until `enforce` is switched on. The app screens are not built yet.
Rules: docs/SUBSCRIPTION_PLAN.md section 2a. Dashboard setup: docs/STRIPE_REVENUECAT_SETUP_STEPS.md.

## 1. Database
Run `migrations/20261203000001_subscriptions.sql` in the Supabase SQL editor (idempotent). It creates
`billing_settings`, `subscription_plans` (4 plans seeded), `subscriptions`, `billing_customers`, `subscription_events`, all with RLS on and no policies (edge functions only).

## 2. Fill in the Stripe price ids
The checkout and the webhook map plans by the Stripe **price id**. Copy each id from Stripe (Product catalog > product > the price > Copy price ID) and run:

```sql
update subscription_plans set stripe_price_id = 'price_...' where id = 'family_month';
update subscription_plans set stripe_price_id = 'price_...' where id = 'family_year';
update subscription_plans set stripe_price_id = 'price_...' where id = 'solo_month';
update subscription_plans set stripe_price_id = 'price_...' where id = 'solo_year';
```
Use the **sandbox** ids now; replace them with the live ids when going live. A wrong id makes the webhook answer 500 "UNKNOWN_PRODUCT" (RevenueCat retries, so it applies once fixed).

## 3. Secrets (Supabase > Edge Functions > Secrets; never in the app)
| Secret | Value |
|---|---|
| `STRIPE_SECRET_KEY` | Stripe sandbox secret key (`sk_test_...`) |
| `REVENUECAT_WEBHOOK_AUTH` | a long random string you choose |
| `PUBLIC_APP_URL` / `APP_ORIGINS` | already used by invitations; the checkout return URLs use them |

## 4. Deploy the functions
```
supabase functions deploy billing-status billing-checkout billing-portal revenuecat-webhook --no-verify-jwt
```

## 5. RevenueCat webhook
RevenueCat > Integrations > Webhooks > New:
- URL: `https://<project>.supabase.co/functions/v1/revenuecat-webhook`
- Authorization header: the same string as `REVENUECAT_WEBHOOK_AUTH`
- Environment: sandbox first. Send a TEST event; the function answers 200.

## 6. Stripe Customer Portal
Stripe > Settings > Billing > Customer portal: enable cancel, update payment method and **switch plans** (Family and Solo prices), proration "prorate and invoice immediately".

## 7. Check it works (sandbox)
1. Call `billing-status` (action `status`) with a session: you get `entitlement` (state `none` until you buy) and the 4 plans.
2. Call `billing-checkout` (action `create`, `plan_id: "solo_month"`): open the returned `url`, pay with card `4242 4242 4242 4242`.
3. In RevenueCat > Customers: the purchase appears under your user id. In the Supabase table `subscription_events` an `INITIAL_PURCHASE` row appears and `subscriptions` gets a `trialing` row.
4. `billing-status` now answers state `trialing`.
5. If step 3 shows an anonymous RevenueCat user, the metadata key `app_user_id` is not being read: in RevenueCat > the Stripe config check the "metadata field key" is `app_user_id`.

## 8. Switching enforcement on (later, when the app screens exist)
```sql
update billing_settings set value = 'true'::jsonb where key = 'enforce';
```
Until then `getEntitlement` still computes the real state, but `requireWrite / requireShared / requireAi` let everyone through.

## Not wired yet
- The guards (`requireWrite`, `requireShared`, `requireAi` in `_shared/entitlement.ts`) are not yet called from the `manage-*` and `ai-*` functions.
- Takeover, the daily lifecycle job (reminders, deletion), app screens, admin pages.

## Unverified (no Deno here)
The functions were not run or type-checked. Deploy to the sandbox project first and watch the function logs on the first purchase. RevenueCat webhook field names (`period_type`, `expiration_at_ms`, `original_transaction_id`, `new_product_id`) follow RevenueCat's format from memory; compare with the first real event in `subscription_events.payload`.
