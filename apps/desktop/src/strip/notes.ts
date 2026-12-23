/** What the reader needs to be told about how captioning is going. */

import type { CaptionStatus } from "../host/snapshot.ts";

export interface Note {
  /** The part of System Settings that would help, if any. */
  pane?: "audioPermission" | "languagePack";
  text: string;
}

/** The strip is click-through, so it names menu items rather than offer buttons. */
export function statusNotes(status: CaptionStatus, translation: boolean, lines: number): Note[] {
  const notes: Note[] = [];
  switch (status.phase) {
    case "off":
    case "ended":
      break;
    case "loading":
      notes.push({ text: "Starting captions…" });
      break;
    case "downloading":
      notes.push({ text: "Downloading the speech model. This happens once." });
      break;
    case "failed":
      notes.push({ text: `Captions stopped working. ${status.problem ?? ""} Choose Stop captions, then Start captions, in the CC menu.` });
      break;
    case "listening":
      if (status.problem !== null) {
        notes.push({ text: `${status.problem} If this stays, choose Stop captions, then Start captions, in the CC menu.` });
      } else if (status.silent) {
        notes.push({
          pane: "audioPermission",
          text: "Hearing nothing. If something is playing, choose “Open audio permission settings…” in the CC menu, turn on CC Everything under System Audio Recording Only, then stop and start captions.",
        });
      } else if (lines === 0) {
        notes.push({ text: "Listening for speech…" });
      }
      break;
    default: {
      const _exhaustive: never = status.phase;
      return _exhaustive;
    }
  }
  // Said only while captions run; English carries on without Chinese.
  if (translation && status.phase !== "off" && status.phase !== "failed") {
    if (status.translator === "languagePackMissing") {
      notes.push({
        pane: "languagePack",
        text: "No Chinese yet: Apple’s language pack is missing. Choose “Install Chinese translation…” in the CC menu, click Translation Languages…, and download English and Chinese (Mandarin, Traditional).",
      });
    } else if (status.translator === "unavailable") {
      notes.push({ text: "Chinese translation is not available. Captions continue in English." });
    }
  }
  return notes;
}
