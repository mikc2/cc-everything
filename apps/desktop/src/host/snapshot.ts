/**
 * What the Rust host sends (`Snapshot` in src-tauri/src/host.rs), parsed from
 * `unknown` here so the windows can trust the types.
 */

export const actions = ["toggleCaptions", "toggleStrip", "scrollBack", "returnLive"] as const;
export type Action = (typeof actions)[number];

export const positions = ["bottom", "top"] as const;
export const speechModels = ["tiny", "small", "medium"] as const;
export const translators = ["opusMt", "apple"] as const;

export interface Settings {
  translation: boolean;
  linesHeld: number;
  textSize: number;
  position: (typeof positions)[number];
  background: number;
  clickThrough: boolean;
  shortcuts: Record<Action, string>;
  speechModel: (typeof speechModels)[number];
  translator: (typeof translators)[number];
  showLag: boolean;
}

export interface Snapshot {
  revision: number;
  platform: string;
  settings: Settings;
  session: { running: boolean; stripVisible: boolean; developerOpen: boolean; notice: string | null };
  shortcutErrors: Partial<Record<Action, string>>;
}

export function parseSnapshot(input: unknown): Snapshot {
  const root = record(input, "snapshot");
  const settings = record(root.settings, "settings");
  const shortcuts = record(settings.shortcuts, "shortcuts");
  const session = record(root.session, "session");
  const errors = record(root.shortcutErrors, "shortcutErrors");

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
      translator: oneOf(translators, settings.translator, "translator"),
      showLag: flag(settings.showLag, "showLag"),
    },
    session: {
      running: flag(session.running, "running"),
      stripVisible: flag(session.stripVisible, "stripVisible"),
      developerOpen: flag(session.developerOpen, "developerOpen"),
      notice: session.notice === null ? null : text(session.notice, "notice"),
    },
    shortcutErrors,
  };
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
