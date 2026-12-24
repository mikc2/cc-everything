/** What the reader needs to be told about how captioning is going. */

import type { TFunction } from "i18next";
import { type CaptionStatus, ownNames, type Settings } from "../host/snapshot.ts";

export interface Note {
  /** The part of System Settings that would help, if any. */
  pane?: "audioPermission" | "languagePack";
  text: string;
}

/** The strip is click-through, so it names menu items rather than offer buttons. */
export function statusNotes(
  status: CaptionStatus,
  { translation, nativeLanguage }: Pick<Settings, "translation" | "nativeLanguage">,
  lines: number,
  t: TFunction,
): Note[] {
  const notes: Note[] = [];
  // The menu's own words, so a note cannot name an item the menu calls something else.
  const items = { stop: t("menu.stop"), start: t("menu.start") };
  switch (status.phase) {
    case "off":
    case "ended":
      break;
    case "loading":
      notes.push({ text: t("status.starting") });
      break;
    case "downloading":
      notes.push({ text: t("strip.downloading") });
      break;
    case "failed":
      notes.push({ text: t("strip.failed", { ...items, problem: status.problem ?? "" }) });
      break;
    case "listening":
      if (status.problem !== null) {
        notes.push({ text: t("strip.problem", { ...items, problem: status.problem }) });
      } else if (status.silent) {
        notes.push({ pane: "audioPermission", text: t("strip.silent", { menuItem: t("menu.audioPermission") }) });
      } else if (lines === 0) {
        notes.push({ text: t("strip.listening") });
      }
      break;
    default: {
      const _exhaustive: never = status.phase;
      return _exhaustive;
    }
  }
  // Said only while captions run; English carries on without a translation.
  if (translation && nativeLanguage !== "en" && status.phase !== "off" && status.phase !== "failed") {
    const language = ownNames[nativeLanguage];
    if (status.translator === "languagePackMissing") {
      notes.push({ pane: "languagePack", text: t("strip.packMissing", { language, pack: t(`pack.${nativeLanguage}`), menuItem: t("menu.languagePack") }) });
    } else if (status.translator === "unavailable") {
      notes.push({ text: t("strip.translationUnavailable", { language }) });
    }
  }
  return notes;
}
