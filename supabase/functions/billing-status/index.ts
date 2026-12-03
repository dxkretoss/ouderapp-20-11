// billing-status — what the app needs to show plans, banners and the closed / read-only states. Session required.
//   status { sync? } → { entitlement, plans[], trial_days }   (the entitlement is computed here, never trusted from the browser)
//   With sync:true the user's Stripe subscriptions are read straight from Stripe first (used right after checkout, so the
//   app does not depend on the RevenueCat webhook for the first confirmation; the webhook keeps it up to date later).
import { db } from "../_shared/db.ts";
import { check, ok, serveActions } from "../_shared/respond.ts";
import { requireUser } from "../_shared/session.ts";
import { billingSettings, getEntitlement } from "../_shared/entitlement.ts";
import { syncFromStripe } from "../_shared/stripe-sync.ts";
import { trialUsed } from "../_shared/trial.ts";

async function status(req: Request, body: Record<string, any>) {
  const me = await requireUser(req);
  if (body.sync === true) {
    try { await syncFromStripe(me.id); } catch (e) { console.error("[billing-status] sync error:", e); }
  }
  const [entitlement, settings, plans] = await Promise.all([
    getEntitlement(me.id),
    billingSettings(),
    db().from("subscription_plans").select("id, plan, interval, price_cents, currency, active, sort_order").eq("active", true).order("sort_order"),
  ]);
  return ok({
    entitlement,
    plans: check(plans, "load plans") ?? [],
    trial_days: Number(settings.trial_days) || 14,
    trial_eligible: !(await trialUsed(me.id, me.email)),
  });
}

Deno.serve(serveActions("billing-status", { status: (req, body) => status(req, body) }, "status"));
