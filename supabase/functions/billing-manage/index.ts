// billing-manage — everything about an existing subscription, inside the app (no Stripe-hosted portal). Session required.
//   details                       → { card, subscription } what is on file and the running subscription
//   cancel                        → ends at the end of the paid period (access stays until then)
//   resume                        → undo a cancellation
//   change-plan { plan_id }       → switch Family/Solo or month/year; upgrades charge only the difference (proration)
//   setup-intent                  → { client_secret, publishable_key } to save a new card in the app (Stripe Elements)
//   set-payment-method { setup_intent_id } → makes the saved card the default for the subscription
// Only the payer can manage. Every change is read back from Stripe into `subscriptions` right away.
import { db } from "../_shared/db.ts";
import { check, err, HttpError, ok, serveActions } from "../_shared/respond.ts";
import { requireUser } from "../_shared/session.ts";
import { STRIPE_VERSION, syncFromStripe } from "../_shared/stripe-sync.ts";

type Row = Record<string, any>;
const API = "https://api.stripe.com/v1";

function key(): string {
  const k = Deno.env.get("STRIPE_SECRET_KEY");
  if (!k) throw new HttpError(500, "NOT_CONFIGURED", "Payments are not configured (STRIPE_SECRET_KEY)");
  return k;
}
async function stripe(method: "GET" | "POST", path: string, form?: URLSearchParams): Promise<Row> {
  const res = await fetch(`${API}${path}`, {
    method,
    headers: { Authorization: `Bearer ${key()}`, "Stripe-Version": STRIPE_VERSION, ...(form ? { "Content-Type": "application/x-www-form-urlencoded" } : {}) },
    body: form,
  });
  const json = await res.json().catch(() => ({}));
  if (!res.ok) {
    console.error("[billing-manage] stripe", method, path, res.status, json?.error?.message ?? json);
    throw new HttpError(502, "SERVER", "The payment provider could not complete this");
  }
  return json;
}

async function customerOf(userId: string): Promise<string> {
  const row = check(await db().from("billing_customers").select("stripe_customer_id").eq("user_id", userId).maybeSingle(), "billing customer") as Row | null;
  if (!row) throw err.notFound("No subscription found");
  return row.stripe_customer_id;
}
/** The user's running Stripe subscriptions (trialing, active or past due), newest first. */
async function runningSubs(customer: string): Promise<Row[]> {
  const list = await stripe("GET", `/subscriptions?customer=${encodeURIComponent(customer)}&status=all&limit=10`);
  return ((list.data ?? []) as Row[]).filter((s) => ["trialing", "active", "past_due"].includes(s.status));
}
const cardOf = (pm: Row | null | undefined) => (pm?.card ? { brand: pm.card.brand, last4: pm.card.last4, exp_month: pm.card.exp_month, exp_year: pm.card.exp_year } : null);

async function details(req: Request) {
  const me = await requireUser(req);
  const customer = await customerOf(me.id);
  const c = await stripe("GET", `/customers/${encodeURIComponent(customer)}?expand[]=invoice_settings.default_payment_method`);
  let pm: Row | null = c.invoice_settings?.default_payment_method ?? null;
  if (!pm) {
    const list = await stripe("GET", `/subscriptions?customer=${encodeURIComponent(customer)}&status=all&limit=5&expand[]=data.default_payment_method`);
    pm = ((list.data ?? []) as Row[]).map((s) => s.default_payment_method).find((x) => x?.card) ?? null;
  }
  return ok({ card: cardOf(pm) });
}

async function setCancel(req: Request, cancel: boolean) {
  const me = await requireUser(req);
  const subs = await runningSubs(await customerOf(me.id));
  if (!subs.length) throw new HttpError(409, "VALIDATION", "There is no running subscription");
  for (const s of subs) {
    const form = new URLSearchParams();
    form.set("cancel_at_period_end", cancel ? "true" : "false");
    await stripe("POST", `/subscriptions/${s.id}`, form);
  }
  await syncFromStripe(me.id, true);
  return ok({});
}

