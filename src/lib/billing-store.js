import { useSyncExternalStore } from "react";
import { api } from "@/lib/api";
/**
 * Abonnement: één bron voor "wat mag deze gebruiker nu?". De server (billing-status) rekent het uit; de browser
 * vertrouwt nooit zichzelf. Betalen gaat via een Stripe-pagina die `billing-checkout` voor ons opent; of een
 * betaling gelukt is, weet alleen de server (webhook), dus na terugkeren peilen we billing-status.
 * - `toegang`: { enforced, state, plan, isPayer, canWrite, banner, … } of null (nog niet geladen / niet bereikbaar)
 * - `voor`: gebruikers-id waarvoor dit geladen is (ook na een fout, zodat de app niet blijft wachten)
 * Met `enforced: false` (standaard op de server) verandert er niets voor de gebruiker.
 */
const leeg = { voor: null, laden: false, toegang: null, plannen: [], proefDagen: 14, proefMag: true, fout: null };
let state = leeg;
const luisteraars = new Set();
function zet(p) {
    state = { ...state, ...p };
    luisteraars.forEach((l) => l());
}
export const useBilling = () => useSyncExternalStore((l) => { luisteraars.add(l); return () => luisteraars.delete(l); }, () => state, () => state);
export function resetBilling() {
    if (state !== leeg)
        zet({ ...leeg });
}
/** Haalt toegang en plannen op. `stil`: geen laadbalk (achtergrond/peilen). */
export async function laadBilling(gebruikerId, { stil = true, sync = false } = {}) {
    zet({ laden: true });
    try {
        const r = await api("billing-status", "status", sync ? { sync: true } : {}, { stil });
        zet({ voor: gebruikerId, laden: false, toegang: r.entitlement ?? null, plannen: r.plans ?? [], proefDagen: r.trial_days ?? 14, proefMag: r.trial_eligible !== false, fout: null });
    }
    catch (e) {
        // Niet bereikbaar of nog niet uitgerold: de app blijft werken (geen vergrendeling op een fout).
        zet({ voor: gebruikerId, laden: false, toegang: null, fout: e?.code ?? "SERVER" });
    }
}
/** Zonder abonnement is alleen een kind toevoegen gratis. "Overslaan" onthouden we per gebruiker (alleen een voorkeur; de server blokkeert alles wat een plan nodig heeft). */
const SKIP = "abonnement-overgeslagen:";
export const isOvergeslagen = (id) => { try { return !!id && localStorage.getItem(SKIP + id) === "1"; } catch { return false; } };
export function slaOver(id) {
    try { localStorage.setItem(SKIP + id, "1"); } catch { /* privémodus */ }
    zet({});
}
/** Afgedwongen en geen lopend abonnement (niets gekozen, of afgesloten). */
export const zonderPlan = (b) => !!b.toegang?.enforced && ["none", "closed"].includes(b.toegang.state);
/** Moet deze gebruiker eerst een abonnement kiezen? Niet als die bewust heeft overgeslagen (alleen bij "none"). */
export const moetKiezen = (b, id) => zonderPlan(b) && !(b.toegang.state === "none" && isOvergeslagen(id));
/** Overgeslagen en nog zonder plan: alleen kinderen toevoegen, verder alles op slot. */
export const beperkt = (b, id) => zonderPlan(b) && !moetKiezen(b, id);
/** Gedeelde onderdelen (berichten, afspraken, voorstellen) vragen het Gezin-plan; ook tijdens de proef. */
export const deelStaatUit = (b) => !!b.toegang?.enforced && !!b.toegang && b.toegang.canWrite && !b.toegang.canUseShared;
/** Start een betaling: de server maakt een Stripe-sessie; het formulier opent in de app (EmbeddedCheckout). */
export async function startCheckout(planId) {
    const r = await api("billing-checkout", "create", { plan_id: planId, redirect_origin: window.location.origin });
    return { clientSecret: r.client_secret, publishableKey: r.publishable_key };
}
export async function openPortaal() {
    const r = await api("billing-portal", "create", { redirect_origin: window.location.origin });
    window.location.assign(r.url);
}
/** Abonnement beheren binnen de app (billing-manage): kaart, opzeggen, hervatten, plan wijzigen, kaart vervangen. */
export const beheerDetails = () => api("billing-manage", "details");
export async function zegOp() { await api("billing-manage", "cancel"); await verversNa(); }
export async function hervat() { await api("billing-manage", "resume"); await verversNa(); }
export async function wijzigPlan(planId) { await api("billing-manage", "change-plan", { plan_id: planId }); await verversNa(); }
export const kaartSetup = () => api("billing-manage", "setup-intent");
export async function kaartOpslaan(setupIntentId) { await api("billing-manage", "set-payment-method", { setup_intent_id: setupIntentId }); }
async function verversNa() {
    if (state.voor)
        await laadBilling(state.voor, { stil: true });
}
