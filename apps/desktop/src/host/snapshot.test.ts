import { expect, test } from "bun:test";
import { parseLine, parseLines, parseSnapshot, type Snapshot } from "./snapshot.ts";

// The shape `Snapshot` serialises to.
const good: Snapshot = {
  revision: 1,
  platform: "macos",
  settings: {
    translation: true,
    linesHeld: 3,
    textSize: 23,
    textAlign: "left",
    captionStyle: "lines",
    autoClear: "off",
    autoHide: "30",
    position: "bottom",
    background: 84,
    clickThrough: true,
    shortcuts: { toggleCaptions: "a", toggleStrip: "b", scrollBack: "c", returnLive: "d" },
    speechModel: "medium",
    showLag: false,
    appLanguage: "system",
    nativeLanguage: "zh-Hant",
    spokenLanguage: "en",
  },
  session: { running: true, stripVisible: true, developerOpen: false, notice: null },
  captions: { phase: "listening", silent: false, translator: null, problem: null },
  shortcutErrors: { scrollBack: "taken" },
  uiLanguage: "en",
};

test("reads what the host sends", () => {
  expect(parseSnapshot(structuredClone(good))).toEqual(good);
});

test.each([
  null,
  "snapshot",
  { ...good, revision: "1" },
  { ...good, uiLanguage: "fr" },
  { ...good, settings: { ...good.settings, position: "left" } },
  { ...good, settings: { ...good.settings, textAlign: "justify" } },
  { ...good, session: { ...good.session, notice: 4 } },
  { ...good, captions: { ...good.captions, phase: "hearing" } },
  { ...good, captions: { ...good.captions, translator: "opus" } },
  { ...good, settings: { ...good.settings, spokenLanguage: "ko" } },
  { ...good, settings: { ...good.settings, autoClear: 5 } },
  { ...good, settings: { ...good.settings, autoHide: "7" } },
])("refuses %p", (bad) => {
  expect(() => parseSnapshot(bad)).toThrow("unreadable");
});

const line = { id: "1-2", text: "Hello.", lang: "en", translation: null, translationLang: "zh-Hant", final: true, lag: 0.4 } as const;

test("reads the host's caption lines", () => {
  expect(parseLines([line, { ...line, translation: "哈囉。" }])).toEqual([line, { ...line, translation: "哈囉。" }]);
});

test.each([null, { ...line, id: 7 }, { ...line, final: "yes" }, { ...line, translation: undefined }, { ...line, lang: "ko" }])(
  "refuses the line %p",
  (bad) => {
    expect(() => parseLine(bad)).toThrow("unreadable");
  },
);
