import { Suspense, lazy, useEffect, useState } from "react";
import { useTranslation } from "react-i18next";
import { ArrowLeftRight, ChevronRight, CreditCard, RotateCcw, XCircle } from "lucide-react";
import { taalLocale } from "@/i18n";
import { euro } from "@/lib/abonnement";
import { foutTekst } from "@/lib/api";
import { beheerDetails, hervat, kaartSetup, wijzigPlan, zegOp } from "@/lib/billing-store";
import { BadgeCheck } from "lucide-react";
import { KNOP, KNOP_2 } from "@/lib/ui-stijl";

const KaartWijzigen = lazy(() => import("@/components/KaartWijzigen"));
const datum = (s) => (s ? new Date(s).toLocaleDateString(taalLocale(), { day: "numeric", month: "long", year: "numeric" }) : "");
const KAART = "rounded-[22px] border border-white/85 bg-white/70 p-4";

/** Abonnement beheren zonder de app te verlaten: plan wijzigen, kaart, opzeggen en hervatten. Alleen voor wie betaalt. */
export function AbonnementBeheer({ toegang, plannen }) {
    const { t } = useTranslation();
    const [kaart, setKaart] = useState(undefined); // undefined = laden, null = geen kaart
    const [stap, setStap] = useState(null); // "plan" | "kaart" | "opzeggen"
    const [setup, setSetup] = useState(null);
    const [bezig, setBezig] = useState(false);
    const [fout, setFout] = useState(null);
    const [melding, setMelding] = useState(null);
    const laadKaart = () => beheerDetails().then((r) => setKaart(r.card ?? null)).catch(() => setKaart(null));
    useEffect(() => { laadKaart(); }, []);
    const uit = toegang.cancelAtPeriodEnd || toegang.state === "cancelled_in_period";
    const einde = datum(toegang.periodEnd);
    const doe = async (f, klaarTekst) => {
        setBezig(true);
        setFout(null);
        try {
            await f();
            setStap(null);
            setMelding(klaarTekst);
        }
        catch (e) {
            setFout(e?.code === "VALIDATION" ? foutTekst("VALIDATION") : t("routes.abonnement.billing.fout"));
        }
        setBezig(false);
    };
    const naarKaart = async () => {
        setBezig(true);
        setFout(null);
        try {
            setSetup(await kaartSetup());
            setStap("kaart");
        }
        catch {
            setFout(t("routes.abonnement.billing.fout"));
        }
        setBezig(false);
    };
    const andere = plannen.filter((p) => !(p.plan === toegang.plan && p.interval === (toegang.interval ?? p.interval)));
    const kaartTekst = kaart === undefined ? "…" : kaart ? `${kaart.brand.toUpperCase()} •••• ${kaart.last4} · ${String(kaart.exp_month).padStart(2, "0")}/${String(kaart.exp_year).slice(-2)}` : t("routes.abonnement.billing.beheer.geenKaart");
    const Rij = ({ icoon: Ic, titel, tekst, open, onClick, bezigRij }) => (<button type="button" onClick={onClick} disabled={bezigRij} aria-expanded={open} className="flex w-full items-center gap-3 px-4 py-3.5 text-left disabled:opacity-60">
        <span aria-hidden="true" className="grid size-10 shrink-0 place-items-center rounded-full bg-brand/10 text-brand"><Ic className="size-5"/></span>
        <span className="min-w-0 flex-1"><span className="block text-[15px] font-black">{titel}</span><span className="block truncate text-[13px] text-ink-soft">{tekst}</span></span>
        <ChevronRight aria-hidden="true" className={`size-5 shrink-0 text-ink-soft transition-transform ${open ? "rotate-90" : ""}`}/>
      </button>);
    return (<div className="mt-4 space-y-4">
      {melding ? <p role="status" className="flex items-center gap-2 rounded-[18px] bg-[#E9EFE3] px-4 py-3 text-sm font-semibold text-[#2F4A3A]"><BadgeCheck aria-hidden="true" className="size-4 shrink-0"/>{melding}</p> : null}

      <div className="divide-y divide-black/5 overflow-hidden rounded-[24px] border border-white/90 bg-white/75 shadow-[0_10px_28px_-20px_rgba(47,74,58,.5)]">
        <div>
          <Rij icoon={CreditCard} titel={t("routes.abonnement.billing.beheer.betaalmethode")} tekst={kaartTekst} open={stap === "kaart"} bezigRij={bezig} onClick={() => (stap === "kaart" ? setStap(null) : naarKaart())}/>
          {stap === "kaart" && setup ? (<div className="px-4 pb-4"><Suspense fallback={<p className="text-sm text-ink-soft">{t("routes.abonnement.billing.bezig")}</p>}>
              <KaartWijzigen clientSecret={setup.client_secret} publishableKey={setup.publishable_key} onAnnuleer={() => setStap(null)}
                onKlaar={() => { setStap(null); setMelding(t("routes.abonnement.billing.beheer.kaartGewijzigd")); laadKaart(); }}/>
            </Suspense></div>) : null}
        </div>

        {!uit ? (<div>
            <Rij icoon={ArrowLeftRight} titel={t("routes.abonnement.billing.beheer.planWijzigen")} tekst={t("routes.abonnement.billing.beheer.planKort")} open={stap === "plan"} onClick={() => setStap(stap === "plan" ? null : "plan")}/>
            {stap === "plan" ? (<div className="space-y-2 px-4 pb-4">
                <p className="text-xs leading-snug text-ink-soft">{t("routes.abonnement.billing.beheer.verschil")}</p>
                {andere.map((p) => (<button key={p.id} type="button" disabled={bezig} onClick={() => doe(() => wijzigPlan(p.id), t("routes.abonnement.billing.beheer.planGewijzigd"))}
                    className="flex min-h-12 w-full items-center justify-between gap-3 rounded-2xl border border-border bg-card px-4 text-left text-sm font-semibold disabled:opacity-50">
                    <span>{t(`routes.abonnement.billing.plan.${p.plan}.naam`)} · {t(`routes.abonnement.billing.interval.${p.interval}`)}</span>
                    <span className="text-ink-soft">{euro(p.price_cents)}</span></button>))}
              </div>) : null}
          </div>) : null}

        {uit ? (<div className="space-y-3 px-4 py-4">
            <p className="text-sm leading-snug">{t("routes.abonnement.billing.beheer.loopt", { datum: einde })}</p>
            <button type="button" disabled={bezig} onClick={() => doe(hervat, t("routes.abonnement.billing.beheer.hervat"))} className={`${KNOP} w-full`}><RotateCcw aria-hidden="true" className="size-4"/>{t("routes.abonnement.billing.beheer.hervatten")}</button>
          </div>) : null}
      </div>

      {!uit ? (stap === "opzeggen" ? (<div className="space-y-3 rounded-[24px] border border-[#E3C9A8] bg-[#FBF3E6] p-4">
          <p className="text-[15px] font-black text-[#6B4A1E]">{t("routes.abonnement.billing.beheer.zekerTitel")}</p>
          <p className="text-sm leading-snug text-[#6B4A1E]/90">{t("routes.abonnement.billing.beheer.zekerTekst", { datum: einde })}</p>
          <div className="flex gap-2">
            <button type="button" onClick={() => setStap(null)} className={`${KNOP_2} flex-1`}>{t("routes.abonnement.billing.beheer.behouden")}</button>
            <button type="button" disabled={bezig} onClick={() => doe(zegOp, t("routes.abonnement.billing.beheer.opgezegd", { datum: einde }))} className="inline-flex min-h-12 flex-1 items-center justify-center rounded-full bg-[#B4513A] px-5 text-[15px] font-semibold text-white disabled:opacity-45">{bezig ? t("routes.abonnement.billing.bezig") : t("routes.abonnement.billing.beheer.opzeggenBevestig")}</button>
          </div>
        </div>) : (<button type="button" onClick={() => setStap("opzeggen")} className="mx-auto flex min-h-11 items-center justify-center gap-2 px-4 text-sm font-bold text-[#B4513A]"><XCircle aria-hidden="true" className="size-4"/>{t("routes.abonnement.billing.beheer.opzeggen")}</button>)) : null}
      {fout ? <p role="alert" className="rounded-[16px] bg-white/70 px-3.5 py-2.5 text-center text-sm">{fout}</p> : null}
    </div>);
}
