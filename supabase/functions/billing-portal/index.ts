// billing-portal — Stripe customer portal ("Manage or cancel", plan switch with proration). Session required.
//   create { redirect_origin? } → { url }
// Only the PAYER has a portal; the covered parent never sees or controls the payment.
import { db } from "../_shared/db.ts";
import { check, err, HttpError, ok, serveActions } from "../_shared/respond.ts";
import { requireUser } from "../_shared/session.ts";
import { appOrigin } from "../_shared/origin.ts";

async function create(req: Request, body: Record<string, any>) {
  const me = await requireUser(req);
  const key = Deno.env.get("STRIPE_SECRET_KEY");
  if (!key) throw new HttpError(500, "NOT_CONFIGURED", "Payments are not configured (STRIPE_SECRET_KEY)");
  const row = check(
    await db().from("billing_customers").select("stripe_customer_id").eq("user_id", me.id).maybeSingle(),
    "load customer",
  ) as { stripe_customer_id: string } | null;
  const customer = row?.stripe_customer_id;
  if (!customer) throw err.notFound("No subscription to manage");

  const form = new URLSearchParams();
  form.set("customer", customer);
  form.set("return_url", `${appOrigin(body.redirect_origin)}/abonnement`);
  const res = await fetch("https://api.stripe.com/v1/billing_portal/sessions", {
    method: "POST",
    headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/x-www-form-urlencoded" },
    body: form,
  });
  const json = await res.json().catch(() => ({}));
  if (!res.ok || !json?.url) {
    console.error("[billing-portal] stripe error:", res.status, json?.error?.message ?? json);
    throw new HttpError(502, "SERVER", "Could not open the subscription portal");
  }
  return ok({ url: json.url as string });
}

Deno.serve(serveActions("billing-portal", { create: (req, body) => create(req, body) }, "create"));
