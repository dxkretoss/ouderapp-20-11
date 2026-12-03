import { useTranslation } from "react-i18next";
import { Link, useRouter, useRouterState } from "@tanstack/react-router";
import { Assistent } from "@/components/Assistent";
import { AppIcon } from "@/components/AppIcon";
import { useOngelezenTotaal } from "@/lib/berichten-store";
import { useStart } from "@/lib/start-store";
import { useKringMomentenVoeden } from "@/lib/overdracht-store";
import { isVanOverzicht, vraagHeropen, wisTerug } from "@/lib/terug-store";
import { Chevron, MetChevron } from "@/components/Tekens";
import { AbonnementBanner } from "@/components/AbonnementBanner";
// Houdt de bezochte pagina's binnen de app bij, zodat "terug" altijd
// naar een echte app-pagina gaat (ook bij een directe paginalading).
const appGeschiedenis = [];
/** Hoofdschermen uit de onderste balk: daar hoort geen terugknop (zoals in een mobiele app). */
export const TAB_PADEN = ["/", "/agenda", "/berichten", "/kosten", "/boodschappen", "/meer"];
export const isTabPagina = (pathname) => TAB_PADEN.includes(pathname.replace(/\/+$/, "") || "/");
/** De ene terugknop van de app: rond, met een chevron. Ook voor terug binnen een scherm (onClick). */
export function TerugKnop({ onClick, label, className = "" }) {
    const { t } = useTranslation();
    return (<button type="button" onClick={onClick} className={`knop-kruis size-10 shrink-0 active:scale-95 ${className}`} aria-label={label ?? t("common.terug")}>
      <Chevron richting="links" className="size-5"/>
    </button>);
}
export function BackButton({ terug = "/meer" }) {
    const router = useRouter();
    const pathname = useRouterState({ select: (s) => s.location.pathname });
    if (appGeschiedenis[appGeschiedenis.length - 1] !== pathname)
        appGeschiedenis.push(pathname);
    if (isTabPagina(pathname))
        return null;
    return (<TerugKnop onClick={() => {
            appGeschiedenis.pop(); // huidige pagina
            const vorige = appGeschiedenis.pop();
            if (vorige)
                window.history.back();
            else
                router.navigate({ to: terug });
        }}/>);
}
const navItems = [
    { to: "/", id: "home", icoon: "home" },
    { to: "/agenda", id: "agenda", icoon: "agenda" },
    { to: "/berichten", id: "berichten", icoon: "berichten" },
    { to: "/kosten", id: "kosten", icoon: "kosten" },
    { to: "/meer", id: "menu", icoon: "meer" },
];
const meerPaden = [
    "/meer",
    "/evaluatie",
    "/kind-tips",
    "/documenten",
    "/kinderen",
    "/verbonden-personen",
    "/afspraken",
    "/professionals",
    "/instellingen",
    "/zorgregeling",
    "/solo",
    "/welkom",
    "/wissel",
    "/taken",
    "/spullen",
    "/planning",
    "/samen-regelen",
    "/ondersteuning",
    "/extra-ondersteuning",
    "/contact",
    "/halen-brengen",
    "/begeleider-gesprek",
    "/gezag",
    "/beslissingen",
    "/tijdlijn",
    "/exporteren",
    "/gesprekken",
    "/kring",
    "/abonnement",
    "/juridische-hulp",
];
export function AppShell({ children, breed = false }) {
    const { t } = useTranslation();
    const pathname = useRouterState({ select: (s) => s.location.pathname });
    const { eigen } = useStart();
    const ongelezen = useOngelezenTotaal();
    useKringMomentenVoeden();
    const isActive = (to) => {
        if (to === "/")
            return pathname === "/";
        if (to === "/kosten" && pathname.startsWith("/boodschappen"))
            return true;
        if (to === "/meer" && pathname.startsWith("/boodschappen"))
            return false;
        if (to === "/meer")
            return meerPaden.some((p) => pathname.startsWith(p));
        return pathname.startsWith(to);
    };
    return (<div className={`app-canvas min-h-screen w-full font-body text-ink ${breed ? "zonder-kader" : ""}`}>
      <div className={`relative mx-auto max-w-md px-5 ${breed ? "md:max-w-3xl lg:max-w-6xl" : ""}`} style={{ paddingTop: "max(2rem, calc(env(safe-area-inset-top, 0px) + 1rem))", paddingBottom: "calc(6.5rem + env(safe-area-inset-bottom, 0px))" }}>
        {pathname !== "/" && isVanOverzicht() ? (<Link to="/" onClick={vraagHeropen} className="mb-3 inline-flex min-h-9 items-center gap-1 rounded-full bg-muted px-3.5 text-xs font-semibold text-ink-soft"><MetChevron richting="links">{t("components.AppShell.terugOverzicht")}</MetChevron></Link>) : null}
        {pathname === "/" ? <AbonnementBanner /> : null}
        {children}
      </div>

      <div aria-hidden="true" className="pointer-events-none fixed inset-x-0 bottom-0 z-10 h-28 bg-gradient-to-t from-[var(--background)] via-[color-mix(in_oklab,var(--background)_75%,transparent)] to-transparent"/>
      <nav aria-label={t("components.AppShell.navLabel")} className="fixed bottom-0 left-1/2 z-20 w-full max-w-md -translate-x-1/2 px-4" style={{ paddingBottom: "max(12px, env(safe-area-inset-bottom, 0px))" }}>
        <div className="grid grid-cols-5 overflow-hidden rounded-[26px] border border-white/80 bg-[color-mix(in_oklab,var(--card)_94%,transparent)] px-1 shadow-[0_18px_40px_-16px_rgba(47,74,58,.35),0_2px_10px_rgba(60,50,40,.06)] backdrop-blur-2xl backdrop-saturate-150 dark:border-white/10">
          {navItems.map((item) => {
            const actief = isActive(item.to);
            return (<Link key={item.to} to={item.to} onClick={wisTerug} aria-current={actief ? "page" : undefined} className="group relative flex min-h-[62px] flex-col items-center justify-center gap-1 outline-none focus-visible:bg-brand-soft/60">
              <span aria-hidden="true" className={`absolute top-0 h-[3px] rounded-b-full bg-brand transition-all duration-300 ease-out ${actief ? "w-8 opacity-100" : "w-0 opacity-0"}`}/>
              <span className={`relative grid place-items-center transition-transform duration-300 ease-out group-active:scale-90 ${actief ? "-translate-y-px [&_svg]:!text-brand [&_svg]:![fill:color-mix(in_oklab,var(--brand)_14%,transparent)] [&_svg]:!opacity-100" : "[&_svg]:!text-ink-soft [&_svg]:![fill:none] [&_svg]:!opacity-80 group-hover:[&_svg]:!opacity-100"}`}>
                <AppIcon functie={item.icoon} vorm="kaal" maat="lg" actief={actief}/>
                {item.to === "/berichten" && ongelezen > 0 ? (<span aria-label={t("components.AppShell.ongelezen", { count: ongelezen })} className="absolute -right-2.5 -top-1.5 grid h-[18px] min-w-[18px] place-items-center rounded-full bg-[#C9694B] px-1 text-[10.5px] font-black leading-none text-white ring-2 ring-[var(--card)]">{ongelezen > 9 ? "9+" : ongelezen}</span>) : null}
              </span>
              <span className={`text-[11px] leading-none tracking-[0.01em] transition-colors ${actief ? "font-extrabold text-brand" : "font-semibold text-ink-soft"}`}>
                {t(`components.AppShell.nav.${item.id}`)}
              </span>
            </Link>);
        })}
        </div>
      </nav>
    </div>);
}
export function PageHeader({ titel, subtitel, terug = "/meer", actie, zonderZoeken = false, }) {
    return (<div className="flex items-start gap-3">
      <BackButton terug={terug}/>
      <div className="min-w-0 flex-1">
        <h1 className={`lora break-words leading-tight hyphens-auto ${typeof titel === "string" && titel.length > 16 ? "text-[26px]" : "text-[32px]"}`}>{titel}</h1>
        {subtitel ? <p className="mt-1 text-sm text-ink-soft">{subtitel}</p> : null}
      </div>
      <div className="flex shrink-0 items-center gap-2">{zonderZoeken ? null : <Assistent pagina={titel}/>}{actie}</div>
    </div>);
}
export function Card({ children, className = "", ...props }) {
    return (<div className={`rounded-lg border border-border bg-card p-4 ${className}`} {...props}>{children}</div>);
}
