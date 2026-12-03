// revenuecat-webhook — RevenueCat calls this for every subscription event (Stripe now, App Store / Google Play later).
// NOT called by the app. Protected by the header `Authorization` which must equal the secret REVENUECAT_WEBHOOK_AUTH
// (set the same value in RevenueCat > Integrations > Webhooks > Authorization header).
//
// Idempotent: every event id is stored once (subscription_events.event_id is unique). Events older than the last
// applied one for a subscription are logged but not applied (webhooks can arrive out of order).
// The purchase belongs to the user in `app_user_id` (set as metadata in billing-checkout). Anonymous ids are logged only.
//
// Event field names follow RevenueCat's webhook format; verify them against the first sandbox events.
import { db } from "../_shared/db.ts";
import { check } from "../_shared/respond.ts";
import { corsHeaders } from "../_shared/cors.ts";
import { isUuid, safeEqual } from "../_shared/util.ts";
import { recordTrial } from "../_shared/trial.ts";

type Row = Record<string, any>;
const json = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });
const iso = (ms: unknown) => (typeof ms === "number" && Number.isFinite(ms) ? new Date(ms).toISOString() : null);

/** price/product id -> plan row (RevenueCat reports the Stripe price id as product_id). */
async function planFor(productId: string | null): Promise<Row | null> {
  if (!productId) return null;
  const hit = check(await db().from("subscription_plans").select("*").eq("stripe_price_id", productId).maybeSingle(), "plan by price") as Row | null;
  return hit;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json(405, { success: false });

  const secret = Deno.env.get("REVENUECAT_WEBHOOK_AUTH");
  const given = req.headers.get("authorization") ?? "";
  if (!secret || !safeEqual(given, secret)) return json(401, { success: false, code: "UNAUTHORIZED" });

  let ev: Row;
  try {
    const body = await req.json();
    ev = (body?.event ?? {}) as Row;
  } catch {
    return json(400, { success: false, code: "VALIDATION" });
  }
  const eventId = typeof ev.id === "string" ? ev.id : "";
  const type = typeof ev.type === "string" ? ev.type : "";
  if (!eventId || !type) return json(400, { success: false, code: "VALIDATION" });

  let logged = false;
  /** An event we could not apply must not stay in the log, or RevenueCat's retry would be treated as a duplicate. */
  const forget = async () => { if (logged) await db().from("subscription_events").delete().eq("event_id", eventId); };
  try {
    const userId = isUuid(ev.app_user_id) ? ev.app_user_id : null;
    const profile = userId
      ? (check(await db().from("profiles").select("id").eq("id", userId).maybeSingle(), "profile") as Row | null)
      : null;
    // PRODUCT_CHANGE reports the old product in product_id and the new one in new_product_id.
    const productId = type === "PRODUCT_CHANGE" && typeof ev.new_product_id === "string" ? ev.new_product_id : (typeof ev.product_id === "string" ? ev.product_id : null);
    const plan = await planFor(productId);

    // 1. Log first. A duplicate event id means we already handled it.
    const { error: logErr } = await db().from("subscription_events").insert({
      event_id: eventId,
      source: String(ev.store ?? "revenuecat").toLowerCase(),
      event_type: type,
      user_id: profile?.id ?? null,
      plan: plan?.plan ?? null,
      amount_cents: typeof ev.price === "number" ? Math.round(ev.price * 100) : null,
      currency: typeof ev.currency === "string" ? ev.currency.toLowerCase() : null,
      payload: ev,
    });
    if (logErr) {
      if ((logErr as Row).code === "23505") return json(200, { success: true, duplicate: true });
      console.error("[revenuecat-webhook] log failed:", logErr);
      return json(500, { success: false, code: "SERVER" });
    }
    logged = true;

    if (type === "TEST" || !profile) {
      if (!profile && type !== "TEST") console.warn("[revenuecat-webhook] no matching user for", type, String(ev.app_user_id).slice(0, 12));
      return json(200, { success: true, applied: false });
    }

    const eventMs = typeof ev.event_timestamp_ms === "number" ? ev.event_timestamp_ms : Date.now();
    const txId = String(ev.original_transaction_id ?? ev.transaction_id ?? ev.product_id ?? "");
    let existing = check(
      await db().from("subscriptions").select("*").eq("payer_user_id", profile.id).eq("rc_transaction_id", txId).maybeSingle(),
      "load subscription",
    ) as Row | null;
    // The app may already have copied this subscription straight from Stripe (billing-status sync): adopt that row.
    if (!existing && productId) {
      existing = check(
        await db().from("subscriptions").select("*").eq("payer_user_id", profile.id).eq("product_id", productId).eq("last_event_ms", 0).maybeSingle(),
        "load synced subscription",
      ) as Row | null;
      if (existing) check(await db().from("subscriptions").update({ rc_transaction_id: txId }).eq("id", existing.id), "adopt synced subscription");
    }
    if (existing && Number(existing.last_event_ms) > eventMs) return json(200, { success: true, applied: false, stale: true });

    const patch: Row = { updated_at: new Date().toISOString(), last_event_ms: eventMs };
    const periodEnd = iso(ev.expiration_at_ms);
    const isTrial = ev.period_type === "TRIAL";
    if (isTrial) await recordTrial(profile.id);

    switch (type) {
      case "INITIAL_PURCHASE":
      case "RENEWAL":
      case "UNCANCELLATION":
      case "PRODUCT_CHANGE":
      case "NON_RENEWING_PURCHASE":
        patch.status = isTrial ? "trialing" : "active";
        patch.cancel_at_period_end = false;
        patch.ended_at = null;
        patch.current_period_end = periodEnd;
        if (isTrial) patch.trial_ends_at = periodEnd;
        break;
      case "CANCELLATION":
        patch.cancel_at_period_end = true;     // keeps access until the paid period ends
        if (periodEnd) patch.current_period_end = periodEnd;
        break;
      case "BILLING_ISSUE":
        patch.status = "past_due";
        break;
      case "EXPIRATION":
        patch.status = "expired";
        patch.ended_at = periodEnd ?? new Date(eventMs).toISOString();
        break;
      default:
        return json(200, { success: true, applied: false, ignored: type });
    }

    if (existing) {
      check(await db().from("subscriptions").update(patch).eq("id", existing.id), "update subscription");
    } else {
      if (!plan) {
        console.warn("[revenuecat-webhook] unknown product", productId, "- check subscription_plans.stripe_price_id");
        await forget();
        return json(500, { success: false, code: "UNKNOWN_PRODUCT" }); // RevenueCat retries; fix the price id and it applies
      }
      check(
        await db().from("subscriptions").insert({
          payer_user_id: profile.id,
          plan: plan.plan,
          interval: plan.interval,
          status: "active",
          source: String(ev.store ?? "stripe").toLowerCase(),
          product_id: productId,
          rc_transaction_id: txId,
          ...patch,
        }),
        "create subscription",
      );
    }
    if (existing && plan && type === "PRODUCT_CHANGE") {
      check(await db().from("subscriptions").update({ plan: plan.plan, interval: plan.interval, product_id: productId }).eq("id", existing.id), "plan change");
    }
    return json(200, { success: true, applied: true });
  } catch (e) {
    console.error("[revenuecat-webhook] failed:", e);
    await forget().catch(() => {});
    return json(500, { success: false, code: "SERVER" }); // RevenueCat retries on 5xx
  }
});
