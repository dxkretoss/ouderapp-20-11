// One central subscription gate for every parent-facing edge function (called from serveActions).
// Nothing is blocked while billing_settings.enforce is false. See docs/SUBSCRIPTION_PLAN.md section 2a.
//
//  free   : allowed without a plan (adding a child, profile, accepting an invitation).
//  shared : messages, agreements, proposals and settlements -> Family plan (or trial).
//  read   : viewing data -> open to everyone with an account (also without a plan or read-only), except when closed.
//  write  : everything else -> an active plan or trial.
//  ai     : Co and the AI helpers.
import { optionalUser } from "./session.ts";
import { requireAi, requireRead, requireShared, requireWrite } from "./entitlement.ts";

type Tier = "free" | "shared" | "read" | "write" | "ai";
interface Policy { all?: Tier; free?: string[]; shared?: string[]; read?: string[] }

const READ_RE = /^(list|get|get-url|overview|mine|view-as|inspect|evaluation-list|conversation|messages|unread)$/;

const POLICY: Record<string, Policy> = {
  // Without a plan only the child itself is free (add, edit, avatar, remove). Schedules, custody, private notes and
  // access requests need a plan.
  "manage-children": { free: ["list", "get", "create", "update", "set-avatar", "delete"], read: ["access", "get-private-note"] },
  "manage-profile": { all: "free" },
  "accept-invitation": { all: "free" },
  "manage-messages": { all: "shared" },
  "manage-agreements": { all: "shared" },
  "ai-assistant": { all: "ai" },
  "ai-coach": { all: "ai" },
  "ai-tools": { all: "ai" },
  "co-assistant": { all: "ai" },
  "send-invitation": {},
  "manage-caregivers": { free: ["role", "get-by-token", "accept", "get-for-user"] },
  "manage-agenda": { shared: ["respond-event-proposal", "withdraw-event-proposal", "propose-care", "respond-care", "withdraw-care", "remind-care", "respond-attendance", "start-urgent", "answer-urgent"] },
  "manage-vacations": { shared: ["propose", "amend", "set-split", "respond", "withdraw"] },
  "manage-expenses": { shared: ["respond-expense", "comment-expense", "create-budget", "respond-budget", "change-budget", "withdraw-budget", "remind-budget", "start-settlement", "share-payment-request", "indicate-payment", "confirm-receipt", "finish-settlement", "share-expense", "remind-expense", "save-agreement", "respond-agreement"] },
  "manage-tasks": { shared: ["request", "cancel-request", "respond-request"] },
  "manage-handover": { shared: ["share-log", "unshare-log"] },
  "manage-documents": {},
  "manage-moments": {},
  "manage-pickups": { shared: ["assign", "respond", "help-ask", "help-withdraw", "help-respond"] },
  "manage-still-needed": {},
  "manage-personal": {},
};

export function tierOf(name: string, action: string): Tier | null {
  const p = POLICY[name];
  if (!p) return null;
  if (p.all) return p.all === "shared" && READ_RE.test(action) ? "read" : p.all;
  if (p.free?.includes(action)) return "free";
  if (p.shared?.includes(action)) return "shared";
  return (p.read?.includes(action) || READ_RE.test(action)) ? "read" : "write";
}

export async function gate(name: string, action: string, req: Request): Promise<void> {
  const tier = tierOf(name, action);
  if (!tier || tier === "free") return;
  const user = await optionalUser(req); // no session: the handler answers 401 itself
  if (!user) return;
  // Viewing shared screens (empty without Family) is fine; only changes need the plan.
  if (tier === "ai") await requireAi(user.id);
  else if (tier === "shared" && READ_RE.test(action)) await requireRead(user.id);
  else if (tier === "shared") await requireShared(user.id);
  else if (tier === "read") await requireRead(user.id);
  else await requireWrite(user.id);
}
