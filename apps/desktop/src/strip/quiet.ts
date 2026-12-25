/** When a quiet spell may clear the captions, or hide the strip. */

import { type CaptionState, captionView } from "@cc-everything/text-strip";
import type { QuietSpell } from "../host/snapshot.ts";

export interface Quiet {
  autoClear: QuietSpell;
  autoHide: QuietSpell;
  /** The strip is on screen: captions run and it isn't hidden by hand. */
  shown: boolean;
  /** A status note is showing, which must not be hidden. */
  noted: boolean;
  /** The strip has hidden itself already. */
  asleep: boolean;
}

/**
 * How many ms of quiet each clock waits for, or null while it must not run.
 * Neither runs while a line is still being said or the reader is scrolled back.
 */
export function quietClocks(
  captions: CaptionState,
  { autoClear, autoHide, shown, noted, asleep }: Quiet,
): { clearAfter: number | null; hideAfter: number | null } {
  const quiet = shown && captions.position.kind === "live" && captions.lines.at(-1)?.final !== false;
  const after = (spell: QuietSpell, wanted: boolean) => (quiet && wanted && spell !== "off" ? Number(spell) * 1000 : null);
  return {
    clearAfter: after(autoClear, captionView(captions, 1).lines.length > 0),
    hideAfter: after(autoHide, !noted && !asleep),
  };
}
