/** Lines that appear, hold and fade. Not implemented yet. */

import type { ReactNode } from "react";

export interface TextLine {
  id: string;
  text: string;
}

export interface TextStripProps {
  /** Oldest first. */
  lines: readonly TextLine[];
}

export function TextStrip(_props: TextStripProps): ReactNode {
  throw new Error("text-strip: TextStrip is not implemented yet");
}
