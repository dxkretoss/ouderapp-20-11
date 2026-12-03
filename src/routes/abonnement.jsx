import { createFileRoute, Link, useNavigate } from "@tanstack/react-router";
import { Suspense, lazy, useEffect, useState } from "react";
import { useTranslation } from "react-i18next";
import { z } from "zod";
import { ArrowLeft, BadgeCheck, CalendarX, Check, Lock, Sparkles } from "lucide-react";
import i18n, { taalLocale } from "@/i18n";
import { AppShell, BackButton } from "@/components/AppShell";
import { useAuth } from "@/lib/auth-store";
import { euro } from "@/lib/abonnement";
import { foutTekst } from "@/lib/api";
import { beperkt, laadBilling, moetKiezen, slaOver, startCheckout, useBilling } from "@/lib/billing-store";
import { KAART, KNOP, KNOP_2 } from "@/lib/ui-stijl";
import { AbonnementBeheer } from "@/components/AbonnementBeheer";
const BetaalFormulier = lazy(() => import("@/components/BetaalFormulier"));
export const Route = createFileRoute("/abonnement")({
    validateSearch: z.object({ checkout: z.enum(["success", "cancel"]).optional() }),
    head: () => ({
        meta: [
            { title: i18n.t("routes.abonnement.meta.titel") },
            { name: "description", content: i18n.t("routes.abonnement.meta.beschrijving") },
        ],
    }),
    component: AbonnementPagina,
});
const datum = (s) => (s ? new Date(s).toLocaleDateString(taalLocale(), { day: "numeric", month: "long", year: "numeric" }) : "");
/** Na Stripe: de betaling komt via de webhook binnen; peil tot de server het abonnement kent (max ±45 s). */
function useNaBetalen(actief, gebruikerId) {
    const [klaar, setKlaar] = useState(false);
    const b = useBilling();
    const bekend = b.toegang && b.toegang.state !== "none" && b.toegang.state !== "closed";
    useEffect(() => {
        if (!actief || !gebruikerId || bekend)
            return;
        let poging = 0;
        laadBilling(gebruikerId, { sync: true });
        const t = window.setInterval(() => {
            poging++;
            laadBilling(gebruikerId, { sync: true });
            if (poging >= 18) {
                window.clearInterval(t);
                setKlaar(true);
            }
        }, 2500);
        return () => window.clearInterval(t);
    }, [actief, gebruikerId, bekend]);
    return { wacht: actief && !bekend && !klaar, mislukt: actief && !bekend && klaar };
}
function AbonnementPagina() {
    const { t } = useTranslation();
    const { checkout } = Route.useSearch();
    const auth = useAuth();
    const b = useBilling();
    const toegang = b.toegang;
    const { wacht, mislukt } = useNaBetalen(checkout === "success", auth.gebruiker?.id);
    const kies = moetKiezen(b, auth.gebruiker?.id);
    const overslaanKan = (b.toegang?.state ?? "none") === "none" && !!b.toegang?.enforced;
    const state = toegang?.state ?? "none";
    const gebruikerId = auth.gebruiker?.id;
    const slot = beperkt(b, gebruikerId);
    const heeftAbonnement = ["trialing", "active", "cancelled_in_period"].includes(state);
    // Beheren/opzeggen kan alleen wie betaalt; de gedekte ouder kan niets blokkeren en ziet niet wie betaalt.
    const magOvernemen = toegang?.banner?.kind === "partner_cancelled";
    return (<AppShell>
      <div className="flex items-center gap-3">
        {kies ? null : <BackButton terug="/instellingen"/>}
        <h1 className="lora min-w-0 flex-1 text-[32px] leading-tight">{t("routes.abonnement.titel")}</h1>
      </div>

      {checkout === "cancel" ? <p role="status" className="mt-3 rounded-[18px] bg-white/70 px-4 py-3 text-sm">{t("routes.abonnement.billing.geannuleerd")}</p> : null}

      {wacht ? (<div className={`${KAART} mt-6 flex flex-col items-center px-6 py-10 text-center`} role="status" aria-live="polite">
          <span aria-hidden="true" className="size-14 animate-spin rounded-full border-[5px] border-brand/15 border-t-brand"/>
          <p className="mt-5 text-lg font-black">{t("routes.abonnement.billing.bevestigen.titel")}</p>
          <p className="mt-1 max-w-[28ch] text-sm leading-snug text-ink-soft">{t("routes.abonnement.billing.bevestigen.tekst")}</p>
          <p className="mt-4 text-xs font-bold text-ink-soft">{t("routes.abonnement.billing.bevestigen.nietSluiten")}</p>
        </div>) : mislukt ? (<p role="alert" className="mt-4 rounded-[18px] bg-white/70 px-4 py-3 text-sm">{t("routes.abonnement.billing.bevestigen.mislukt")}</p>) : !toegang && b.laden ? (<p className="mt-4 text-sm text-ink-soft">{t("routes.abonnement.billing.laden")}</p>) : heeftAbonnement ? (<Status toegang={toegang} magOvernemen={magOvernemen} plannen={b.plannen} proefDagen={b.proefDagen}/>) : (<>
          {slot ? <p className="mt-4 rounded-[18px] bg-[#E9EFE3] px-4 py-3 text-[14.5px] leading-snug text-[#2F4A3A]">{t("routes.abonnement.billing.nodigTekst")}</p> : null}
          <Melding state={state} toegang={toegang}/>
          <Kies plannen={b.plannen} proefDagen={b.proefDagen} metProef={state === "none" && b.proefMag} gebruikerId={gebruikerId} kanOverslaan={overslaanKan && !slot}/>
        </>)}

      <div className="mt-8 flex flex-wrap justify-center gap-x-5 gap-y-2 text-xs font-extrabold text-ink-soft">
        <Link to="/exporteren">{t("routes.abonnement.billing.exporteren")}</Link>
        <Link to="/juridisch">{t("routes.abonnement.billing.voorwaarden")}</Link>
      </div>
    </AppShell>);
}
/** Uitleg bij alleen lezen of gesloten; niets als er nog niets gekozen is. */
function Melding({ state, toegang }) {
    const { t } = useTranslation();
    if (state === "read_only") {
        return <p className="mt-4 rounded-[18px] bg-[#E9EFE3] px-4 py-3 text-[14.5px] leading-snug text-[#2F4A3A]">{toegang?.readOnlyReason === "solo_coparent" ? t("routes.abonnement.billing.readOnlySolo") : t("routes.abonnement.billing.readOnlyEnded", { datum: datum(toegang?.readOnlyUntil) })}</p>;
    }
    if (state === "closed")
        return <p className="mt-4 rounded-[18px] bg-[#E9EFE3] px-4 py-3 text-[14.5px] leading-snug text-[#2F4A3A]">{t("routes.abonnement.billing.gesloten")}</p>;
    return null;
}
/** Plan en periode kiezen, daarna naar de betaalpagina. De server bepaalt prijs, proef en gebruikers-id. */
function Kies({ plannen, proefDagen, metProef, gebruikerId, kanOverslaan = false }) {
    const { t } = useTranslation();
    const navigeer = useNavigate();
    const [periode, setPeriode] = useState("year");
    const [plan, setPlan] = useState("family");
    const [bezig, setBezig] = useState(false);
    const [fout, setFout] = useState(null);
    const [betaling, setBetaling] = useState(null);
    const rij = (p, i) => plannen.find((x) => x.plan === p && x.interval === i);
    const gekozen = rij(plan, periode);
    const betaal = async () => {
        if (!gekozen || bezig)
            return;
        setBezig(true);
        setFout(null);
        try {
            setBetaling(await startCheckout(gekozen.id));
            setBezig(false);
        }
        catch (e) {
            setFout(e?.code === "ALREADY_SUBSCRIBED" ? foutTekst("VALIDATION") : t("routes.abonnement.billing.fout"));
            setBezig(false);
        }
    };
    if (!plannen.length)
        return null;
    // Betalen gebeurt in de app: het Stripe-formulier vervangt de planlijst; terug brengt de keuze weer terug.
    if (betaling) {
        return (<div className="mt-4">
        <button type="button" onClick={() => setBetaling(null)} className="mb-3 inline-flex min-h-11 items-center gap-1.5 text-sm font-extrabold text-ink-soft"><ArrowLeft aria-hidden="true" className="size-4"/>{t("routes.abonnement.billing.terugNaarPlannen")}</button>
        <Suspense fallback={<p className="text-sm text-ink-soft" role="status">{t("routes.abonnement.billing.bezig")}</p>}>
          <BetaalFormulier clientSecret={betaling.clientSecret} publishableKey={betaling.publishableKey} onKlaar={() => navigeer({ to: "/abonnement", search: { checkout: "success" } })}/>
        </Suspense>
      </div>);
    }
    const procent = (p) => {
        const m = rij(p, "month"), j = rij(p, "year");
        return m && j ? Math.round((1 - j.price_cents / (m.price_cents * 12)) * 100) : 0;
    };
    const Vink = () => <span aria-hidden="true" className="mt-0.5 grid size-[18px] shrink-0 place-items-center rounded-full bg-brand/15 text-brand"><Check className="size-3" strokeWidth={3}/></span>;
    return (<>
      {metProef ? <span className="mt-5 inline-flex rounded-full bg-brand/10 px-3 py-1 text-xs font-black text-brand">{t("routes.abonnement.billing.proefBadge", { dagen: proefDagen })}</span> : null}
      <p className="lora mt-2 text-[28px] leading-tight text-[#2F4A3A]">{t("routes.abonnement.billing.titelKies")}</p>
      <p className="mt-1.5 text-[15px] leading-snug text-ink-soft">{metProef ? t("routes.abonnement.billing.introKies", { dagen: proefDagen }) : t("routes.abonnement.billing.introTerug")}</p>

      <div className="mt-5 grid grid-cols-2 gap-1 rounded-full bg-white/70 p-1 shadow-[inset_0_0_0_1px_rgba(255,255,255,.9)]" role="radiogroup" aria-label={t("routes.abonnement.billing.titelKies")}>
        {["month", "year"].map((i) => (<button key={i} role="radio" aria-checked={periode === i} onClick={() => setPeriode(i)} className={`flex min-h-11 items-center justify-center gap-2 rounded-full text-sm font-extrabold transition ${periode === i ? "bg-brand text-primary-foreground shadow-sm" : "text-ink"}`}>
            {t(`routes.abonnement.billing.interval.${i}`)}
            {i === "year" && procent(plan) > 0 ? <span className={`rounded-full px-2 py-0.5 text-[11px] font-black ${periode === i ? "bg-white/25" : "bg-brand/10 text-brand"}`}>-{procent(plan)}%</span> : null}
          </button>))}
      </div>

      <div className="mt-4 space-y-3" role="radiogroup">
        {["family", "solo"].map((p) => {
            const r = rij(p, periode);
            if (!r)
                return null;
            const aan = plan === p;
            const lijst = t(`routes.abonnement.billing.features.${p}`, { returnObjects: true });
            const jaar = r.interval === "year";
            return (<button key={p} role="radio" aria-checked={aan} onClick={() => setPlan(p)} className={`relative block w-full rounded-[24px] p-5 text-left transition ${aan ? "bg-white shadow-[0_10px_30px_-12px_rgba(47,74,58,.45)] ring-2 ring-brand" : "bg-white/55 ring-1 ring-white/90"}`}>
              {p === "family" && jaar ? <span className="absolute -top-2.5 right-5 rounded-full bg-brand px-3 py-1 text-[11px] font-black text-primary-foreground shadow-sm">{t("routes.abonnement.billing.voordeligst")}</span> : null}
              <span className="flex items-start gap-3">
                <span className={`mt-1 grid size-5 shrink-0 place-items-center rounded-full border-2 transition ${aan ? "border-brand" : "border-[#A9A097]"}`}>{aan ? <span className="size-2.5 rounded-full bg-brand"/> : null}</span>
                <span className="min-w-0 flex-1">
                  <span className="block text-[17px] font-black">{t(`routes.abonnement.billing.plan.${p}.naam`)}</span>
                  <span className="mt-0.5 flex items-baseline gap-1.5">
                    <span className="text-[28px] font-black leading-none tracking-tight">{euro(jaar ? Math.round(r.price_cents / 12) : r.price_cents)}</span>
                    <span className="text-sm font-bold text-ink-soft">{t("routes.abonnement.billing.perMaand")}</span>
                  </span>
                  {jaar ? <span className="mt-1 block text-xs text-ink-soft">{euro(r.price_cents)} / {t("routes.abonnement.billing.periode.year")}</span> : null}
                </span>
              </span>
              <ul className="mt-4 space-y-2 border-t border-black/5 pt-4">
                {(Array.isArray(lijst) ? lijst : []).map((f) => <li key={f} className="flex items-start gap-2.5 text-[14px] leading-snug"><Vink/>{f}</li>)}
              </ul>
            </button>);
        })}
      </div>

      <button onClick={betaal} disabled={!gekozen || bezig} className={`${KNOP} mt-6 h-[56px] w-full text-base font-black shadow-[0_10px_24px_-10px_rgba(47,74,58,.6)]`}>
        {bezig ? t("routes.abonnement.billing.bezig") : metProef ? t("routes.abonnement.billing.start", { dagen: proefDagen }) : t("routes.abonnement.billing.doorgaan")}
      </button>
      {gekozen ? <p className="mt-3 text-center text-xs leading-snug text-ink-soft">{t("routes.abonnement.billing.daarna", { prijs: euro(gekozen.price_cents), periode: t(`routes.abonnement.billing.periode.${gekozen.interval}`) })} {t("routes.abonnement.billing.belasting")}</p> : null}
      <p className="mt-1.5 flex items-center justify-center gap-1.5 text-center text-xs font-bold text-ink-soft">
        <Lock aria-hidden="true" className="size-3.5"/>
        {t("routes.abonnement.billing.veilig")}
      </p>
      {kanOverslaan ? (<div className="mt-5 text-center">
          <button type="button" onClick={() => { slaOver(gebruikerId); navigeer({ to: "/" }); }} className="min-h-11 px-4 text-sm font-extrabold text-ink-soft underline underline-offset-4">{t("routes.abonnement.billing.overslaan")}</button>
          <p className="mx-auto mt-1 max-w-[30ch] text-xs leading-snug text-ink-soft">{t("routes.abonnement.billing.overslaanUitleg")}</p>
        </div>) : null}
      {fout ? <p role="alert" className="mt-3 rounded-[16px] bg-white/70 px-3.5 py-2.5 text-center text-sm">{fout}</p> : null}
    </>);
}
/** Lopend abonnement (proef, actief, opgezegd): wat je hebt en wat je kunt doen. */
function Status({ toegang, magOvernemen, plannen, proefDagen }) {
    const { t } = useTranslation();
    const [bezig, setBezig] = useState(false);
    const [fout, setFout] = useState(null);
    const [nemOver, setNemOver] = useState(false);
    const regel = toegang.state === "trialing" ? t("routes.abonnement.billing.trialTot", { datum: datum(toegang.trialEndsAt) })
        : toegang.state === "cancelled_in_period" ? t("routes.abonnement.billing.eindigt", { datum: datum(toegang.periodEnd) })
            : toegang.periodEnd ? t("routes.abonnement.billing.verlengt", { datum: datum(toegang.periodEnd) }) : "";
    const rij = plannen.find((x) => x.plan === toegang.plan && x.interval === toegang.interval);
    const totaal = Math.max(1, proefDagen || 14);
    const dagenOver = toegang.trialEndsAt ? Math.max(0, Math.ceil((new Date(toegang.trialEndsAt).getTime() - Date.now()) / 86400000)) : null;
    const voortgang = dagenOver === null ? 0 : Math.min(100, Math.max(4, ((totaal - dagenOver) / totaal) * 100));
    return (<>
      <section className="relative mt-5 overflow-hidden rounded-[28px] bg-gradient-to-br from-[#3F5C4A] to-[#587A63] p-5 text-primary-foreground shadow-[0_18px_36px_-20px_rgba(47,74,58,.8)]">
        <span aria-hidden="true" className="pointer-events-none absolute -right-8 -top-10 size-36 rounded-full bg-white/10"/>
        <span aria-hidden="true" className="pointer-events-none absolute -bottom-12 right-10 size-28 rounded-full bg-white/[.07]"/>
        <div className="relative flex items-start justify-between gap-3">
          <div>
            <p className="text-[13px] font-bold opacity-80">{t("routes.abonnement.billing.jouwPlan")}</p>
            <p className="mt-0.5 text-[28px] font-black leading-tight">{toegang.plan ? t(`routes.abonnement.billing.plan.${toegang.plan}.naam`) : ""}</p>
            {rij ? <p className="mt-0.5 text-sm font-semibold opacity-90">{euro(rij.price_cents)} / {t(`routes.abonnement.billing.periode.${rij.interval}`)}</p> : null}
          </div>
          <span className="inline-flex items-center gap-1.5 rounded-full bg-white/20 px-3 py-1 text-xs font-black">
            {toegang.state === "trialing" ? <Sparkles aria-hidden="true" className="size-3.5"/> : toegang.state === "cancelled_in_period" ? <CalendarX aria-hidden="true" className="size-3.5"/> : <BadgeCheck aria-hidden="true" className="size-3.5"/>}
            {t(`routes.abonnement.billing.status.${toegang.state}`)}
          </span>
        </div>
        {toegang.state === "trialing" && dagenOver !== null ? (<div className="relative mt-5">
            <div className="flex items-baseline justify-between text-[13px] font-bold"><span>{t("routes.abonnement.billing.proefDagenOver", { count: dagenOver })}</span><span className="opacity-80">{datum(toegang.trialEndsAt)}</span></div>
            <div className="mt-2 h-2 overflow-hidden rounded-full bg-white/20" role="progressbar" aria-valuemin={0} aria-valuemax={totaal} aria-valuenow={totaal - dagenOver}><div className="h-full rounded-full bg-white" style={{ width: `${voortgang}%` }}/></div>
          </div>) : null}
        {regel ? <p className="relative mt-4 text-[13.5px] leading-snug opacity-90">{regel}</p> : null}
        {!toegang.isPayer ? <p className="relative mt-3 rounded-2xl bg-white/15 px-3 py-2 text-[13px] leading-snug">{t("routes.abonnement.billing.gedekt")}</p> : null}
      </section>

      {toegang.isPayer ? <AbonnementBeheer toegang={toegang} plannen={plannen}/> : null}
      {toegang.isPayer && toegang.plan === "solo" && toegang.state !== "trialing" ? (<div className="mt-4 rounded-[20px] bg-white/70 p-4">
          <p className="text-sm leading-snug">{t("routes.abonnement.billing.gezinNodig")}</p>
          <p className="mt-2 text-xs text-ink-soft">{t("routes.abonnement.billing.beheer.upgradeHint")}</p>
          <p className="mt-2 text-center text-xs text-ink-soft">{t("routes.abonnement.billing.upgradeUitleg")}</p>
        </div>) : null}
      {magOvernemen ? (<div className="mt-4">
          <p className="font-black">{t("routes.abonnement.billing.overnemen.titel")}</p>
          <p className="mt-1 text-sm leading-snug text-ink-soft">{t("routes.abonnement.billing.overnemen.tekst", { datum: datum(toegang.periodEnd) })}</p>
          {nemOver ? <Kies plannen={plannen} proefDagen={proefDagen} metProef={false}/> : <button onClick={() => setNemOver(true)} className={`${KNOP_2} mt-3 w-full`}>{t("routes.abonnement.billing.overnemen.titel")}</button>}
        </div>) : null}
      {fout ? <p role="alert" className="mt-3 rounded-[16px] bg-white/70 px-3.5 py-2.5 text-center text-sm">{fout}</p> : null}
    </>);
}
