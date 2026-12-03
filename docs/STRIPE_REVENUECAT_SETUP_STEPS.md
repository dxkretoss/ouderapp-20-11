# Stripe + RevenueCat setup: steps done and steps still to do

Written 3 December 2026. Everything below was done in **sandbox / test mode**. Repeat it in live mode before real payments.
Chosen setup: plans live in **Stripe**, RevenueCat sits on top through its **Stripe Billing** integration. (See docs/SUBSCRIPTION_PLAN.md section 6.1.)

Plans:
| Plan | Monthly | Yearly |
|---|---|---|
| Family | EUR 14.99 | EUR 119.99 |
| Solo | EUR 9.99 | EUR 79.99 |

All plans: 14-day free trial.

---

## PART A: Done so far

### A1. RevenueCat project
1. Create a RevenueCat account.
2. Create the project **Ouderschap & Co** (the project dropdown, top left, then Create new project).

### A2. Stripe account (sandbox)
1. Open the Stripe dashboard. Use the **New business sandbox** (banner "You're testing in a sandbox").
2. In the Stripe App Marketplace, install the **RevenueCat** app (marketplace.stripe.com/apps/revenuecat), in the sandbox.
3. In the app, click **Connect to RevenueCat** and choose the Ouderschap & Co project.

### A3. Connect Stripe in RevenueCat
1. RevenueCat > **Web** (left sidebar).
2. Click **Connect Stripe** and approve the connection for the same sandbox.
3. Step 1 "Connect Stripe" shows a tick.
Note: a "RevenueCat Billing" web app was also created along the way (name: "Ouderschap & Co (RevenueCat Billing)"). It stays unused. Do not create products there.

### A4. Create the plans in Stripe
1. Stripe > **Product catalog** > **Create product**.
2. Product **Family**: recurring prices EUR 14.99 per month and EUR 119.99 per year.
3. Product **Solo**: recurring prices EUR 9.99 per month and EUR 79.99 per year.
4. Do NOT add a Stripe "Trial" (that feature asks for a separate trial price). The 14 days are applied in our checkout code (`trial_period_days: 14`).

### A5. Add the Stripe config in RevenueCat
1. RevenueCat > **Web** > tab **Stripe Billing** (third tab, not RevenueCat Billing).
2. Step 2 **Add Stripe config**:
   - Configuration name: Ouderschap & Co (Stripe)
   - Stripe account: New business sandbox
   - **Stripe Managed Payments** checkbox: left OFF (3.5% fee, a business decision for the client).
3. Save.

### A6. Import the prices
1. Step 3 **Import Stripe products and prices**.
2. Tick all four prices (Solo 9.99 monthly, Solo 79.99 yearly, Family 14.99 monthly, Family 119.99 yearly).
3. In the "Free trial" column enter **14 days** on all four. (This must match the trial in our checkout code.)
4. Click **Import**.

### A7. Entitlements
1. RevenueCat > **Product catalog > Entitlements**.
2. **New entitlement**: identifier `family`, display name Family.
3. **New entitlement**: identifier `solo`, display name Solo.
4. Open `family` > **Attach** > the two Family prices.
5. Open `solo` > **Attach** > the two Solo prices.
6. Leave the default `ouderschap_co_pro` entitlement alone (it holds Test Store products).

### A8. Offering
1. RevenueCat > **Product catalog > Offerings** > open `default` (it already existed).
2. **Edit**. Delete the three default Test Store packages (Monthly, Yearly, Lifetime).
3. Add four packages. For each, pick the product only in the **Stripe** row (leave Test Store and RevenueCat Billing as "No product"):
   | Identifier | Description | Stripe product |
   |---|---|---|
   | family_monthly | Family monthly | Family EUR 14.99 monthly |
   | family_yearly | Family yearly | Family EUR 119.99 yearly |
   | solo_monthly | Solo monthly | Solo EUR 9.99 monthly |
   | solo_yearly | Solo yearly | Solo EUR 79.99 yearly |
4. **Save**.

---

## PART B: Still to do (needs code first)

### B1. Look up the user id metadata key
Read RevenueCat's "Stripe Billing" documentation and find the exact metadata field that carries our user id (RevenueCat "app user id") on the Stripe checkout/subscription. Without it, RevenueCat cannot match a purchase to a parent. Our `billing-checkout` function adds it on the server.

### B2. Build the code (see docs/SUBSCRIPTION_PLAN.md)
- Database tables (plans, settings, subscriptions, events, lifecycle).
- Supabase functions: `billing-checkout`, `billing-status`, `revenuecat-webhook`, `billing-portal`, `billing-takeover`, scheduled `account-lifecycle`.
- App screens: plan choice, subscription page, banners, read-only state.
- Admin panel: Subscriptions page and price settings.

### B3. Secrets (Supabase function secrets, never in the app or in chat)
- `STRIPE_SECRET_KEY` (Stripe > Developers > API keys, the sandbox secret key).
- `REVENUECAT_API_KEY_SECRET` (RevenueCat > API keys, the secret key).
- `REVENUECAT_WEBHOOK_AUTH` (a long random string we choose).

### B4. RevenueCat webhook
1. After `revenuecat-webhook` is deployed: RevenueCat > **Integrations > Webhooks**.
2. URL: `https://<project>.supabase.co/functions/v1/revenuecat-webhook`.
3. Authorization header: the same string as `REVENUECAT_WEBHOOK_AUTH`.
4. Send a test event and check it arrives.

### B5. Stripe Customer Portal (upgrades, cancel)
1. Stripe > Settings > Billing > **Customer portal**.
2. Turn it on. Allow: cancel subscription, update payment method, **switch plans** (Family and Solo prices).
3. Proration: choose "prorate and invoice immediately" so an upgrade charges only the difference now.

### B6. Test in sandbox
1. Stripe test card: 4242 4242 4242 4242, any future date, any CVC.
2. Buy a plan, check it shows in RevenueCat > Customers and that the webhook updates our database.
3. Upgrade Solo to Family after a few days (or use a test clock): check the prorated amount.
4. Cancel, let it expire: check read-only starts.

### B7. Go live (later)
1. Stripe: complete business verification, create the same products and prices in live mode.
2. RevenueCat: connect the live Stripe account, import the live prices, attach them to the same entitlements and offering.
3. Replace the sandbox keys with live keys in the Supabase secrets.
4. Make one real small purchase and refund it.

### B8. Mobile (later, separate phase)
Needs a native wrapper (Capacitor), Apple Developer and Google Play accounts, store products, and the RevenueCat SDK (`@revenuecat/purchases-capacitor`). See SUBSCRIPTION_PLAN.md section 6.1.3 and 6.1.4.

---

## Open decisions to confirm with the client
- Stripe Managed Payments (3.5% fee, handles tax/disputes): on or off? Currently off.
- VAT: Stripe Tax and prices including VAT?
- Upgrade rule: pay only the difference (recommended) or restart at the full price.
- Existing users on release, payer rules, and the other questions in SUBSCRIPTION_PLAN.md section 10.
