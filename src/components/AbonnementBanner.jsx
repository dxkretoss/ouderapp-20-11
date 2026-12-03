import { Link } from "@tanstack/react-router";
import { ChevronRight, Clock, Lock, TriangleAlert } from "lucide-react";
import { useTranslation } from "react-i18next";
import { taalLocale } from "@/i18n";
import { useBilling } from "@/lib/billing-store";
/** Eén rustige regel bovenaan Home over het abonnement (proefperiode, opgezegd, alleen lezen). Niets bij geen melding. */
export function AbonnementBanner() {
    const { t } = useTranslation();
    const { toegang, proefDagen } = useBilling();
    const geenPlan = !!toegang?.enforced && toegang.state === "none";
    const b = geenPlan ? { kind: "geen_plan", endsAt: null, daysLeft: null } : toegang?.banner;
    if (!b)
        return null;
    const datum = b.endsAt ? new Date(b.endsAt).toLocaleDateString(taalLocale(), { day: "numeric", month: "long", year: "numeric" }) : "";
    const tekst = b.kind === "trial" ? t("routes.abonnement.billing.banner.trial", { count: b.daysLeft ?? 0 }) : t(`routes.abonnement.billing.banner.${b.kind}`, { datum });
    const let_op = ["partner_cancelled", "deletion_soon", "payment_issue", "solo_coparent", "geen_plan"].includes(b.kind);
    const ICONEN = { klok: Clock, slot: Lock, let_op: TriangleAlert };
    const Icoon = ({ naam }) => {
        const Ic = ICONEN[naam];
        return (<span aria-hidden="true" className="grid size-10 shrink-0 place-items-center rounded-full bg-brand text-primary-foreground"><Ic className="size-5" strokeWidth={2}/></span>);
    };
    // Geen plan: uitgebreide kaart met één duidelijke knop.
    if (geenPlan) {
        return (<div role="status" className="relative z-20 mb-4 overflow-hidden rounded-[24px] border border-[#B9CBB3] bg-gradient-to-br from-[#EEF3E8] to-[#DCE6D2] p-4 text-[#2F4A3A] shadow-[0_10px_28px_-18px_rgba(47,74,58,.55)]">
        <div className="flex items-start gap-3">
          <Icoon naam="slot"/>
          <div className="min-w-0 flex-1">
            <p className="text-[15.5px] font-black leading-tight">{t("routes.abonnement.billing.banner.geen_plan_titel")}</p>
            <p className="mt-1 text-[13.5px] font-medium leading-snug text-[#3F5747]">{tekst}</p>
          </div>
        </div>
        <Link to="/abonnement" className="mt-3 inline-flex min-h-11 w-full items-center justify-center rounded-full bg-brand px-5 text-[14.5px] font-black text-primary-foreground shadow-sm">{t("routes.abonnement.billing.banner.kies")}</Link>
      </div>);
    }
    // Proefperiode: titel met dagen, voortgangsbalk en een kleine knop.
    const proef = b.kind === "trial";
    const totaal = Math.max(1, proefDagen || 14);
    const voortgang = proef ? Math.min(100, Math.max(4, ((totaal - (b.daysLeft ?? 0)) / totaal) * 100)) : 0;
    return (<Link to="/abonnement" role="status" className={`relative z-20 mb-4 flex items-center gap-3 rounded-[22px] border px-4 py-3.5 shadow-[0_8px_22px_-16px_rgba(47,74,58,.5)] ${let_op ? "border-[#E3C9A8] bg-[#FBF3E6] text-[#6B4A1E]" : "border-white bg-white text-ink"}`}>
      <Icoon naam={proef ? "klok" : "let_op"}/>
      <div className="min-w-0 flex-1">
        <p className="text-[14.5px] font-black leading-tight">{tekst}</p>
        {proef ? (<div className="mt-2 h-1.5 overflow-hidden rounded-full bg-brand/15" role="progressbar" aria-valuemin={0} aria-valuemax={totaal} aria-valuenow={totaal - (b.daysLeft ?? 0)}>
            <div className="h-full rounded-full bg-brand" style={{ width: `${voortgang}%` }}/>
          </div>) : null}
      </div>
      <ChevronRight aria-hidden="true" className="size-5 shrink-0 text-brand"/>
      <span className="sr-only">{t("routes.abonnement.billing.banner.bekijk")}</span>
    </Link>);
}
