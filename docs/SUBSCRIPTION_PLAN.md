# Subscription feature: implementation plan

> Status: **plan only, nothing built yet.** Based on the client's message (Family / Solo plans, trial, read-only period, Stripe + RevenueCat, admin overview) and a check of the current code.

## 1. What exists today

| Area | Today |
|---|---|
| Subscription UI | `src/routes/abonnement.jsx` + `src/lib/abonnement.js`: a **client-side mock** (hard-coded `status: "actief"`, plans maand 4,99 / jaar 49, a "bewaarplan" at 2,00). Nothing is stored or enforced. |
| Family concept | No `families` table. A "family" is derived from `children` + `child_parents` (see `_shared/access.ts`, `family-caregivers.ts`). Co-parents are per child. |
| Backend | Supabase edge functions with a custom session (`_shared/session.ts`), one `manage-*` function per domain, scheduled `handover-reminders`. |
| AI | `_shared/ai-openai.ts` has a per-user rate limit (20/min, 300/day, env-overridable) used by `ai-assistant`, `ai-coach`, `ai-tools`, `co-assistant`. |
| Admin | Separate project (`ouderapp_admin_react`) talking to `admin-api`: dashboard, users, settings. |

The mock page is replaced, not extended. The old prices and "bewaarplan" are dropped.

## 2. Product rules (from the client)

**Plans** (prices are settings, not code): Family €14.99/mo or €119.99/yr. Solo €9.99/mo or €79.99/yr. No weekly plan. Every plan starts with a 14-day free trial.

**Family**: access is checked per family, not per payer. One parent pays, the other has full access on their own account. The payer cannot see whether the other parent is active and cannot block them. If the payer cancels, the other parent is told well in advance and can take over.

**Solo**: everything that works without the other parent (agenda, costs, tasks, documents, personal log, Co, tips). Shared messages, agreements and proposals need Family. Inviting the other parent is always allowed (see 2a: after the trial the co-parent is read-only on Solo; the 30-day overlap was dropped).

**No subscription**: app closed. After cancelling, access lasts to the end of the paid period. Then 12 months of read-only (read and download own history, no adding, AI off). One month before the end a reminder, then data is deleted unless they subscribe. Deleting account and data is always possible.

**In-app**: Restore purchases, Manage/cancel subscription, Delete account, reminder before yearly renewal.
**AI**: generous daily limit for Co (also in trial); safety checks always on.
**Admin**: plan, status (trial / active / cancelled / read-only), renewals, cancellations, revenue per month.

## 2a. Final decisions (3 December 2026, from the product owner)

These override anything below that says otherwise.

