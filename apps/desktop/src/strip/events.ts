/** What the host's commands and state mean for the caption history. */

import type { CaptionEvent } from "@cc-everything/text-strip";
import type { StripCommand } from "../host/client.ts";
import type { HostLine } from "../host/snapshot.ts";

export function lineEvents({ id, text, lang, translation, translationLang, final, lag }: HostLine): CaptionEvent[] {
  if (final && text === "") return [{ kind: "remove", id }];
  const events: CaptionEvent[] = [{ kind: final ? "final" : "partial", id, text, lang, lag }];
  if (translation !== null) events.push({ kind: "translation", id, text: translation, lang: translationLang });
  return events;
}

/** `wake` asks nothing of the history. */
export function commandEvent(command: Exclude<StripCommand, "wake">, held: number): CaptionEvent {
  switch (command) {
    case "scrollBack":
      return { kind: "scrollBack", held };
    case "returnToLive":
      return { kind: "returnToLive" };
    default: {
      const _exhaustive: never = command;
      return _exhaustive;
    }
  }
}

/**
 * A strip that is hidden or stopped takes no commands, so it goes back to live
 * rather than reappear scrolled back.
 */
export function offScreenEvents(session: { running: boolean; stripVisible: boolean }): CaptionEvent[] {
  return session.running && session.stripVisible ? [] : [{ kind: "returnToLive" }];
}
