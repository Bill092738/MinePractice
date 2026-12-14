// The page's behaviour: Carbon's web components, the language switch and a
// download button for the visitor's system. Everything else is static HTML.
import "./styles.scss";

// Each import registers one element (cds-button, ...). Importing the
// components' index.js would pull in every variant and triple the size.
import "@carbon/web-components/es/components/button/button.js";
import "@carbon/web-components/es/components/link/link.js";
import "@carbon/web-components/es/components/skip-to-content/skip-to-content.js";
import "@carbon/web-components/es/components/tag/tag.js";
import "@carbon/web-components/es/components/tile/tile.js";
import "@carbon/web-components/es/components/ui-shell/header.js";
import "@carbon/web-components/es/components/ui-shell/header-name.js";
import "@carbon/web-components/es/components/ui-shell/header-nav.js";
import "@carbon/web-components/es/components/ui-shell/header-nav-item.js";
import "@carbon/web-components/es/components/ui-shell/header-global-action.js";

import { chinese, english, type Language } from "./strings.ts";

const storageKey = "minepractice-language";

// The English text as written in index.html, kept so switching back works.
const original = new Map<Element, string>();

function text(language: Language, key: string): string {
  if (language === "zh-CN") {
    return chinese[key] ?? english[key] ?? key;
  }
  return english[key] ?? key;
}

/** Linux or Windows, judged from the browser; null for anything else (macOS, phones). */
function detectPlatform(): "linux" | "windows" | null {
  const agent = navigator.userAgent;
  if (/Android|iPhone|iPad/i.test(agent)) {
    return null;
  }
  if (/Windows/i.test(agent)) {
    return "windows";
  }
  if (/Linux|X11|CrOS/i.test(agent)) {
    return "linux";
  }
  return null;
}

/** ?lang=, then the visitor's earlier choice, then the browser's language. */
function initialLanguage(): Language {
  const asked = new URLSearchParams(location.search).get("lang");
  const saved = localStorage.getItem(storageKey);
  const wanted = asked ?? saved ?? navigator.language;
  return wanted.toLowerCase().startsWith("zh") ? "zh-CN" : "en";
}

function applyLanguage(language: Language): void {
  document.documentElement.lang = language;
  for (const element of document.querySelectorAll("[data-i18n]")) {
    if (!original.has(element)) {
      original.set(element, element.textContent ?? "");
    }
    const key = element.getAttribute("data-i18n")!;
    element.textContent = language === "en" ? original.get(element)!.trim() : text(language, key);
  }
  for (const image of document.querySelectorAll<HTMLImageElement>("[data-i18n-alt]")) {
    if (!original.has(image)) {
      original.set(image, image.alt);
    }
    image.alt = language === "en" ? original.get(image)! : text(language, image.dataset.i18nAlt!);
  }
  document.title =
    language === "en"
      ? "MinePractice: a Minecraft launcher you can just open and play"
      : "MinePractice：打开就能玩的 Minecraft 启动器";
  showPrimaryDownload(language);
}

// The big button downloads the package for this system straight away;
// elsewhere it goes to the download section.
function showPrimaryDownload(language: Language): void {
  const button = document.querySelector<HTMLElement & { href: string }>("#download-primary");
  const label = button?.querySelector("[data-i18n]");
  const platform = detectPlatform();
  if (!button || !label || !platform) {
    return;
  }
  const tile = document.querySelector(`[data-platform="${platform}"] cds-button`);
  const href = tile?.getAttribute("href");
  if (href) {
    button.href = href;
  }
  label.textContent = text(language, platform === "linux" ? "hero.downloadLinux" : "hero.downloadWindows");
  document.querySelector(`[data-platform="${platform}"]`)?.classList.add("platform--yours");
}

// During development, say which keys index.html uses that strings.ts lacks.
function checkStrings(): void {
  if (!import.meta.env.DEV) {
    return;
  }
  const keys = [
    ...[...document.querySelectorAll("[data-i18n]")].map((e) => e.getAttribute("data-i18n")!),
    ...[...document.querySelectorAll<HTMLElement>("[data-i18n-alt]")].map((e) => e.dataset.i18nAlt!),
  ];
  const missing = keys.filter((key) => !(key in chinese));
  if (missing.length > 0) {
    console.warn("strings.ts has no Chinese for:", missing);
  }
}

let language = initialLanguage();
applyLanguage(language);
checkStrings();

document.querySelector("#language")?.addEventListener("click", () => {
  language = language === "en" ? "zh-CN" : "en";
  localStorage.setItem(storageKey, language);
  applyLanguage(language);
});
