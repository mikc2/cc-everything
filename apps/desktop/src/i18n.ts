/** The windows' text. The host reads the same files (`src-tauri/src/i18n.rs`) and says which language to use. */

import i18n from "i18next";
import { initReactI18next } from "react-i18next";
import en from "./locales/en.json";
import zhHans from "./locales/zh-Hans.json";
import zhHant from "./locales/zh-Hant.json";

export const uiLanguages = ["en", "zh-Hant", "zh-Hans"] as const;
export type UiLanguage = (typeof uiLanguages)[number];

// Keys are flat ("menu.quit"), and React already escapes what it draws.
i18n.use(initReactI18next).init({
  resources: { en: { translation: en }, "zh-Hant": { translation: zhHant }, "zh-Hans": { translation: zhHans } },
  lng: "en",
  fallbackLng: "en",
  keySeparator: false,
  nsSeparator: false,
  interpolation: { escapeValue: false },
  initAsync: false,
});

declare module "i18next" {
  interface CustomTypeOptions {
    keySeparator: false;
    nsSeparator: false;
    resources: { translation: typeof en };
  }
}

/** Switches every window text, and the glyph shapes, to the host's language. */
export function showIn(language: UiLanguage): void {
  if (i18n.language !== language) i18n.changeLanguage(language).catch((error: unknown) => console.error("[i18n]", error));
  document.documentElement.lang = language;
}

export default i18n;
