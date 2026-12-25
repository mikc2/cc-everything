import { expect, test } from "bun:test";
import { captionsReducer, emptyCaptions, type CaptionEvent } from "@cc-everything/text-strip";
import { type Quiet, quietClocks } from "./quiet.ts";

const after = (...events: CaptionEvent[]) => events.reduce(captionsReducer, emptyCaptions);
const said: CaptionEvent = { kind: "final", id: "1", text: "Hello." };
const quiet: Quiet = { autoClear: "5", autoHide: "30", shown: true, noted: false, asleep: false };
const off = { clearAfter: null, hideAfter: null };

test("both clocks run once the newest line is finished", () => {
  expect(quietClocks(after(said), quiet)).toEqual({ clearAfter: 5000, hideAfter: 30000 });
});

test("each is off until chosen", () => {
  expect(quietClocks(after(said), { ...quiet, autoClear: "off" })).toEqual({ clearAfter: null, hideAfter: 30000 });
  expect(quietClocks(after(said), { ...quiet, autoHide: "off" })).toEqual({ clearAfter: 5000, hideAfter: null });
});

test("neither runs while the newest line is still growing", () => {
  expect(quietClocks(after(said, { kind: "partial", id: "2", text: "so" }), quiet)).toEqual(off);
});

test("neither runs while scrolled back, and both again on returning to live", () => {
  const back = after(said, { ...said, id: "2" }, { kind: "scrollBack", held: 1 });
  expect(quietClocks(back, quiet)).toEqual(off);
  expect(quietClocks(captionsReducer(back, { kind: "returnToLive" }), quiet)).toEqual({ clearAfter: 5000, hideAfter: 30000 });
});

test("neither runs while the strip is off screen", () => {
  expect(quietClocks(after(said), { ...quiet, shown: false })).toEqual(off);
});

test("there is nothing to clear before anything is said, or once it is cleared", () => {
  expect(quietClocks(emptyCaptions, quiet).clearAfter).toBeNull();
  expect(quietClocks(after(said, { kind: "clear" }), quiet)).toEqual({ clearAfter: null, hideAfter: 30000 });
});

test("a status note is never hidden, though old lines still clear", () => {
  expect(quietClocks(after(said), { ...quiet, noted: true })).toEqual({ clearAfter: 5000, hideAfter: null });
});

test("a sleeping strip has no hide clock to run", () => {
  expect(quietClocks(after(said), { ...quiet, asleep: true }).hideAfter).toBeNull();
});
