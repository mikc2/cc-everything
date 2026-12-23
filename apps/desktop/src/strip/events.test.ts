import { captionsReducer, emptyCaptions, type CaptionEvent } from "@cc-everything/text-strip";
import { expect, test } from "bun:test";
import { commandEvent, offScreenEvents } from "./events.ts";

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
