// billing-checkout — creates a Stripe Checkout session for a plan. Session required.
//   create { plan_id, redirect_origin? } → { client_secret, publishable_key }  (Embedded Checkout: the payment form opens inside the app)
// The user id travels as metadata `app_user_id` on the session AND on the subscription, which is how RevenueCat
// (Stripe Billing integration) links the purchase to our user. The trial is applied here (trial_period_days),
// only for users who never had a subscription before. Needs the secret STRIPE_SECRET_KEY.
import { db } from "../_shared/db.ts";
import { check, err, HttpError, ok, serveActions } from "../_shared/respond.ts";
import { requireUser } from "../_shared/session.ts";
import { billingSettings, evaluateSubscription } from "../_shared/entitlement.ts";
import { syncFromStripe } from "../_shared/stripe-sync.ts";
import { appOrigin } from "../_shared/origin.ts";
import { trialUsed } from "../_shared/trial.ts";

// Pinned so `ui_mode=embedded` keeps its meaning whatever the account default version is.
const stripeHeaders = (key: string) => ({ Authorization: `Bearer ${key}`, "Content-Type": "application/x-www-form-urlencoded", "Stripe-Version": "2025-08-27.basil" });

/** One Stripe customer per user (created on first checkout, reused for the portal and later purchases). */
async function ensureCustomer(key: string, me: { id: string; email: string; name: string }): Promise<string> {
  const existing = check(
    await db().from("billing_customers").select("stripe_customer_id").eq("user_id", me.id).maybeSingle(),
    "load billing customer",
  ) as { stripe_customer_id: string } | null;
  if (existing) return existing.stripe_customer_id;
  const form = new URLSearchParams();
  form.set("email", me.email);
  form.set("name", me.name || me.email);
  form.set("metadata[app_user_id]", me.id);
  const res = await fetch("https://api.stripe.com/v1/customers", { method: "POST", headers: stripeHeaders(key), body: form });
  const json = await res.json().catch(() => ({}));
  if (!res.ok || !json?.id) {
    console.error("[billing-checkout] stripe customer error:", res.status, json?.error?.message ?? json);
    throw new HttpError(502, "SERVER", "Could not start the checkout");
  }
  check(await db().from("billing_customers").upsert({ user_id: me.id, stripe_customer_id: json.id }, { onConflict: "user_id" }), "save billing customer");
  return json.id as string;
}

async function create(req: Request, body: Record<string, any>) {
  const me = await requireUser(req);
  const key = Deno.env.get("STRIPE_SECRET_KEY");
  if (!key) throw new HttpError(500, "NOT_CONFIGURED", "Payments are not configured (STRIPE_SECRET_KEY)");
  const planId = typeof body.plan_id === "string" ? body.plan_id : "";
  const plan = check(
    await db().from("subscription_plans").select("*").eq("id", planId).eq("active", true).maybeSingle(),
    "load plan",
  ) as Record<string, any> | null;
  if (!plan || !plan.stripe_price_id) throw err.validation("Unknown or unavailable plan");

  // One own subscription at a time: change plans inside the app instead. Refresh from Stripe first, and judge by the real
  // dates (a cancelled plan whose paid period is over no longer counts), not by a stored status that may be out of date.
  try { await syncFromStripe(me.id, true); } catch (e) { console.error("[billing-checkout] sync failed:", e); }
  const settings = await billingSettings();
  const own = (check(
    await db().from("subscriptions").select("*").eq("payer_user_id", me.id),
    "load own subscriptions",
  ) ?? []) as Record<string, any>[];
  const months = Number(settings.read_only_months) || 12;
  const running = own.some((s) => ["trialing", "active", "cancelled_in_period"].includes(evaluateSubscription(s, Date.now(), months).state));
  if (running) throw new HttpError(409, "ALREADY_SUBSCRIBED", "You already have a subscription");

  // One free trial per person: not for an e-mail that used it before (also after deleting the account).
  const trialDays = (await trialUsed(me.id, me.email)) ? 0 : Math.max(0, Number(settings.trial_days) || 0);
  const origin = appOrigin(body.redirect_origin);

  const form = new URLSearchParams();
  form.set("mode", "subscription");
  form.set("line_items[0][price]", plan.stripe_price_id);
  form.set("line_items[0][quantity]", "1");
  form.set("client_reference_id", me.id);
  form.set("customer", await ensureCustomer(key, me));
  form.set("metadata[app_user_id]", me.id);
  form.set("subscription_data[metadata][app_user_id]", me.id);
  form.set("subscription_data[metadata][plan_id]", plan.id);
  if (trialDays > 0) form.set("subscription_data[trial_period_days]", String(trialDays));
  form.set("payment_method_collection", "always");
  // Embedded: the form is shown inside the app. Cards finish without leaving; methods that redirect (e.g. Satispay)
  // come back to return_url.
  form.set("ui_mode", "embedded");
  form.set("redirect_on_completion", "if_required");
  form.set("return_url", `${origin}/abonnement?checkout=success`);

  const res = await fetch("https://api.stripe.com/v1/checkout/sessions", {
    method: "POST",
    headers: stripeHeaders(key),
    body: form,
  });
  const json = await res.json().catch(() => ({}));
  if (!res.ok || !json?.client_secret) {
    console.error("[billing-checkout] stripe error:", res.status, json?.error?.message ?? json);
    throw new HttpError(502, "SERVER", "Could not start the checkout");
  }
  const publishable = Deno.env.get("STRIPE_PUBLISHABLE_KEY");
  if (!publishable) throw new HttpError(500, "NOT_CONFIGURED", "Payments are not configured (STRIPE_PUBLISHABLE_KEY)");
  return ok({ client_secret: json.client_secret as string, publishable_key: publishable, trial_days: trialDays });
}

Deno.serve(serveActions("billing-checkout", { create: (req, body) => create(req, body) }, "create"));
