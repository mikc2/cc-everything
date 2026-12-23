import { expect, test } from "bun:test";
import { parseSnapshot, type Snapshot } from "./snapshot.ts";

// The shape `Snapshot` serialises to.
const good: Snapshot = {
  revision: 1,
  platform: "macos",
  settings: {
    translation: true,
    linesHeld: 3,
    textSize: 23,
    position: "bottom",
    background: 84,
    clickThrough: true,
    shortcuts: { toggleCaptions: "a", toggleStrip: "b", scrollBack: "c", returnLive: "d" },
    speechModel: "medium",
    translator: "opusMt",
    showLag: false,
  },
  session: { running: true, stripVisible: true, developerOpen: false, notice: null },
  shortcutErrors: { scrollBack: "taken" },
};

test("reads what the host sends", () => {
  expect(parseSnapshot(structuredClone(good))).toEqual(good);
});

test.each([
  null,
  "snapshot",
  { ...good, revision: "1" },
  { ...good, settings: { ...good.settings, position: "left" } },
  { ...good, session: { ...good.session, notice: 4 } },
])("refuses %p", (bad) => {
  expect(() => parseSnapshot(bad)).toThrow("unreadable");
});
