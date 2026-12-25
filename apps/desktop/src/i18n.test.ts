import { expect, test } from "bun:test";
import i18n from "./i18n.ts";
import en from "./locales/en.json";
import zhHans from "./locales/zh-Hans.json";
import zhHant from "./locales/zh-Hant.json";

test("the scrolled-back heading counts one line and several", () => {
  const t = i18n.getFixedT("en");
  expect(t("strip.scrolledBack", { count: 1, newBelow: 3 })).toBe("Scrolled back 1 line · 3 new below");
  expect(t("strip.scrolledBack", { count: 2, newBelow: 0 })).toBe("Scrolled back 2 lines · 0 new below");
  // Cleared lines brought back are not above the ones last shown.
  expect(t("strip.scrolledBack", { count: 0, newBelow: 0 })).toBe("Last lines · 0 new below");
});

test("values with quotes and slashes are not escaped", () => {
  const t = i18n.getFixedT("en");
  expect(t("strip.problem", { problem: 'a/b "c"', stop: "S", start: "T" })).toStartWith('a/b "c" If this stays');
});

const placeholders = (text: string) => (text.match(/\{\{\w+\}\}/g) ?? []).sort();
const english: Record<string, string> = en;

// Chinese has one plural form, so it has no "_one" key.
test.each([
  ["zh-Hant", zhHant],
  ["zh-Hans", zhHans],
])("%s has the English file's keys and places for values", (_, file) => {
  const translated: Record<string, string> = file;
  const expected = Object.keys(english).filter((key) => !key.endsWith("_one"));
  expect(Object.keys(translated).sort()).toEqual(expected.sort());
  for (const key of expected) expect([key, placeholders(translated[key] ?? "")]).toEqual([key, placeholders(english[key] ?? "")]);
});

test("Chinese counts one line with its only plural form", () => {
  expect(i18n.getFixedT("zh-Hant")("strip.scrolledBack", { count: 1, newBelow: 3 })).toBe("往回 1 行 · 下方有 3 行新字幕");
  expect(i18n.getFixedT("zh-Hant")("strip.scrolledBack", { count: 0, newBelow: 3 })).toBe("最後幾行 · 下方有 3 行新字幕");
});
