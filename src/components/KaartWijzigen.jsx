import { useMemo, useState } from "react";
import { Elements, PaymentElement, useElements, useStripe } from "@stripe/react-stripe-js";
import { loadStripe } from "@stripe/stripe-js";
import { useTranslation } from "react-i18next";
import { KNOP, KNOP_2 } from "@/lib/ui-stijl";
import { kaartOpslaan } from "@/lib/billing-store";

function Formulier({ onKlaar, onAnnuleer }) {
    const { t } = useTranslation();
    const stripe = useStripe();
    const elements = useElements();
    const [bezig, setBezig] = useState(false);
    const [fout, setFout] = useState(null);
    const bewaar = async (e) => {
        e.preventDefault();
        if (!stripe || !elements || bezig)
            return;
        setBezig(true);
        setFout(null);
        const { error, setupIntent } = await stripe.confirmSetup({ elements, redirect: "if_required", confirmParams: { return_url: window.location.href } });
        if (error || !setupIntent) {
            setFout(error?.message ?? t("routes.abonnement.billing.fout"));
            setBezig(false);
            return;
        }
        try {
            await kaartOpslaan(setupIntent.id);
            onKlaar();
        }
        catch {
            setFout(t("routes.abonnement.billing.fout"));
            setBezig(false);
        }
    };
    return (<form onSubmit={bewaar} className="space-y-4">
      <PaymentElement />
      {fout ? <p role="alert" className="rounded-[16px] bg-white/70 px-3.5 py-2.5 text-sm">{fout}</p> : null}
      <div className="flex gap-2">
        <button type="button" onClick={onAnnuleer} className={`${KNOP_2} flex-1`}>{t("common.annuleren")}</button>
        <button type="submit" disabled={!stripe || bezig} className={`${KNOP} flex-1`}>{bezig ? t("routes.abonnement.billing.bezig") : t("routes.abonnement.billing.beheer.kaartOpslaan")}</button>
      </div>
    </form>);
}
/** Een nieuwe betaalkaart bewaren, binnen de app (Stripe Elements). Kaartgegevens gaan rechtstreeks naar Stripe. */
export default function KaartWijzigen({ clientSecret, publishableKey, onKlaar, onAnnuleer }) {
    const stripe = useMemo(() => loadStripe(publishableKey), [publishableKey]);
    return (<Elements stripe={stripe} options={{ clientSecret }}><Formulier onKlaar={onKlaar} onAnnuleer={onAnnuleer}/></Elements>);
}
