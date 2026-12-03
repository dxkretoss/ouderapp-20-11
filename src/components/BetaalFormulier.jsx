import { useMemo } from "react";
import { EmbeddedCheckout, EmbeddedCheckoutProvider } from "@stripe/react-stripe-js";
import { loadStripe } from "@stripe/stripe-js";
/** Het Stripe-betaalformulier, binnen de app. Kaartgegevens gaan rechtstreeks naar Stripe; wij zien ze nooit. */
export default function BetaalFormulier({ clientSecret, publishableKey, onKlaar }) {
    const stripe = useMemo(() => loadStripe(publishableKey), [publishableKey]);
    return (<div className="overflow-hidden rounded-[24px] bg-white">
      <EmbeddedCheckoutProvider stripe={stripe} options={{ clientSecret, onComplete: onKlaar }}>
        <EmbeddedCheckout />
      </EmbeddedCheckoutProvider>
    </div>);
}