1. **Trial:** the user picks a plan and enters card details in the Stripe checkout. The first **14 days are free with full access to the whole app, whichever plan was chosen**. Cancelling within 14 days costs nothing. On day 15 the plan price is charged.
2. **No 30-day Solo overlap.** (The client's original message had 30 days together at the Solo price. That is dropped for now. The client should be told.) After the trial, a **Solo** subscriber with a connected co-parent gets a notice: "You invited a co-parent on the Solo plan, you are now a Solo user." The co-parent becomes **read-only**: can log in and see activity, nothing else, but can still **export their data and delete their account**. With **Family** nothing changes. The setting `solo_family_overlap_days` is therefore not needed.
3. **Entitlement belongs to the user:** a user has access if they pay, or if a co-parent on any shared child pays for Family. Example: A adds child 1 and invites B; C adds child 2 and invites B. If A pays Family, B has access; C is not covered by A; C has access only if C pays or B pays Family.
4. **Invites:** per child, by e-mail. Any parent with edit rights on the child can invite (the creator and an invited co-parent). A child has at most two parents. Circle caregivers do not count and do not pay.
5. **Where the purchase happens:** right after signup and e-mail verification, before Home ("Choose your plan, 14 days free"). Invited co-parents skip it and are covered by the inviter's plan; if not covered they are read-only. Remove `/abonnement` from `NIET_IN_DEZE_FASE` in `src/lib/fase.js` when building.
6. **Family plan without a co-parent:** allowed (the user's choice).
7. **Partner stops paying (Family):** the other parent is notified at cancellation and again **7 days** before the end, and can take over.
8. **Two payers (e.g. an invited parent also buys a plan):** both subscriptions stay, **no refund**, show a notice.
9. **Upgrade Solo to Family:** pay only the difference (Stripe proration, invoiced immediately).
10. **Prices are constant:** existing subscribers keep their price. Plan prices are still stored as settings, but changes only apply to new subscriptions.
11. **No extra platform fee.** Users see the actual plan price. Stripe/RevenueCat costs are paid by the owner. Show price and tax as separate lines in the checkout screen so VAT can be switched on later.
12. **Existing users:** none (still in development), so no migration or grandfathering.

---

## 3. Core concept: one entitlement per family

Everything hangs on a single question the backend can answer: *"what may this user do right now?"*

### 3.1 States

```
trialing ──► active ──► cancelled (paid period still running = full access)
   │            │             │
   │            └─ past_due   ▼
   ▼                      read_only (12 months) ──► deleted
 expired ───────────────────► read_only
```

A subscription has: `plan` (family/solo), `interval`, `status`, `trial_ends_at`, `current_period_end`, `cancel_at_period_end`, `read_only_until`, `payer_user_id`, `source` (stripe / revenuecat), external ids.

### 3.2 Who is "the family"?

Because there is no family table, define the **subscription group** as: *all parents linked to the same child(ren) through `child_parents`, plus their caregivers/circle.* Resolution rule for a user:

1. Collect subscriptions whose payer is the user, or a co-parent of the user (via any shared child).
2. Take the best one (Family > Solo; active > trialing > cancelled-in-period > read_only).
3. That is the user's effective entitlement.

Edge cases to settle (see §10): a parent with children from two different co-parents; a co-parent who pays Solo while the other also pays Solo.

### 3.3 Feature matrix

| Feature | Trial | Family | Solo | Cancelled (in period) | Read-only | Deleted |
|---|---|---|---|---|---|---|
| Agenda, costs, tasks, documents, personal log, tips | ✔ | ✔ | ✔ | ✔ | read + download | – |
| Co (AI) | ✔ (daily limit) | ✔ | ✔ | ✔ | off | – |
| Shared messages, agreements, proposals | ✔ | ✔ | ✘ (co-parent read-only) | ✔ | read only | – |
| Invite the other parent | ✔ | ✔ | ✔ always | ✔ | ✘ | – |
| Export / delete account | ✔ | ✔ | ✔ | ✔ | ✔ | – |

## 4. Data model (new migration)

- `subscription_plans` (settings): `id` (family_month, family_year, solo_month, solo_year), `price_cents`, `currency`, `trial_days`, `active`, `stripe_price_id`, `revenuecat_product_id`. **Prices live here**, editable from the admin panel, so they can change without a release.
- `app_settings` (or rows in the same table): `read_only_months` (12), `deletion_reminder_days` (30), `renewal_reminder_days`, `ai_daily_limit_co`.
- `subscriptions`: one row per paid relationship (fields in §3.1), `payer_user_id`, `plan_id`, timestamps.
- `subscription_events`: append-only log of every webhook and state change (idempotency key = provider event id). Source for admin revenue/renewal/cancellation numbers.
- `profiles` additions: `entitlement_cache` is *not* stored on the profile; computed (see §5) to avoid stale access.
- `account_lifecycle`: per family `read_only_started_at`, `deletion_due_at`, `deletion_reminder_sent_at`.
- RLS: users can read only their own subscription; nothing is writable from the client. The payer's identity is **not exposed to the other parent**, and the payer cannot read the other parent's activity (no query path exists).

## 5. Backend

### 5.1 Entitlement service (`_shared/entitlement.ts`)

`getEntitlement(userId)` returns `{ state, plan, canWrite, canUseAi, canUseShared, readOnlyUntil, banner }`. One function, used everywhere. Cached for seconds per request, never trusted from the client.

### 5.2 Enforcement

- A guard `requireWrite(userId, feature)` added to the **write** paths of every `manage-*` function (and to `ai-*` through `ai-openai.ts`). Reads stay open in read-only mode.
- Shared features (messages, agreements, proposals) call `requireFamily`, which also handles the Solo-with-partner 30-day window.
- Errors use a coded response (`SUBSCRIPTION_REQUIRED`, `READ_ONLY`, `FAMILY_PLAN_REQUIRED`) so the app can show the right screen.
- AI: swap the flat 300/day for the configurable Co limit; in read-only or no subscription AI returns `READ_ONLY`. Safety checks are untouched and run before the limit logic.

### 5.3 New edge functions

| Function | Purpose |
|---|---|
| `billing-checkout` | Creates a Stripe Checkout session (web) for a chosen plan; sets `payer_user_id`. |
| `billing-portal` | Stripe customer portal link ("Manage or cancel"). |
| `stripe-webhook` | Verifies signature, writes `subscription_events`, updates `subscriptions` (checkout completed, invoice paid/failed, subscription updated/deleted, trial ending). |
| `revenuecat-webhook` | Same for mobile (initial purchase, renewal, cancellation, expiration, billing issue). |
| `billing-status` | Returns the caller's entitlement + banner for the app. |
| `billing-takeover` | Lets the other parent take over a cancelled Family subscription (starts a new checkout in their name; old one stays until its end). |
| `account-lifecycle` (scheduled, daily) | Moves expired subscriptions to read-only, sends reminders, deletes data after the period. |

### 5.4 Scheduled jobs (daily, like `handover-reminders`)

1. Trial ending in 3 days → mail + in-app notice.
2. Yearly renewal in N days → reminder (required by the client; also good practice).
3. Payer cancelled a Family plan → notify the other parent immediately and again 7 days before the end; offer takeover.
4. Solo + co-parent connected when the trial ends → notice to the Solo parent and the co-parent turns read-only (see 2a).
5. Period over → `read_only`, set `deletion_due_at = +12 months`.
6. 30 days before `deletion_due_at` → reminder mail.
7. `deletion_due_at` reached and no new subscription → delete data (reuse the existing delete-account path, plus storage cleanup in `_shared/storage.ts`, with an audit entry).

## 6. Payments

- **Web: Stripe.** Products/prices created in Stripe, ids stored in `subscription_plans`. Trial via `trial_period_days`. Checkout + customer portal; webhook is the single source of truth, never the redirect.
- **Mobile: RevenueCat.** Needs the native wrapper (Capacitor or similar) with RevenueCat SDK; the app user id is our user id. Webhook updates the same `subscriptions` table. "Restore purchases" calls the SDK, then `billing-status`.
- **One subscription per family at a time:** if a parent buys on web while the partner already pays, show "your family is already covered" instead of a second charge. Cross-store duplicates are checked in `billing-checkout` and the webhooks.
- Apple/Google rules: in the iOS app, purchases must go through the store; web links to Stripe are limited. To confirm before building the mobile part (see §10).

### 6.1 How Stripe, RevenueCat and our project fit together

Two valid setups. **The choice must be made in Phase 0**, because it changes what we build.

| | **A. Stripe only on web, RevenueCat only on mobile** (as first proposed) | **B. RevenueCat as the hub (recommended)** |
|---|---|---|
| Web payments | Our own Stripe Checkout + `stripe-webhook` | Stripe account connected **into RevenueCat** (or RevenueCat Web Billing, which uses Stripe underneath) |
| Mobile payments | RevenueCat (App Store / Google Play) | RevenueCat (same project) |
| Webhooks we write | 2 (`stripe-webhook`, `revenuecat-webhook`) | **1** (`revenuecat-webhook`) |
| Where "who is subscribed" lives | We merge two sources ourselves | RevenueCat holds one *entitlement* per user across web + iOS + Android |
| Cross-store duplicate / restore | We build it | Mostly built in |

With B, the plan in §5.3 simplifies: `stripe-webhook` is dropped, `billing-checkout` only prepares the web purchase, and every state change arrives through one webhook. Everything else (entitlement service, lifecycle job, screens, admin) stays the same. The rest of this section describes B; for A, skip 6.1.2.

> Check current RevenueCat docs while doing this: dashboard names and option labels change. Search "RevenueCat Stripe" and "RevenueCat Capacitor" in docs.revenuecat.com.

#### 6.1.1 Stripe setup (web)

1. Create/verify the Stripe account (business details, bank account, Dutch VAT). Start in **test mode**.
2. Create two Products, **Family** and **Solo**, each with a monthly and a yearly recurring Price (EUR, 14.99 / 119.99 and 9.99 / 79.99). Add a 14-day trial (set on the price/checkout, not on the product name).
3. Turn on the Customer Portal (Settings, Billing, Customer portal): allow cancel and update payment method.
4. Enable Stripe Tax if prices should include VAT.
5. Note the **secret key** (only for server use, never in the app).

#### 6.1.2 Connect Stripe to RevenueCat

1. Create a RevenueCat account and a **Project** ("Ouderschap & Co").
2. In the project, **add the Stripe app** (Apps & providers, Stripe) and authorise your Stripe account when asked (test and live are separate; do test first).
3. Import/map the Stripe products: each Stripe Price becomes a RevenueCat **Product**.
4. Create an **Entitlement** called `family` and one called `solo`. Attach the family products to `family` and the solo products to `solo`. (Our backend also decides rights itself from §3, so these only describe what was bought.)
5. Create an **Offering** `default` with **Packages** (monthly/yearly per plan). The app reads prices and trial info from here.
6. **Link the purchase to our user:** every purchase must carry our user id as the RevenueCat *app user id*. For Stripe Checkout this is passed as metadata on the checkout/subscription (RevenueCat's Stripe guide names the exact key). Without it RevenueCat creates an anonymous user and the payment cannot be matched to a parent. Our `billing-checkout` function adds this metadata server-side so the browser can't choose another user's id.
7. In Stripe, add the webhook endpoint RevenueCat shows you (Stripe lets RevenueCat read subscription events); keep it enabled.

Alternative to 2 to 7: **RevenueCat Web Billing** (RevenueCat's own web checkout that uses Stripe as processor). Less to configure, and the web purchase uses the RevenueCat JS SDK instead of our Stripe Checkout. Trade-off: fees/branding of that product; confirm pricing in the RevenueCat dashboard before choosing.

#### 6.1.3 App Store and Google Play setup (mobile)

1. Apple Developer account (paid) and Google Play Console account (one-time fee).
2. Create the app in App Store Connect and Play Console with the same bundle id / package name used by the mobile build.
3. Create **subscription products** in both stores matching the four plans (family/solo x month/year), with the 14-day free trial as an introductory offer. Prices are set in the stores (store price tiers can't be edited from our admin panel; the admin "prices" setting then only affects Stripe/web and display text; note this in the admin UI).
4. Apple: create an **App-Specific Shared Secret** or **App Store Connect API key** for RevenueCat. Google: create a **service account** with Play Console access and upload its JSON key to RevenueCat.
5. In RevenueCat, add the **Apple** and **Google** apps, paste those credentials, and attach the store products to the same entitlements/offering as the Stripe ones.

#### 6.1.4 Connect RevenueCat to our project

**Backend (Supabase):**
1. Secrets (Supabase function secrets, never in the app): `REVENUECAT_WEBHOOK_AUTH` (a long random string), `REVENUECAT_API_KEY_SECRET` (server REST key, for looking up a user on demand), and, only for setup A, `STRIPE_SECRET_KEY` / `STRIPE_WEBHOOK_SECRET`.
2. Deploy `revenuecat-webhook`. In RevenueCat (Integrations, Webhooks) set the URL to `https://<project>.supabase.co/functions/v1/revenuecat-webhook` and the same string as the **Authorization header**. The function:
   - rejects requests with a wrong header,
   - stores each event in `subscription_events` using the event id as idempotency key,
   - maps event types to our states: `INITIAL_PURCHASE` (trial or active), `RENEWAL`, `CANCELLATION` (cancel at period end), `EXPIRATION` (read-only starts), `BILLING_ISSUE` (past due), `PRODUCT_CHANGE`, `UNCANCELLATION`,
   - updates `subscriptions` (plan from product id, `current_period_end`, `payer_user_id` = `app_user_id`),
   - never trusts the app for any of this.
3. Optionally re-fetch the subscriber from the RevenueCat REST API after each webhook (webhooks can arrive late or out of order), so we store the latest truth.

**App (React):**
- **Web:** if using Stripe via RevenueCat: `billing-checkout` creates the Stripe Checkout session (with the user id metadata) and returns the URL; after payment the user returns to the app and we poll `billing-status` until the webhook has landed. If using Web Billing: `@revenuecat/purchases-js`, configure with the **public** web API key and `appUserId = our user id`, then show the offering.
- **iOS / Android:** the app is currently a pure web app (no Capacitor/native shell in `package.json`). So a native wrapper is a **new piece of work**:
  1. Add Capacitor (`@capacitor/core`, `@capacitor/cli`, `@capacitor/ios`, `@capacitor/android`), build the Vite app into it.
  2. Add `@revenuecat/purchases-capacitor` and call `Purchases.configure({ apiKey: <platform public key>, appUserID: <our user id> })` after login, `Purchases.logOut()` on logout.
  3. Show the paywall from `Purchases.getOfferings()`; buy with `Purchases.purchasePackage()`.
  4. **Restore purchases** button calls `Purchases.restorePurchases()`, then `billing-status`.
  5. Manage/cancel opens the store's subscription page (RevenueCat provides the management URL).
  6. Two public SDK keys (iOS, Android; Web Billing has a third) go in env config. They are safe in the app; the secret key is not.
- The app never decides access from the SDK result alone. It asks `billing-status`, which reads our database, which the webhook keeps up to date.

#### 6.1.5 Test before going live

1. Sandbox first: Stripe test mode, Apple Sandbox tester, Google licence tester.
2. Buy, cancel, let it expire, restore on a second device: check each step arrives at `revenuecat-webhook` and that `billing-status` changes (RevenueCat dashboard shows the customer timeline and webhook delivery log).
3. Check the Family/Solo rule, the partner access, and the read-only switch using sandbox's accelerated renewal times.
4. Switch Stripe to live mode, add live keys, repeat one real small purchase (and refund it).

#### 6.1.6 Checklist of accounts and keys we need from the client

Stripe account (live), RevenueCat account, Apple Developer + App Store Connect access, Google Play Console access, bundle id/package name, company details for VAT, support email, privacy policy and terms URLs (required by the stores).

## 7. App (frontend)

- Replace `abonnement.js` mock with a store reading `billing-status`; keep the route `/abonnement`.
- Screens:
  1. **Choose a plan**: Family vs Solo, monthly/yearly toggle, prices from settings, "14 days free".
  2. **Subscription page**: plan, status, next renewal/end date, buttons: *Manage or cancel*, *Restore purchases*, *Delete account*.
  3. **Banners** (Home): trial days left, cancelled-with-end-date, "your partner stopped paying, take over", Solo parent with a co-parent after the trial ("your co-parent is now read-only"), read-only notice with end date and deletion reminder.
  4. **Closed state** (no subscription, after period): a calm screen with subscribe + export + delete. Read-only mode: all add/edit buttons hidden or disabled with one explanation, download/export stays.
  5. **Paywall hooks** for Solo hitting shared features: friendly, not blocking invitations.
- Route guard in `AppShell` using the entitlement; handle the coded errors globally so any screen degrades the same way (follows the UI consistency rules: pill buttons, one style from `ui-stijl.js`).
- Dutch + English strings in `locales`.
- Respect the existing API-load rules: fetch entitlement once at start and refresh through `lib/terugkeer.js`, no per-store focus refetch.

## 8. Admin panel

New **Subscriptions** page (and numbers on the dashboard):

- Table: user/family, plan, status (trial / active / cancelled / read-only), started, renewal/end date, source (Stripe / RevenueCat). Filters on status and plan.
- Monthly figures: new subscriptions, renewals, cancellations, revenue per month (from `subscription_events`), trial-to-paid conversion.
- **Pricing & limits** settings form: edit plan prices, trial days, AI limit (writes `subscription_plans` / `app_settings`; audit-logged). Changing a price only affects new subscriptions; Stripe prices must be created for new amounts.
- Privacy kept as now: no messages, documents, BSN or medical data. The admin sees billing facts only.
- New `admin-api` actions: `subscriptions.list`, `subscriptions.stats`, `settings.get/update`.

## 9. Phases

| Phase | Content | Result |
|---|---|---|
| 0 | Resolve open questions (§10), create Stripe/RevenueCat accounts | Decisions signed off |
| 1 | DB migration, settings, entitlement service, `billing-status`, enforcement guards (behind a feature flag, everyone treated as active) | Backend ready, nothing changes for users |
| 2 | Stripe checkout/portal/webhook, plan and subscription screens, trial | Web payments work end to end |
| 3 | Lifecycle job: cancelled, read-only, reminders, takeover, deletion | Full rules from the client |
| 4 | Solo vs Family gating (co-parent read-only after the trial); AI limit | Plan differences live |
| 5 | Admin overview and pricing settings | Client's reporting |
| 6 | RevenueCat + native wrapper, restore purchases | Mobile payments |
| 7 | Tests, staging run with Stripe test mode and time-shifted lifecycle, switch flag on | Release |

Deploy notes: the user deploys Supabase functions and runs migrations (per earlier decisions); each phase lists its SQL and functions in a `DEPLOY-*.md` like the earlier releases. Secrets needed: `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`, `REVENUECAT_WEBHOOK_AUTH`.

## 10. Questions and risks for the client

> Answered on 3 Dec 2026: see section 2a (items 1 to 8, 11 and 12 below are decided). Still open for the client: the dropped 30-day Solo overlap (tell the client), VAT and Stripe Tax later, Stripe Managed Payments (3.5%, currently off), store rules and legal wording (items 9 and 10).

1. **Existing users:** are current users grandfathered into a free trial of 14 days on release, or do they start read-only?
2. **Two co-parents, two payers:** if both pay (e.g. both Solo), who is entitled and is one refunded? Proposed: the best plan wins, no automatic refunds, show a notice.
3. **Parent with several co-parents** (children from different relationships): proposed rule is per child group; confirm.
4. **Family plan, partner never joined:** treated as Family with one parent. OK?
5. **Takeover timing:** DECIDED: notice at cancellation and at 7 days before the end.
6. **Deletion of a family:** when only one parent is in read-only/expired but the other still pays, nothing is deleted; confirm the data stays shared.
7. **Price changes:** existing subscribers keep their price until renewal (Stripe default) or move to the new one?
8. **VAT and invoices:** Stripe Tax and Dutch/EU VAT on consumer prices; prices shown including VAT?
9. **Store rules:** iOS in-app purchase requirements and the revenue share change the net price; Apple/Google review of the "closed app" state. Needs a check before the mobile phase.
10. **Legal:** retention/deletion wording in privacy policy and terms; legally relevant agreements deleted after 12 months read-only (the client accepted this, but it should be explicit in the reminders).
11. **Payer privacy:** the other parent should see "your family is covered" without the payer's name? Or with it? (Client says the payer cannot see the other, not the reverse.)

## 11. Testing

- Unit tests for the entitlement function over every state and plan combination (including the Solo 30-day window and takeover).
- Webhook tests with recorded Stripe/RevenueCat payloads, replayed twice to prove idempotency.
- Lifecycle job tested with a movable "today" so 12-month and reminder dates can be checked in minutes.
- Manual: every write endpoint returns `READ_ONLY` in read-only mode; reads and exports still work; AI is off; delete account works in every state.
- Security: client cannot set its own plan; webhook signature required; payer-visibility rule verified (no endpoint returns the partner's activity).

## 12. Effort estimate (rough)

Phases 1 to 5 (web only): about 3 to 4 weeks. Phase 6 (mobile/RevenueCat): 1 to 2 weeks plus store review time. Phase 7: 1 week. Largest risks: the family resolution rules (§3.2) and store policies (§10.9).
