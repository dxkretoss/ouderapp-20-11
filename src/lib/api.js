import { useSyncExternalStore } from "react";
import { toast } from "sonner";
import i18n from "@/i18n";
import { supabase } from "@/lib/supabase";
/**
 * Eén ingang naar de server: `api(functie, actie, velden)` → edge function `functie` met body
 * `{ action, lang, ...velden }` en de sessie in de header `x-session-token`.
 * Fouten komen terug als `ApiFout` met een `code` (VALIDATION, EMAIL_TAKEN, …); de UI vertaalt
 * die via `foutTekst(code)`. Bij UNAUTHORIZED vervalt de sessie (auth-store luistert via `bijOnbevoegd`).
 * Met VITE_API_MOCK=1 (alleen lokaal) beantwoordt src/lib/api-mock.js alles in de browser.
 */
export const TOKEN_SLEUTEL = "onzeapp-sessie-token";
/** Codes waarvoor een vertaling bestaat; al het andere toont de algemene fout. */
export const FOUT_CODES = ["VALIDATION", "WEAK_PASSWORD", "EMAIL_TAKEN", "INVALID_CREDENTIALS", "ACCOUNT_DISABLED", "NOT_VERIFIED", "CODE_INVALID", "CODE_EXPIRED", "TOO_MANY_ATTEMPTS", "UNAUTHORIZED", "FORBIDDEN", "NOT_FOUND", "INVITE_EXPIRED", "INVITE_USED", "INVITE_CANCELLED", "INVITE_DECLINED", "INVITE_OWN", "INVITE_EMAIL_MISMATCH", "CHILD_LIMIT", "MIXED_CHILDREN", "NOT_OPEN", "RATE_LIMITED", "SERVER", "NETWORK", "NOT_CONFIGURED", "GONE", "SUBSCRIPTION_REQUIRED", "READ_ONLY", "FAMILY_PLAN_REQUIRED"];
export class ApiFout extends Error {
    constructor(code, bericht, status) {
        super(bericht || code);
        this.name = "ApiFout";
        this.code = code;
        this.status = status;
    }
}
/** Vertaalde, rustige foutmelding bij een code (of een ApiFout). */
export function foutTekst(fout) {
    const code = typeof fout === "string" ? fout : fout?.code;
    return i18n.t(`lib.api.fout.${FOUT_CODES.includes(code) ? code : "SERVER"}`, { minimum: 8 });
}
export function leesToken() {
    try {
        return localStorage.getItem(TOKEN_SLEUTEL);
    }
    catch {
        return null;
    }
}
export function zetToken(token) {
    try {
        if (token)
            localStorage.setItem(TOKEN_SLEUTEL, token);
        else
            localStorage.removeItem(TOKEN_SLEUTEL);
    }
    catch { /* privémodus */ }
}
const onbevoegdLuisteraars = new Set();
/** auth-store meldt zich hier aan: bij UNAUTHORIZED wordt de sessie gewist en gaat de app naar /welkom. */
export function bijOnbevoegd(f) {
    onbevoegdLuisteraars.add(f);
    return () => onbevoegdLuisteraars.delete(f);
}
// Alleen met VITE_API_MOCK=1: Vite vervangt de vergelijking door een constante, zodat de mock
// in een productiebuild volledig wegvalt.
const mockModule = typeof import.meta.env !== "undefined" && import.meta.env.VITE_API_MOCK === "1" ? import("./api-mock.js") : null;
export const isMock = mockModule !== null;
async function roepAan(functie, body, token) {
    if (mockModule)
        return (await mockModule).roepAan(functie, body, token);
    if (!supabase)
        return { status: 0, data: { success: false, code: "NOT_CONFIGURED", message: "VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY missing" } };
    const { data, error } = await supabase.functions.invoke(functie, { body, headers: token ? { "x-session-token": token } : {} });
    if (!error)
        return { status: 200, data };
    // Fout-antwoord van de function: lees de JSON-body voor de code.
    const antwoord = error.context;
    if (antwoord && typeof antwoord.json === "function") {
        let inhoud = null;
        try {
            inhoud = await antwoord.clone().json();
        }
        catch { /* geen JSON */ }
        return { status: antwoord.status ?? 500, data: inhoud ?? { success: false, code: "SERVER" } };
    }
    return { status: 0, data: { success: false, code: error.name === "FunctionsFetchError" ? "NETWORK" : "SERVER", message: error.message } };
}
/**
 * Lopende server-aanroepen, voor de laadbalk bovenin de app. Achtergrond-verversingen (badge,
 * peilen van berichten) geven `{ stil: true }` mee en tellen niet mee.
 */
let lopend = 0;
const lopendLuisteraars = new Set();
const meldLopend = () => lopendLuisteraars.forEach((l) => l());
export function useLopendeAanroepen() {
    return useSyncExternalStore((l) => { lopendLuisteraars.add(l); return () => lopendLuisteraars.delete(l); }, () => lopend, () => 0);
}
export async function api(functie, actie, velden = {}, opties = {}) {
    const token = leesToken();
    const body = { action: actie, lang: i18n.resolvedLanguage === "en" ? "en" : "nl", ...velden };
    const tel = !opties.stil;
    let res;
    if (tel) {
        lopend++;
        meldLopend();
    }
    try {
        res = await roepAan(functie, body, token);
    }
    catch (e) {
        throw new ApiFout("NETWORK", e?.message);
    }
    finally {
        if (tel) {
            lopend--;
            meldLopend();
        }
    }
    const data = res?.data;
    if (data && data.success !== false && res.status < 400)
        return data;
    const code = data?.code || "SERVER";
    onderdrukBillingMelding(code);
    if (code === "UNAUTHORIZED" && token)
        onbevoegdLuisteraars.forEach((f) => f());
    throw new ApiFout(code, data?.message, res?.status);
}
/**
 * Abonnement-meldingen ("kies eerst een plan"): alleen tonen als de gebruiker er zelf om vroeg (een tik of toets in de
 * laatste 3 s), en nooit dubbel. Achtergrond-laden bij openen of verversen blijft dus stil; één vaste toast-id voorkomt dubbele.
 */
const BILLING_CODES = ["SUBSCRIPTION_REQUIRED", "READ_ONLY", "FAMILY_PLAN_REQUIRED"];
let laatsteGebaar = 0;
let stilTot = 0;
if (typeof window !== "undefined") {
    for (const ev of ["pointerdown", "keydown", "touchstart"])
        window.addEventListener(ev, () => { laatsteGebaar = Date.now(); }, { capture: true, passive: true });
    const echt = toast.error.bind(toast);
    toast.error = (bericht, opties) => {
        const isBilling = typeof bericht === "string" && BILLING_CODES.some((c) => foutTekst(c) === bericht);
        if (!isBilling)
            return echt(bericht, opties);
        if (Date.now() < stilTot)
            return undefined;
        return echt(bericht, { ...opties, id: "abonnement-nodig" });
    };
}
export function onderdrukBillingMelding(code) {
    if (BILLING_CODES.includes(code))
        stilTot = Date.now() - laatsteGebaar > 3000 ? Date.now() + 2000 : 0;
}
