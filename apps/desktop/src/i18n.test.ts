import { expect, test } from "bun:test";
import i18n from "./i18n.ts";

test("the scrolled-back heading counts one line and several", () => {
  const t = i18n.getFixedT("en");
  expect(t("strip.scrolledBack", { count: 1, newBelow: 3 })).toBe("Scrolled back 1 line · 3 new below");
  expect(t("strip.scrolledBack", { count: 2, newBelow: 0 })).toBe("Scrolled back 2 lines · 0 new below");
});

test("values with quotes and slashes are not escaped", () => {
  const t = i18n.getFixedT("en");
  expect(t("strip.problem", { problem: 'a/b "c"', stop: "S", start: "T" })).toStartWith('a/b "c" If this stays');
});
