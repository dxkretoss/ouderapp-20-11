// Entitlement: "what may this user do right now?" One place, used by billing-status and the write guards.
// Final rules: docs/SUBSCRIPTION_PLAN.md section 2a.
//
//  - Access belongs to the USER: they pay, or a co-parent on any shared child pays for Family.
//  - First 14 days (trial): full access for everyone covered, whichever plan was bought.
//  - After the trial a SOLO plan covers only the payer. A connected co-parent becomes read-only.
//  - Cancelled: access stays until the end of the paid period, then 12 months read-only, then closed.
//  - Reading/exporting/deleting the own account is always allowed once the user has data (never blocked here).
//  - `billing_settings.enforce = false` (default) keeps everyone at full access, so nothing changes until switched on.
import { db } from "./db.ts";
import { check, HttpError } from "./respond.ts";
import { childIdsFor, coParentIdsFor } from "./access.ts";

export type SubState = "trialing" | "active" | "cancelled_in_period" | "read_only" | "closed" | "none";

export interface Banner {
  kind:
    | "trial"                // trial running: days left
    | "cancel_scheduled"     // the payer cancelled: access ends on `endsAt`
    | "partner_cancelled"    // the family plan that covers you was cancelled: take over before `endsAt`
    | "solo_coparent"        // you are read-only because the payer has a Solo plan
    | "read_only"            // paid period over: read-only until `endsAt`, then data is deleted
    | "deletion_soon"        // within the deletion reminder window
    | "payment_issue";       // last payment failed
  endsAt: string | null;
  daysLeft: number | null;
}

export interface Entitlement {
  enforced: boolean;                 // false = rollout mode, everything open
  state: SubState;
  plan: "family" | "solo" | null;
  interval: "month" | "year" | null;
  isPayer: boolean;
  canRead: boolean;
  canWrite: boolean;
  canUseAi: boolean;
  canUseShared: boolean;             // messages, agreements, proposals
  canInvite: boolean;
  canExport: true;
  canDelete: true;
  readOnlyReason: "ended" | "solo_coparent" | null;
  trialEndsAt: string | null;
  periodEnd: string | null;
  readOnlyUntil: string | null;
  cancelAtPeriodEnd: boolean;
  banner: Banner | null;
}

// A missing plan is an expected business answer, not a failure: HTTP 200 with { success: false, code }.
// The app reads the code (api.js), and the browser's network tab shows no red errors.
export const BILLING_STATUS = 200;

type Row = Record<string, any>;
const DAY = 86_400_000;

export async function billingSettings(): Promise<Record<string, any>> {
  const rows = (check(await db().from("billing_settings").select("key, value"), "billing settings") ?? []) as Row[];
  const out: Record<string, any> = { trial_days: 14, read_only_months: 12, takeover_notice_days: 7, deletion_reminder_days: 30, enforce: false };
  for (const r of rows) out[r.key] = r.value;
  return out;
}

/** The user plus every parent who shares a child with them (creator or linked). */
export async function parentGroup(userId: string): Promise<string[]> {
  const [created, linked] = await Promise.all([
    db().from("children").select("id").eq("created_by", userId),
    db().from("child_parents").select("child_id").eq("parent_id", userId),
  ]);
  const childIds = [...new Set([
    ...((check(created, "group: created") ?? []) as Row[]).map((r) => r.id as string),
    ...((check(linked, "group: linked") ?? []) as Row[]).map((r) => r.child_id as string),
  ])];
  const ids = new Set<string>([userId]);
  if (!childIds.length) return [...ids];
  const [others, creators] = await Promise.all([
    db().from("child_parents").select("parent_id").in("child_id", childIds),
    db().from("children").select("created_by").in("id", childIds),
  ]);
  for (const r of (check(others, "group: parents") ?? []) as Row[]) ids.add(r.parent_id);
  for (const r of (check(creators, "group: creators") ?? []) as Row[]) if (r.created_by) ids.add(r.created_by);
  return [...ids];
}

interface Eval {
  state: SubState;
  plan: "family" | "solo";
  interval: "month" | "year";
  payer: string;
  trialEndsAt: string | null;
  periodEnd: string | null;
  readOnlyUntil: string | null;
  cancelAtPeriodEnd: boolean;
  pastDue: boolean;
}

