/**
 * A see-through, always-on-top, click-through window for the caption strip.
 * Must work on macOS and Windows. Not implemented yet.
 */

export interface OverlayOptions {
  /** Height of the strip in logical pixels. */
  heightPx: number;
}

export interface Overlay {
  /** On: mouse clicks go to whatever is underneath. */
  setClickThrough(on: boolean): Promise<void>;
}

export async function openOverlay(_options: OverlayOptions): Promise<Overlay> {
  throw new Error("overlay-shell: openOverlay is not implemented yet");
}
