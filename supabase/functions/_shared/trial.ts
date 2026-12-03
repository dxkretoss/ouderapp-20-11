// One free trial per person. The key is a hash of the normalised e-mail, stored in trial_claims and kept after the
// account is deleted. Normalised: lowercase, no "+tag", Gmail without dots (googlemail.com = gmail.com).
import { db } from "./db.ts";
import { check } from "./respond.ts";
import { sha256Hex } from "./util.ts";

export async function emailKey(email: string): Promise<string> {
  const [l0 = "", d0 = ""] = email.trim().toLowerCase().split("@");
  const dom = d0 === "googlemail.com" ? "gmail.com" : d0;
  let local = l0.split("+")[0];
  if (dom === "gmail.com") local = local.replace(/\./g, "");
  return await sha256Hex(`${local}@${dom}`);
}

/** True when this person (by e-mail) already used the free trial, or this account already had a subscription. */
export async function trialUsed(userId: string, email: string): Promise<boolean> {
  const [claim, own, flag] = await Promise.all([
    db().from("trial_claims").select("email_hash").eq("email_hash", await emailKey(email)).maybeSingle(),
    db().from("subscriptions").select("id").eq("payer_user_id", userId).limit(1),
    db().from("profiles").select("trial_used").eq("id", userId).maybeSingle(),
  ]);
  return !!check(claim, "trial claim") || (check(flag, "trial flag") as { trial_used?: boolean } | null)?.trial_used === true || ((check(own, "own subscriptions") ?? []) as unknown[]).length > 0;
}

/** Remember that this person's trial has started (call when a subscription is seen in its trial). */
export async function recordTrial(userId: string): Promise<void> {
  const p = check(await db().from("profiles").select("email").eq("id", userId).maybeSingle(), "profile email") as { email: string } | null;
  if (!p?.email) return;
  check(await db().from("profiles").update({ trial_used: true }).eq("id", userId), "flag trial used");
  check(
    await db().from("trial_claims").upsert({ email_hash: await emailKey(p.email), user_id: userId }, { onConflict: "email_hash", ignoreDuplicates: true }),
    "record trial",
  );
}