async function changePlan(req: Request, body: Row) {
  const me = await requireUser(req);
  const plan = check(await db().from("subscription_plans").select("*").eq("id", String(body.plan_id ?? "")).eq("active", true).maybeSingle(), "load plan") as Row | null;
  if (!plan?.stripe_price_id) throw err.validation("Unknown or unavailable plan");
  const subs = await runningSubs(await customerOf(me.id));
  const sub = subs[0];
  if (!sub) throw new HttpError(409, "VALIDATION", "There is no running subscription");
  const item = sub.items?.data?.[0];
  if (!item) throw err.server();
  if (item.price?.id === plan.stripe_price_id) throw err.validation("This is already your plan");
  const current = check(await db().from("subscription_plans").select("price_cents, interval").eq("stripe_price_id", item.price?.id).maybeSingle(), "current plan") as Row | null;
  // Monthly-equivalent price decides up- or downgrade: upgrades are invoiced now (only the difference), downgrades become credit.
  const per = (p: Row | null) => (p ? (p.interval === "year" ? p.price_cents / 12 : p.price_cents) : 0);
  const upgrade = per(plan) > per(current);
  const form = new URLSearchParams();
  form.set("items[0][id]", item.id);
  form.set("items[0][price]", plan.stripe_price_id);
  form.set("proration_behavior", sub.status === "trialing" ? "none" : upgrade ? "always_invoice" : "create_prorations");
  form.set("cancel_at_period_end", "false");
  form.set("metadata[plan_id]", plan.id);
  await stripe("POST", `/subscriptions/${sub.id}`, form);
  await syncFromStripe(me.id, true);
  return ok({});
}

async function setupIntent(req: Request) {
  const me = await requireUser(req);
  const customer = await customerOf(me.id);
  const publishable = Deno.env.get("STRIPE_PUBLISHABLE_KEY");
  if (!publishable) throw new HttpError(500, "NOT_CONFIGURED", "Payments are not configured (STRIPE_PUBLISHABLE_KEY)");
  const form = new URLSearchParams();
  form.set("customer", customer);
  form.set("usage", "off_session");
  form.set("automatic_payment_methods[enabled]", "true");
  form.set("metadata[app_user_id]", me.id);
  const si = await stripe("POST", "/setup_intents", form);
  return ok({ client_secret: si.client_secret as string, publishable_key: publishable });
}

async function setPaymentMethod(req: Request, body: Row) {
  const me = await requireUser(req);
  const customer = await customerOf(me.id);
  const id = typeof body.setup_intent_id === "string" ? body.setup_intent_id : "";
  if (!/^seti_[A-Za-z0-9]+$/.test(id)) throw err.validation("setup_intent_id is invalid");
  const si = await stripe("GET", `/setup_intents/${id}`);
  // Only a finished setup that belongs to THIS user's customer can change the card.
  if (si.customer !== customer || si.status !== "succeeded" || typeof si.payment_method !== "string") throw err.forbidden("This card could not be confirmed");
  const form = new URLSearchParams();
  form.set("invoice_settings[default_payment_method]", si.payment_method);
  await stripe("POST", `/customers/${customer}`, form);
  for (const s of await runningSubs(customer)) {
    const f = new URLSearchParams();
    f.set("default_payment_method", si.payment_method);
    await stripe("POST", `/subscriptions/${s.id}`, f);
  }
  return ok({});
}

Deno.serve(serveActions("billing-manage", {
  details: (req) => details(req),
  cancel: (req) => setCancel(req, true),
  resume: (req) => setCancel(req, false),
  "change-plan": (req, body) => changePlan(req, body),
  "setup-intent": (req) => setupIntent(req),
  "set-payment-method": (req, body) => setPaymentMethod(req, body),
}));
