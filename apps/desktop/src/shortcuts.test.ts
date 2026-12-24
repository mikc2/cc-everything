import { describe, expect, test } from "bun:test";
import i18n from "./i18n.ts";
import { acceleratorFrom, clashWarning, shortcutLabel } from "./shortcuts.ts";

const press = (code: string, held: Partial<Record<"ctrlKey" | "altKey" | "shiftKey" | "metaKey", boolean>> = {}) =>
  acceleratorFrom({ code, ctrlKey: false, altKey: false, shiftKey: false, metaKey: false, ...held });

const t = i18n.getFixedT("en");

test("labels follow the platform", () => {
  expect(shortcutLabel("alt+super+KeyC", "macos", "symbols", t)).toBe("⌥⌘C");
  expect(shortcutLabel("alt+super+ArrowDown", "macos", "words", t)).toBe("Option Command Down");
  expect(shortcutLabel("control+alt+ArrowUp", "windows", "symbols", t)).toBe("Ctrl+Alt+Up");
});

describe("recording", () => {
  test("uses the physical key, in the host's spelling", () => {
    expect(press("KeyH", { metaKey: true, altKey: true })).toBe("alt+super+KeyH");
  });

  test("waits while only modifiers are down", () => {
    expect(press("MetaLeft", { metaKey: true })).toBeNull();
    expect(press("AltRight", { altKey: true })).toBeNull();
  });
});

test("the two defaults that clash on macOS are called out", () => {
  expect(clashWarning("alt+super+KeyH", "macos")).toBe("clash.hideOthers");
  expect(clashWarning("alt+super+KeyC", "macos")).toBe("clash.finderChrome");
  expect(clashWarning("alt+super+ArrowUp", "macos")).toBeNull();
  expect(clashWarning("alt+super+KeyH", "windows")).toBeNull();
});
