/**
 * What the Rust host sends (`Snapshot` in src-tauri/src/host.rs), parsed from
 * `unknown` here so the windows can trust the types.
 */

import { type UiLanguage, uiLanguages } from "../i18n.ts";

export const actions = ["toggleCaptions", "toggleStrip", "scrollBack", "returnLive"] as const;
export type Action = (typeof actions)[number];

export const positions = ["bottom", "top"] as const;
export const textAligns = ["left", "center", "right"] as const;
export const captionStyles = ["lines", "pieces"] as const;
/** How long a quiet spell is, in seconds. */
export const quietSpells = ["off", "5", "10", "30", "60"] as const;
export type QuietSpell = (typeof quietSpells)[number];
export const speechModels = ["tiny", "small", "medium"] as const;
export const appLanguages = ["system", "en", "zh-Hant", "zh-Hans"] as const;
/** The languages that can be heard, chosen by hand. */
export const spokenLanguages = ["en", "ja"] as const;
export type SpokenLanguage = (typeof spokenLanguages)[number];
export const nativeLanguages = ["zh-Hant", "zh-Hans", "en", "ja", "ko", "es", "fr", "de", "it", "pt"] as const;
export type NativeLanguage = (typeof nativeLanguages)[number];
/** Each language named in its own script, so it can be found from any of them. */
export const ownNames: Record<NativeLanguage, string> = {
  "zh-Hant": "繁體中文",
  "zh-Hans": "简体中文",
  en: "English",
  ja: "日本語",
  ko: "한국어",
  es: "Español",
  fr: "Français",
  de: "Deutsch",
  it: "Italiano",
  pt: "Português",
};
export const phases = ["off", "loading", "downloading", "listening", "ended", "failed"] as const;
export const translatorStates = ["ready", "languagePackMissing", "unavailable"] as const;

/** How captioning is going (`Status` in src-tauri/src/captions.rs). */
export interface CaptionStatus {
  phase: (typeof phases)[number];
  /** Nothing at all has been heard since listening began. */
  silent: boolean;
  /** Null until the helper says. */
  translator: (typeof translatorStates)[number] | null;
  problem: string | null;
}

export interface Settings {
  translation: boolean;
  linesHeld: number;
  textSize: number;
  textAlign: (typeof textAligns)[number];
  captionStyle: (typeof captionStyles)[number];
  /** The quiet spell after which old captions clear. */
  autoClear: QuietSpell;
  /** The quiet spell after which the whole strip hides. */
  autoHide: QuietSpell;
  position: (typeof positions)[number];
  background: number;
  clickThrough: boolean;
  shortcuts: Record<Action, string>;
  speechModel: (typeof speechModels)[number];
  showLag: boolean;
  appLanguage: (typeof appLanguages)[number];
  nativeLanguage: NativeLanguage;
  spokenLanguage: SpokenLanguage;
}

/** Whether captions need a second line: not when what is heard is already in the reader's language. */
export function translates({ nativeLanguage, spokenLanguage }: Pick<Settings, "nativeLanguage" | "spokenLanguage">): boolean {
  return nativeLanguage !== spokenLanguage;
}

/** Whether lines are being cut into short pieces. The host only asks for that of English speech. */
export function cutsIntoPieces({ captionStyle, spokenLanguage }: Pick<Settings, "captionStyle" | "spokenLanguage">): boolean {
  return captionStyle === "pieces" && spokenLanguage === "en";
}

export interface Snapshot {
  revision: number;
  platform: string;
  settings: Settings;
  session: { running: boolean; stripVisible: boolean; developerOpen: boolean; notice: string | null };
  captions: CaptionStatus;
  shortcutErrors: Partial<Record<Action, string>>;
  /** The language to show, after "system" has been worked out. */
  uiLanguage: UiLanguage;
}

