import { expect, test } from "bun:test";
import { renderToStaticMarkup } from "react-dom/server";
import type { CaptionView } from "./captions.ts";
import { TextStrip, type TextStripProps } from "./TextStrip.tsx";

const line = { id: "1", text: "Meet me at nine.", translation: null, translationLang: "zh-Hant", final: true };
const draw = (
  view: CaptionView,
  showTranslation = true,
  awaitTranslation = true,
  showLag = false,
  textAlign: TextStripProps["textAlign"] = "left",
) =>
  renderToStaticMarkup(
    <TextStrip
      view={view}
      showTranslation={showTranslation}
      awaitTranslation={awaitTranslation}
      textSize={23}
      textAlign={textAlign}
      scrolledBackHeading={({ linesBack, newBelow }) => `${linesBack} back, ${newBelow} new`}
      returnHint="Down: return to live"
      showLag={showLag}
    />,
  );

test("a line still waiting for its translation shows a placeholder", () => {
  expect(draw({ kind: "live", lines: [line] })).toContain("…");
  expect(draw({ kind: "live", lines: [line] }, false)).not.toContain("zh-Hant");
});

test("a line that will get no translation leaves no room for one", () => {
  expect(draw({ kind: "live", lines: [{ ...line, translation: "" }] })).not.toContain("zh-Hant");
  expect(draw({ kind: "live", lines: [line] }, true, false)).not.toContain("zh-Hant");
  // One that did arrive still shows when no more are coming.
  expect(draw({ kind: "live", lines: [{ ...line, translation: "九點見。" }] }, true, false)).toContain("九點見。");
});

test("lag is shown per finished line, and only when asked for", () => {
  const lines = [{ ...line, lag: 0.44 }, { id: "2", text: "so", translation: null, final: false, lag: 0.2 }];
  expect(draw({ kind: "live", lines }, true, true, true).match(/lag [\d.]+ s/g)).toEqual(["lag 0.4 s"]);
  expect(draw({ kind: "live", lines })).not.toContain("lag ");
});

test("scrolled back shows both counts and a text hint, never a button", () => {
  const html = draw({ kind: "scrolledBack", lines: [line], linesBack: 1, newBelow: 3 });
  expect(html).toContain("1 back, 3 new");
  expect(html).toContain("Down: return to live");
  expect(html).not.toContain("<button");
});

test("each line is marked with the language of its own translation", () => {
  const lines = [
    { ...line, translation: "九點見。" },
    { ...line, id: "2", translation: "9時に会おう。", translationLang: "ja" },
  ];
  expect(draw({ kind: "live", lines }).match(/lang="[^"]+"/g)).toEqual(['lang="zh-Hant"', 'lang="ja"']);
});

test.each(["left", "center", "right"] as const)("every caption row is aligned %s, and the header is not", (align) => {
  const lines = [
    { ...line, translation: "九點見。" },
    { ...line, id: "2" },
  ];
  const html = draw({ kind: "scrolledBack", lines, linesBack: 1, newBelow: 3 }, true, true, false, align);
  expect(html.match(/text-align:[a-z]+/g)).toEqual([`text-align:${align}`, `text-align:${align}`]);
});

test("the first line is marked with the language it was heard in, and older lines keep theirs", () => {
  const lines = [
    { ...line, lang: "en", translation: "九點見。" },
    { ...line, id: "2", text: "九時に会おう", lang: "ja", translation: "" },
  ];
  expect(draw({ kind: "live", lines }).match(/lang="[^"]+"/g)).toEqual(['lang="en"', 'lang="zh-Hant"', 'lang="ja"']);
});