/** State of one subscription row at `now`. */
function evaluate(s: Row, now: number, readOnlyMonths: number): Eval {
  const periodEndMs = s.current_period_end ? new Date(s.current_period_end).getTime() : null;
  const trialEndMs = s.trial_ends_at ? new Date(s.trial_ends_at).getTime() : null;
  const base = {
    plan: s.plan as "family" | "solo",
    interval: s.interval as "month" | "year",
    payer: s.payer_user_id as string,
    trialEndsAt: s.trial_ends_at ?? null,
    periodEnd: s.current_period_end ?? null,
    cancelAtPeriodEnd: !!s.cancel_at_period_end,
    pastDue: s.status === "past_due",
  };
  let endedAt: number | null = s.ended_at ? new Date(s.ended_at).getTime() : null;
  // A cancelled subscription whose paid period is over counts as ended even if EXPIRATION has not arrived yet.
  if (endedAt === null && s.cancel_at_period_end && periodEndMs !== null && periodEndMs <= now) endedAt = periodEndMs;
  if (s.status === "expired" && endedAt === null) endedAt = periodEndMs ?? new Date(s.updated_at).getTime();

  if (endedAt !== null && endedAt <= now) {
    const until = new Date(endedAt);
    until.setUTCMonth(until.getUTCMonth() + readOnlyMonths);
    return { ...base, state: until.getTime() > now ? "read_only" : "closed", readOnlyUntil: until.toISOString() };
  }
  if (s.status === "trialing" && trialEndMs !== null && trialEndMs > now) {
    return { ...base, state: "trialing", readOnlyUntil: null };
  }
  if (base.cancelAtPeriodEnd) return { ...base, state: "cancelled_in_period", readOnlyUntil: null };
  return { ...base, state: "active", readOnlyUntil: null };
}

/** For the admin panel: the state of one subscription row. */
export const evaluateSubscription = evaluate;

const FULL: SubState[] = ["trialing", "active", "cancelled_in_period"];
const RANK: Record<SubState, number> = { trialing: 4, active: 5, cancelled_in_period: 3, read_only: 2, closed: 1, none: 0 };

function daysUntil(iso: string | null, now: number): number | null {
  return iso ? Math.max(0, Math.ceil((new Date(iso).getTime() - now) / DAY)) : null;
}

export async function getEntitlement(userId: string, nowMs = Date.now()): Promise<Entitlement> {
  const settings = await billingSettings();
  const enforced = settings.enforce === true;
  const group = await parentGroup(userId);
  const subs = (check(
    await db().from("subscriptions").select("*").in("payer_user_id", group),
    "load subscriptions",
  ) ?? []) as Row[];
  const evals = subs.map((s) => evaluate(s, nowMs, Number(settings.read_only_months) || 12));

  // Which subscriptions cover this user?
  //  - their own (any plan);
  //  - a co-parent's, when it is Family, or while that co-parent's trial is still running (full access for everyone).
  const covering = evals.filter((e) => e.payer === userId || e.plan === "family" || e.state === "trialing");
  const best = [...covering].sort((a, b) => RANK[b.state] - RANK[a.state])[0];

  // Solo payer's co-parent: no covering plan, but a co-parent's Solo plan is running after its trial.
  const soloAfterTrial = evals.find((e) => e.plan === "solo" && e.payer !== userId && (e.state === "active" || e.state === "cancelled_in_period"));

  let state: SubState = "none";
  let ev: Eval | null = best ?? null;
  let readOnlyReason: Entitlement["readOnlyReason"] = null;
  if (best) state = best.state;
  if ((!best || !FULL.includes(best.state)) && soloAfterTrial) {
    state = "read_only";
    readOnlyReason = "solo_coparent";
    ev = soloAfterTrial;
  } else if (state === "read_only") {
    readOnlyReason = "ended";
  }

  const isPayer = !!ev && ev.payer === userId;
  const full = FULL.includes(state);
  const plan = ev?.plan ?? null;
  // Solo after the trial has no shared features (no one to share with: the co-parent is read-only).
  const shared = full && (plan === "family" || state === "trialing");
  // Without a plan the app can still be opened and explored (nothing to see yet); only changes are blocked.
  const canRead = state !== "closed";

  const banner = buildBanner({ state, ev, isPayer, readOnlyReason, now: nowMs, settings });

  return {
    enforced,
    state,
    plan,
    interval: ev?.interval ?? null,
    isPayer,
    canRead,
    canWrite: full,
    canUseAi: full,
    canUseShared: shared,
    canInvite: full,
    canExport: true,
    canDelete: true,
    readOnlyReason,
    trialEndsAt: ev?.trialEndsAt ?? null,
    periodEnd: ev?.periodEnd ?? null,
    readOnlyUntil: state === "read_only" && readOnlyReason === "ended" ? ev?.readOnlyUntil ?? null : null,
    cancelAtPeriodEnd: ev?.cancelAtPeriodEnd ?? false,
    banner,
  };
}

