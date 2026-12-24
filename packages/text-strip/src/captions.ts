/**
 * Caption history and scroll-back. Pure: no React, no timers, no host.
 *
 * Scroll-back is anchored to the ID of the bottom line on screen, so lines that
 * arrive afterwards change the counters but never the lines shown. History is
 * not trimmed while scrolled back, so the anchor can't be lost.
 */

export interface CaptionLine {
  id: string;
  text: string;
  /** The language tag of `text`, so that it is drawn with that language's glyphs. */
  lang?: string;
  /** Null until the translator delivers it, which can be after the line is final. */
  translation: string | null;
  /** The language tag of `translation`. Lines from before a change of language keep theirs. */
  translationLang?: string;
  /** True once the text will not change again. */
  final: boolean;
  /** Seconds from hearing the end of the text to having it, if the source says. */
  lag?: number;
}

type Position =
  | { kind: "live" }
  /** `liveEdgeId` is the line that was at the bottom when the reader left live. */
  | { kind: "scrolledBack"; anchorId: string; liveEdgeId: string };

export interface CaptionState {
  /** Oldest first. */
  lines: readonly CaptionLine[];
  position: Position;
  /** IDs of lines recently dropped from history, so a late event can't revive one. */
  trimmed: readonly string[];
}

export type CaptionEvent =
  | { kind: "partial"; id: string; text: string; lang?: string; lag?: number }
  | { kind: "final"; id: string; text: string; lang?: string; lag?: number }
  /** Empty text means there will be no translation. */
  | { kind: "translation"; id: string; text: string; lang?: string }
  /** A line that turned out to have no words. */
  | { kind: "remove"; id: string }
  | { kind: "scrollBack"; held: number }
  | { kind: "returnToLive" };

export type CaptionView =
  | { kind: "live"; lines: readonly CaptionLine[] }
  | { kind: "scrolledBack"; lines: readonly CaptionLine[]; linesBack: number; newBelow: number };

export const HISTORY_LIMIT = 500;

export const emptyCaptions: CaptionState = { lines: [], position: { kind: "live" }, trimmed: [] };

export function captionsReducer(state: CaptionState, event: CaptionEvent): CaptionState {
  switch (event.kind) {
    case "partial":
    case "final":
      return writeText(state, event);
    case "remove":
      return remove(state, event.id);
    case "translation": {
      const index = state.lines.findIndex((line) => line.id === event.id);
      if (index < 0) return state;
      return { ...state, lines: state.lines.map((line, i) => (i === index ? { ...line, translation: event.text, translationLang: event.lang } : line)) };
    }
    case "scrollBack":
      return scrollBack(state, event.held);
    case "returnToLive":
      return trim({ ...state, position: { kind: "live" } });
    default: {
      const _exhaustive: never = event;
      return _exhaustive;
    }
  }
}

/**
 * The `held` lines to draw now. With `growingExtra`, a line still being said is
 * shown in the live view on top of them, rather than take one of their places.
 */
export function captionView(state: CaptionState, held: number, growingExtra = false): CaptionView {
  const { lines, position } = state;
  if (position.kind === "live") {
    const shown = growingExtra && lines.at(-1)?.final === false ? held + 1 : held;
    return { kind: "live", lines: lines.slice(Math.max(0, lines.length - shown)) };
  }

  // Fewer than `held` lines show near the start of history, rather than let newer ones in.
  const bottom = indexOfLine(lines, position.anchorId);
  const liveEdge = indexOfLine(lines, position.liveEdgeId);
  return {
    kind: "scrolledBack",
    lines: lines.slice(Math.max(0, bottom - held + 1), bottom + 1),
    linesBack: liveEdge - bottom,
    newBelow: lines.length - 1 - liveEdge,
  };
}

function writeText(state: CaptionState, { kind, id, text, lang, lag }: Extract<CaptionEvent, { kind: "partial" | "final" }>): CaptionState {
  const index = state.lines.findIndex((line) => line.id === id);
  const final = kind === "final";
  const said = { text, final, ...(lang === undefined ? {} : { lang }), ...(lag === undefined ? {} : { lag }) };
  if (index < 0) {
    if (state.trimmed.includes(id)) return state;
    return trim({ ...state, lines: [...state.lines, { id, ...said, translation: null }] });
  }
  // A late partial must not rewrite a finished line.
  if (state.lines[index]?.final && !final) return state;
  return { ...state, lines: state.lines.map((line, i) => (i === index ? { ...line, ...said } : line)) };
}

/** Drops a line. A scrolled-back view that was holding on to it holds the line above instead. */
function remove(state: CaptionState, id: string): CaptionState {
  const index = indexOfLine(state.lines, id);
  if (index < 0) return state;
  const lines = state.lines.filter((line) => line.id !== id);
  const { position } = state;
  if (position.kind === "live") return { ...state, lines };
  const near = lines[Math.max(0, index - 1)]?.id;
  const anchorId = position.anchorId === id ? near : position.anchorId;
  const liveEdgeId = position.liveEdgeId === id ? near : position.liveEdgeId;
  if (anchorId === undefined || liveEdgeId === undefined) return { ...state, lines, position: { kind: "live" } };
  return { ...state, lines, position: { kind: "scrolledBack", anchorId, liveEdgeId } };
}

/** Holds history to its limit, unless the reader is scrolled back in it. */
function trim(state: CaptionState): CaptionState {
  const excess = state.lines.length - HISTORY_LIMIT;
  if (state.position.kind !== "live" || excess <= 0) return state;
  const dropped = state.lines.slice(0, excess).map((line) => line.id);
  return { ...state, lines: state.lines.slice(excess), trimmed: [...state.trimmed, ...dropped].slice(-HISTORY_LIMIT) };
}

/** Only for the IDs held in `position`, whose lines are never trimmed. */
function indexOfLine(lines: readonly CaptionLine[], id: string): number {
  return lines.findIndex((line) => line.id === id);
}

function scrollBack(state: CaptionState, held: number): CaptionState {
  const { lines, position } = state;
  const bottom = position.kind === "live" ? lines.length - 1 : indexOfLine(lines, position.anchorId);
  const above = lines[bottom - 1];
  // Nothing older to bring into view.
  if (above === undefined || bottom - 1 < held - 1) return state;
  const liveEdgeId = position.kind === "live" ? lines[lines.length - 1]?.id : position.liveEdgeId;
  if (liveEdgeId === undefined) return state;
  return { ...state, position: { kind: "scrolledBack", anchorId: above.id, liveEdgeId } };
}
