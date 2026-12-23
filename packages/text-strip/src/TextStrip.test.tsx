import { expect, test } from "bun:test";
import { renderToStaticMarkup } from "react-dom/server";
import type { CaptionView } from "./captions.ts";
import { TextStrip } from "./TextStrip.tsx";

const line = { id: "1", text: "Meet me at nine.", translation: null, final: true };
const draw = (view: CaptionView, showTranslation = true) =>
  renderToStaticMarkup(
    <TextStrip view={view} showTranslation={showTranslation} textSize={23} translationLang="zh-Hant" returnHint="Down: return to live" />,
  );

test("a line still waiting for its translation shows a placeholder", () => {
  expect(draw({ kind: "live", lines: [line] })).toContain("…");
  expect(draw({ kind: "live", lines: [line] }, false)).not.toContain("zh-Hant");
});

test("scrolled back shows both counts and a text hint, never a button", () => {
  const html = draw({ kind: "scrolledBack", lines: [line], linesBack: 1, newBelow: 3 });
  expect(html).toContain("Scrolled back 1 line · 3 new below");
  expect(html).toContain("Down: return to live");
  expect(html).not.toContain("<button");
});
