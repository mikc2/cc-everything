import { describe, expect, test } from "bun:test";
import { captionsReducer, captionView, emptyCaptions, HISTORY_LIMIT, type CaptionEvent, type CaptionState } from "./captions.ts";

const run = (events: CaptionEvent[], from: CaptionState = emptyCaptions) => events.reduce(captionsReducer, from);
const finals = (first: number, last: number): CaptionEvent[] =>
  Array.from({ length: last - first + 1 }, (_, i) => ({ kind: "final", id: `${first + i}`, text: `line ${first + i}` }));
const back = (times: number, held = 3): CaptionEvent[] => Array.from({ length: times }, () => ({ kind: "scrollBack", held }));
const shown = (state: CaptionState, held = 3) => captionView(state, held).lines.map((line) => line.id);

describe("live view", () => {
  test("holds the last N lines, the newest still growing", () => {
    const state = run([...finals(1, 4), { kind: "partial", id: "5", text: "so" }, { kind: "partial", id: "5", text: "so you" }]);
    expect(shown(state)).toEqual(["3", "4", "5"]);
    expect(state.lines.at(-1)).toMatchObject({ text: "so you", final: false });
  });

  test("shows as many lines as N asks for", () => {
    const state = run(finals(1, 8));
    expect(shown(state, 2)).toEqual(["7", "8"]);
    expect(shown(state, 6)).toEqual(["3", "4", "5", "6", "7", "8"]);
  });

  test("a late partial does not rewrite a final line", () => {
    const state = run([{ kind: "final", id: "1", text: "done" }, { kind: "partial", id: "1", text: "do" }]);
    expect(state.lines).toEqual([{ id: "1", text: "done", final: true, translation: null }]);
  });
});

describe("a line with no words", () => {
  test("is removed", () => {
    const state = run([...finals(1, 2), { kind: "partial", id: "3", text: "um" }, { kind: "remove", id: "3" }]);
    expect(shown(state)).toEqual(["1", "2"]);
    expect(captionsReducer(state, { kind: "remove", id: "9" })).toBe(state);
  });

  test("leaves a scrolled-back view on the line above", () => {
    // Line 6 was at the bottom when the reader left live, and line 4 is now.
    const scrolled = run([...finals(1, 6), ...back(2)]);
    expect(shown(run([{ kind: "remove", id: "6" }], scrolled))).toEqual(["2", "3", "4"]);
    expect(captionView(run([{ kind: "remove", id: "6" }], scrolled), 3)).toMatchObject({ linesBack: 1, newBelow: 0 });
    expect(shown(run([{ kind: "remove", id: "4" }], scrolled))).toEqual(["1", "2", "3"]);
  });
});

describe("a line still being said, shown on top of the held ones", () => {
  const growing = run([...finals(1, 6), { kind: "partial", id: "7", text: "so" }]);
  const ids = (state: CaptionState) => captionView(state, 4, true).lines.map((line) => line.id);

  test("takes none of their places", () => {
    expect(ids(growing)).toEqual(["3", "4", "5", "6", "7"]);
    expect(ids(run(finals(1, 6)))).toEqual(["3", "4", "5", "6"]);
  });

  test("is not counted once scrolled back", () => {
    expect(ids(run(back(1, 4), growing))).toEqual(["3", "4", "5", "6"]);
    expect(ids(run(back(2, 4), growing))).toEqual(["2", "3", "4", "5"]);
  });
});

describe("late translation", () => {
  test("lands on its own line, after newer lines have arrived", () => {
    const state = run([...finals(1, 3), { kind: "translation", id: "1", text: "一" }]);
    expect(state.lines.map((line) => line.translation)).toEqual(["一", null, null]);
  });

  test("appears in a scrolled-back view without moving it", () => {
    const state = run([...finals(1, 6), ...back(2), { kind: "translation", id: "4", text: "四" }]);
    expect(shown(state)).toEqual(["2", "3", "4"]);
    expect(captionView(state, 3).lines.at(-1)?.translation).toBe("四");
  });

  test("for an unknown line is ignored", () => {
    const state = run(finals(1, 2));
    expect(captionsReducer(state, { kind: "translation", id: "9", text: "九" })).toBe(state);
  });
});

describe("scroll-back", () => {
  test("keeps the same lines while new ones arrive", () => {
    const scrolled = run([...finals(1, 6), ...back(2)]);
    const later = run(finals(7, 9), scrolled);
    expect(shown(scrolled)).toEqual(["2", "3", "4"]);
    expect(shown(later)).toEqual(["2", "3", "4"]);
    expect(captionView(later, 3)).toMatchObject({ kind: "scrolledBack", linesBack: 2, newBelow: 3 });
  });

  test("each press moves one line, counted from where live was left", () => {
    const state = run([...finals(1, 6), ...back(1), ...finals(7, 7), ...back(1)]);
    expect(shown(state)).toEqual(["2", "3", "4"]);
    expect(captionView(state, 3)).toMatchObject({ linesBack: 2, newBelow: 1 });
  });

  test("stops with the oldest N lines on screen", () => {
    const state = run([...finals(1, 5), ...back(10)]);
    expect(shown(state)).toEqual(["1", "2", "3"]);
    expect(captionView(state, 3)).toMatchObject({ linesBack: 2 });
  });

  test.each([0, 1, 2, 3])("does nothing with %i lines and N of 3", (size) => {
    const state = run(finals(1, size));
    expect(captionsReducer(state, { kind: "scrollBack", held: 3 }).position).toEqual({ kind: "live" });
    expect(shown(state)).toHaveLength(size);
  });

  test("return to live shows the newest lines again", () => {
    const state = run([...finals(1, 6), ...back(2), ...finals(7, 7), { kind: "returnToLive" }]);
    expect(captionView(state, 3).kind).toBe("live");
    expect(shown(state)).toEqual(["5", "6", "7"]);
  });
});