export function parseSnapshot(input: unknown): Snapshot {
  const root = record(input, "snapshot");
  const settings = record(root.settings, "settings");
  const shortcuts = record(settings.shortcuts, "shortcuts");
  const session = record(root.session, "session");
  const errors = record(root.shortcutErrors, "shortcutErrors");
  const captions = record(root.captions, "captions");

  const shortcutErrors: Partial<Record<Action, string>> = {};
  for (const action of actions) {
    if (errors[action] !== undefined) shortcutErrors[action] = text(errors[action], action);
  }

  return {
    revision: number(root.revision, "revision"),
    platform: text(root.platform, "platform"),
    settings: {
      translation: flag(settings.translation, "translation"),
      linesHeld: number(settings.linesHeld, "linesHeld"),
      textSize: number(settings.textSize, "textSize"),
      textAlign: oneOf(textAligns, settings.textAlign, "textAlign"),
      captionStyle: oneOf(captionStyles, settings.captionStyle, "captionStyle"),
      autoClear: oneOf(quietSpells, settings.autoClear, "autoClear"),
      autoHide: oneOf(quietSpells, settings.autoHide, "autoHide"),
      position: oneOf(positions, settings.position, "position"),
      background: number(settings.background, "background"),
      clickThrough: flag(settings.clickThrough, "clickThrough"),
      shortcuts: {
        toggleCaptions: text(shortcuts.toggleCaptions, "toggleCaptions"),
        toggleStrip: text(shortcuts.toggleStrip, "toggleStrip"),
        scrollBack: text(shortcuts.scrollBack, "scrollBack"),
        returnLive: text(shortcuts.returnLive, "returnLive"),
      },
      speechModel: oneOf(speechModels, settings.speechModel, "speechModel"),
      showLag: flag(settings.showLag, "showLag"),
      appLanguage: oneOf(appLanguages, settings.appLanguage, "appLanguage"),
      nativeLanguage: oneOf(nativeLanguages, settings.nativeLanguage, "nativeLanguage"),
      spokenLanguage: oneOf(spokenLanguages, settings.spokenLanguage, "spokenLanguage"),
    },
    session: {
      running: flag(session.running, "running"),
      stripVisible: flag(session.stripVisible, "stripVisible"),
      developerOpen: flag(session.developerOpen, "developerOpen"),
      notice: session.notice === null ? null : text(session.notice, "notice"),
    },
    captions: {
      phase: oneOf(phases, captions.phase, "phase"),
      silent: flag(captions.silent, "silent"),
      translator: captions.translator === null ? null : oneOf(translatorStates, captions.translator, "translator"),
      problem: captions.problem === null ? null : text(captions.problem, "problem"),
    },
    shortcutErrors,
    uiLanguage: oneOf(uiLanguages, root.uiLanguage, "uiLanguage"),
  };
}

/** One caption line as the host holds it (`Line` in src-tauri/src/captions.rs). */
export interface HostLine {
  id: string;
  text: string;
  /** The language `text` is in. */
  lang: SpokenLanguage;
  /** Null while still to come, empty if there will be none. */
  translation: string | null;
  /** The language `translation` is in. */
  translationLang: NativeLanguage;
  final: boolean;
  lag: number;
}

export function parseLine(input: unknown): HostLine {
  const line = record(input, "caption");
  return {
    id: text(line.id, "id"),
    text: text(line.text, "text"),
    lang: oneOf(spokenLanguages, line.lang, "lang"),
    translation: line.translation === null ? null : text(line.translation, "translation"),
    translationLang: oneOf(nativeLanguages, line.translationLang, "translationLang"),
    final: flag(line.final, "final"),
    lag: number(line.lag, "lag"),
  };
}

export function parseLines(input: unknown): HostLine[] {
  if (!Array.isArray(input)) throw invalid("caption list");
  return input.map(parseLine);
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function record(value: unknown, name: string): Record<string, unknown> {
  if (!isRecord(value)) throw invalid(name);
  return value;
}

function text(value: unknown, name: string): string {
  if (typeof value !== "string") throw invalid(name);
  return value;
}

function number(value: unknown, name: string): number {
  if (typeof value !== "number" || !Number.isFinite(value)) throw invalid(name);
  return value;
}

function flag(value: unknown, name: string): boolean {
  if (typeof value !== "boolean") throw invalid(name);
  return value;
}

export function oneOf<const T extends string>(options: readonly T[], value: unknown, name: string): T {
  const found = options.find((option) => option === value);
  if (found === undefined) throw invalid(name);
  return found;
}

function invalid(name: string): Error {
  return new Error(`The host sent an unreadable ${name}`);
}
