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

import { english, experimentalNote, languages, rightToLeft, translations, type Language } from "./strings.ts";

const storageKey = "minepractice-language";

// The English text as written in index.html, kept so switching back works.
const original = new Map<Element, string>();
const originalTitle = document.title;

function text(language: Language, key: string): string {
  const translated = language === "en" ? undefined : translations[language][key];
  return translated ?? english[key] ?? key;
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

/** The page's language for a tag such as "he-IL" or "zh-TW"; English if it has none. */
function matchLanguage(tag: string): Language {
  const primary = (t: string) => t.toLowerCase().split("-")[0];
  return languages.find((language) => primary(language) === primary(tag)) ?? "en";
}

/** ?lang=, then the visitor's earlier choice, then the browser's language. */
function initialLanguage(): Language {
  const asked = new URLSearchParams(location.search).get("lang");
  const saved = localStorage.getItem(storageKey);
  return matchLanguage(asked ?? saved ?? navigator.language);
}

function applyLanguage(language: Language): void {
  document.documentElement.lang = language;
  document.documentElement.dir = rightToLeft.includes(language) ? "rtl" : "ltr";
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
  document.title = language === "en" ? originalTitle : text(language, "page.title");
  const note = document.querySelector<HTMLElement>("#translation-note");
  if (note) {
    note.textContent = experimentalNote[language] ?? "";
    note.hidden = !note.textContent;
  }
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
// Chinese stands for all translations: tsc checks that they have the same keys.
function checkStrings(): void {
  if (!import.meta.env.DEV) {
    return;
  }
  const keys = [
    ...[...document.querySelectorAll("[data-i18n]")].map((e) => e.getAttribute("data-i18n")!),
    ...[...document.querySelectorAll<HTMLElement>("[data-i18n-alt]")].map((e) => e.dataset.i18nAlt!),
  ];
  const missing = keys.filter((key) => !(key in translations["zh-CN"]));
  if (missing.length > 0) {
    console.warn("strings.ts has no translation for:", missing);
  }
}

function setUpLanguageList(): void {
  const list = document.querySelector<HTMLSelectElement>("#language");
  if (!list) {
    return;
  }
  const show = (language: Language) => {
    applyLanguage(language);
    list.value = language;
    list.setAttribute("aria-label", text(language, "nav.language"));
  };
  show(initialLanguage());
  list.addEventListener("change", () => {
    const language = matchLanguage(list.value);
    localStorage.setItem(storageKey, language);
    // A ?lang= in the address would undo the choice on the next reload.
    const address = new URL(location.href);
    if (address.searchParams.has("lang")) {
      address.searchParams.set("lang", language);
      history.replaceState(null, "", address);
    }
    show(language);
  });
}

setUpLanguageList();
checkStrings();