describe("changing N while scrolled back", () => {
  const scrolled = run([...finals(1, 10), ...back(5)]);

  test("keeps the bottom line where it was", () => {
    expect(shown(scrolled, 3)).toEqual(["3", "4", "5"]);
    expect(shown(scrolled, 2)).toEqual(["4", "5"]);
    expect(shown(scrolled, 5)).toEqual(["1", "2", "3", "4", "5"]);
  });

  test("shows fewer than N near the start, never lines from below", () => {
    const more = run(finals(11, 20), scrolled);
    expect(shown(more, 6)).toEqual(["1", "2", "3", "4", "5"]);
    expect(captionView(more, 6)).toMatchObject({ linesBack: 5, newBelow: 10 });
  });

  test("pressing again with a part-filled view does not move it", () => {
    const state = run(back(1, 6), scrolled);
    expect(state).toBe(scrolled);
    expect(shown(state, 3)).toEqual(["3", "4", "5"]);
  });
});

describe("past the history limit", () => {
  const scrolled = run([...finals(1, 5), ...back(1)]);
  const later = run(finals(6, HISTORY_LIMIT + 10), scrolled);

  test("a scrolled-back view and its counts do not drift", () => {
    expect(shown(later)).toEqual(["2", "3", "4"]);
    expect(captionView(later, 3)).toMatchObject({ linesBack: 1, newBelow: HISTORY_LIMIT + 5 });
  });

  test("history is trimmed on returning to live", () => {
    const live = run([{ kind: "returnToLive" }], later);
    expect(live.lines).toHaveLength(HISTORY_LIMIT);
    expect(live.lines[0]?.id).toBe("11");
    expect(shown(live).at(-1)).toBe(`${HISTORY_LIMIT + 10}`);
  });

  test.each(["partial", "final"] as const)("a late %s for a trimmed line is not added as new", (kind) => {
    const full = run(finals(1, HISTORY_LIMIT + 1));
    expect(full.lines).toHaveLength(HISTORY_LIMIT);
    expect(captionsReducer(full, { kind, id: "1", text: "late" })).toBe(full);
  });
});

describe("after a clear", () => {
  const clear: CaptionEvent = { kind: "clear" };
  const cleared = run([...finals(1, 6), clear]);

  test("the live view is empty and history is kept", () => {
    expect(shown(cleared)).toEqual([]);
    expect(cleared.lines).toHaveLength(6);
  });

  test("new speech starts fresh, without the old lines", () => {
    expect(shown(run(finals(7, 8), cleared))).toEqual(["7", "8"]);
  });

  test("a late translation does not bring the old lines back", () => {
    expect(shown(run([{ kind: "translation", id: "6", text: "六" }], cleared))).toEqual([]);
  });

  test("the first press brings back the last lines and the next one scrolls", () => {
    const first = run(back(1), cleared);
    expect(shown(first)).toEqual(["4", "5", "6"]);
    expect(captionView(first, 3)).toMatchObject({ kind: "scrolledBack", linesBack: 0, newBelow: 0 });
    expect(shown(run(back(1), first))).toEqual(["3", "4", "5"]);
  });

  test("the first press works with fewer lines than are held", () => {
    const short = run([...finals(1, 2), clear]);
    expect(shown(run(back(1), short))).toEqual(["1", "2"]);
    expect(shown(run(back(2), short))).toEqual(["1", "2"]);
  });

  test("the first press also brings them back above newer speech", () => {
    const newer = run(finals(7, 7), cleared);
    expect(shown(run(back(1), newer))).toEqual(["5", "6", "7"]);
  });

  test("once newer lines fill the view a press scrolls as usual", () => {
    const filled = run(finals(7, 9), cleared);
    expect(shown(run(back(1), filled))).toEqual(["6", "7", "8"]);
  });

  test("returning to live leaves them cleared", () => {
    expect(shown(run([...back(1), { kind: "returnToLive" }], cleared))).toEqual([]);
  });

  test("a line still being said is not cleared", () => {
    const growing = run([...finals(1, 2), { kind: "partial", id: "3", text: "so" }]);
    expect(captionsReducer(growing, clear)).toBe(growing);
  });

  test("a scrolled-back reader is not cleared", () => {
    const scrolled = run([...finals(1, 6), ...back(1)]);
    expect(captionsReducer(scrolled, clear)).toBe(scrolled);
  });

  test("removing the marked line moves the mark to the line above", () => {
    const state = run([{ kind: "remove", id: "6" }], cleared);
    expect(state.clearedId).toBe("5");
    expect(shown(state)).toEqual([]);
  });

  test("removing the only cleared line leaves newer lines showing", () => {
    const state = run([...finals(1, 1), clear, ...finals(2, 3), { kind: "remove", id: "1" }]);
    expect(state.clearedId).toBeNull();
    expect(shown(state)).toEqual(["2", "3"]);
  });

  test("trimming the marked line leaves newer lines showing", () => {
    const state = run([...finals(1, 1), clear, ...finals(2, HISTORY_LIMIT + 1)]);
    expect(state.lines[0]?.id).toBe("2");
    expect(shown(state, 2)).toEqual([`${HISTORY_LIMIT}`, `${HISTORY_LIMIT + 1}`]);
  });

  test("short pieces start fresh too, with the growing one on top", () => {
    const growing = run([{ kind: "partial", id: "7", text: "so" }], cleared);
    expect(captionView(growing, 4, true).lines.map((line) => line.id)).toEqual(["7"]);
    expect(captionView(run(back(1, 4), growing), 4, true).lines.map((line) => line.id)).toEqual(["4", "5", "6", "7"]);
  });
});
