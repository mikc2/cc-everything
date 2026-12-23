/**
 * Speech to text, offline. Not implemented yet.
 * Open: where audio capture and the model run.
 */

export interface Caption {
  /** Stays the same while the engine revises one line. */
  id: string;
  text: string;
  /** True once the text will not change again. */
  final: boolean;
}

export interface CaptionOptions {
  language: "en";
}

export interface CaptionSession {
  stop(): Promise<void>;
}

export async function startCaptions(
  _options: CaptionOptions,
  _onCaption: (caption: Caption) => void,
): Promise<CaptionSession> {
  throw new Error("speech: startCaptions is not implemented yet");
}