function buildBanner(a: {
  state: SubState; ev: Eval | null; isPayer: boolean; readOnlyReason: Entitlement["readOnlyReason"]; now: number; settings: Record<string, any>;
}): Banner | null {
  const { state, ev, isPayer, now, settings } = a;
  if (!ev) return null;
  if (ev.pastDue && isPayer) return { kind: "payment_issue", endsAt: null, daysLeft: null };
  if (state === "trialing") return { kind: "trial", endsAt: ev.trialEndsAt, daysLeft: daysUntil(ev.trialEndsAt, now) };
  if (state === "cancelled_in_period") {
    const days = daysUntil(ev.periodEnd, now);
    if (isPayer) return { kind: "cancel_scheduled", endsAt: ev.periodEnd, daysLeft: days };
    // Notice for the covered parent: right away, with the countdown getting more prominent in the last days.
    return { kind: "partner_cancelled", endsAt: ev.periodEnd, daysLeft: days };
  }
  if (state === "read_only" && a.readOnlyReason === "solo_coparent") return { kind: "solo_coparent", endsAt: null, daysLeft: null };
  if (state === "read_only") {
    const days = daysUntil(ev.readOnlyUntil, now);
    const remind = Number(settings.deletion_reminder_days) || 30;
    return { kind: days !== null && days <= remind ? "deletion_soon" : "read_only", endsAt: ev.readOnlyUntil, daysLeft: days };
  }
  return null;
}

// ---- Guards for the edge functions ---------------------------------------------------------------------------------
// Called centrally from serveActions (see gate.ts). Nothing is blocked while billing_settings.enforce is false.

/** Circle members (caregivers) never pay: no own children, no co-parent, at least one circle record. */
export async function isCaregiverOnly(userId: string): Promise<boolean> {
  const [kids, co] = await Promise.all([childIdsFor(userId), coParentIdsFor(userId)]);
  if (kids.length || co.length) return false;
  const rows = (check(
    await db().from("family_caregivers").select("id").eq("connected_user_id", userId).in("status", ["active", "revoked"]).limit(1),
    "caregiver check",
  ) ?? []) as Row[];
  return rows.length > 0;
}

const deny = (e: Entitlement) =>
  new HttpError(BILLING_STATUS, e.state === "read_only" ? "READ_ONLY" : "SUBSCRIPTION_REQUIRED",
    e.state === "read_only" ? "Your account is read-only" : "A subscription is required");

/** Runs `rule` only when billing is enforced and the user is not a circle member. */
async function guard(userId: string, rule: (e: Entitlement) => void): Promise<Entitlement> {
  const e = await getEntitlement(userId);
  if (!e.enforced) return e;
  if (await isCaregiverOnly(userId)) return e;
  rule(e);
  return e;
}

/** Viewing data. Stays open in read-only mode. */
export const requireRead = (userId: string) => guard(userId, (e) => { if (!e.canRead) throw deny(e); });

/** Any change to data. */
export const requireWrite = (userId: string) => guard(userId, (e) => { if (!e.canWrite) throw deny(e); });

/** Messages, agreements and proposals: Family plan (or the free trial). */
export const requireShared = (userId: string) => guard(userId, (e) => {
  if (e.canUseShared) return;
  if (e.canWrite) throw new HttpError(BILLING_STATUS, "FAMILY_PLAN_REQUIRED", "This needs the Family plan");
  throw deny(e);
});

/** Co / AI helpers. */
export const requireAi = (userId: string) => guard(userId, (e) => { if (!e.canUseAi) throw deny(e); });
