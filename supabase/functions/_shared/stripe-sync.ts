// Copies a user's Stripe subscriptions into `subscriptions` (same shape the RevenueCat webhook writes).
// Used right after checkout and after every change made in the app (cancel, resume, change plan).
import { db } from "./db.ts";
import { check } from "./respond.ts";
import { recordTrial } from "./trial.ts";

export const STRIPE_VERSION = "2025-08-27.basil";
export const stripeAuth = (key: string) => ({ Authorization: `Bearer ${key}`, "Stripe-Version": STRIPE_VERSION });

type Row = Record<string, any>;
const sec = (n: unknown) => (typeof n === "number" && n > 0 ? new Date(n * 1000).toISOString() : null);

/** Copies the user's Stripe subscriptions into `subscriptions` (same shape the webhook writes). Best effort. */
export async function syncFromStripe(userId: string, force = false) {
  const key = Deno.env.get("STRIPE_SECRET_KEY");
  if (!key) return;
  const cust = check(await db().from("billing_customers").select("stripe_customer_id").eq("user_id", userId).maybeSingle(), "billing customer") as Row | null;
  if (!cust) return;
  const res = await fetch(`https://api.stripe.com/v1/subscriptions?customer=${encodeURIComponent(cust.stripe_customer_id)}&status=all&limit=10`, {
    headers: { Authorization: `Bearer ${key}`, "Stripe-Version": "2025-08-27.basil" },
  });
  const json = await res.json().catch(() => ({}));
  if (!res.ok || !Array.isArray(json?.data)) { console.error("[billing-status] stripe sync failed:", res.status, json?.error?.message); return; }
  for (const sub of json.data as Row[]) {
    const item = sub.items?.data?.[0] ?? {};
    const priceId = item.price?.id as string | undefined;
    const plan = priceId ? (check(await db().from("subscription_plans").select("*").eq("stripe_price_id", priceId).maybeSingle(), "plan by price") as Row | null) : null;
    if (!plan) { console.warn("[billing-status] unknown price", priceId, "- fill subscription_plans.stripe_price_id"); continue; }
    const periodEnd = sec(item.current_period_end ?? sub.current_period_end);
    const ended = sub.status === "canceled" || sub.status === "incomplete_expired";
    const patch: Row = {
      plan: plan.plan, interval: plan.interval, product_id: priceId, stripe_customer_id: cust.stripe_customer_id,
      status: sub.status === "trialing" ? "trialing" : sub.status === "active" ? "active" : ended ? "expired" : "past_due",
      trial_ends_at: sec(sub.trial_end), current_period_end: periodEnd,
      cancel_at_period_end: !!sub.cancel_at_period_end || (!!sub.cancel_at && !ended),
      ended_at: ended ? (sec(sub.ended_at) ?? new Date().toISOString()) : null,
      updated_at: new Date().toISOString(),
    };
    if (sub.trial_end || sub.status === "trialing") await recordTrial(userId);
    // Same row the webhook would have made (RevenueCat's id for Stripe is the subscription id), or one for this price.
    const rows = (check(await db().from("subscriptions").select("id, rc_transaction_id, product_id, last_event_ms").eq("payer_user_id", userId), "own subscriptions") ?? []) as Row[];
    const mine = rows.find((r) => r.rc_transaction_id === sub.id) ?? rows.find((r) => r.product_id === priceId && Number(r.last_event_ms) === 0);
    if (mine) {
      // A newer webhook event is authoritative; only fill what the webhook has not yet written.
      if (force || Number(mine.last_event_ms) === 0) check(await db().from("subscriptions").update(patch).eq("id", mine.id), "sync update");
    } else {
      check(await db().from("subscriptions").insert({ payer_user_id: userId, source: "stripe", rc_transaction_id: sub.id, last_event_ms: 0, ...patch }), "sync insert");
    }
  }
}

