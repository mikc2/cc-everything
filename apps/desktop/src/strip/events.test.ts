import { captionsReducer, emptyCaptions, type CaptionEvent } from "@cc-everything/text-strip";
import { expect, test } from "bun:test";
import { commandEvent, lineEvents, offScreenEvents } from "./events.ts";

const lines: CaptionEvent[] = ["1", "2", "3", "4", "5"].map((id) => ({ kind: "final", id, text: id }));
const scrolled = [...lines, commandEvent("scrollBack", 3)].reduce(captionsReducer, emptyCaptions);

test("the commands scroll back and return", () => {
  expect(scrolled.position.kind).toBe("scrolledBack");
  expect(captionsReducer(scrolled, commandEvent("returnToLive", 3)).position.kind).toBe("live");
});

test.each([
  { running: false, stripVisible: true },
  { running: true, stripVisible: false },
])("hiding or stopping returns to live: %o", (session) => {
  expect(offScreenEvents(session).reduce(captionsReducer, scrolled).position.kind).toBe("live");
});

test("a strip on screen stays where the reader left it", () => {
  expect(offScreenEvents({ running: true, stripVisible: true })).toEqual([]);
});

const said = { id: "1-1", text: "Hello.", translation: null, translationLang: "zh-Hant", final: false, lag: 0.3 } as const;

test("a host line grows, ends and gets its translation", () => {
  const state = [said, { ...said, final: true }, { ...said, final: true, translation: "哈囉。" }]
    .flatMap(lineEvents)
    .reduce(captionsReducer, emptyCaptions);
  expect(state.lines).toEqual([{ id: "1-1", text: "Hello.", translation: "哈囉。", translationLang: "zh-Hant", final: true, lag: 0.3 }]);
});

test("an older copy of a line cannot undo a newer one", () => {
  const state = [{ ...said, final: true, translation: "哈囉。" }, said, { ...said, final: true }]
    .flatMap(lineEvents)
    .reduce(captionsReducer, emptyCaptions);
  expect(state.lines[0]).toMatchObject({ final: true, translation: "哈囉。" });
});

test("a line that ends with no words is taken off the strip", () => {
  const state = [said, { ...said, text: "", final: true }].flatMap(lineEvents).reduce(captionsReducer, emptyCaptions);
  expect(state.lines).toEqual([]);
});
