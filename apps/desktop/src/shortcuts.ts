/** How accelerators are written, read from the keyboard, and where they clash. */

import type { TFunction } from "i18next";

/** In the order macOS writes them. */
const modifiers = [
  { token: "control", symbol: "⌃", word: "Control", name: "Ctrl" },
  { token: "alt", symbol: "⌥", word: "Option", name: "Alt" },
  { token: "shift", symbol: "⇧", word: "Shift", name: "Shift" },
  { token: "super", symbol: "⌘", word: "Command", name: "Win" },
] as const;

const arrows = { ArrowUp: "↑", ArrowDown: "↓", ArrowLeft: "←", ArrowRight: "→" } as const;

function isArrow(code: string): code is keyof typeof arrows {
  return Object.hasOwn(arrows, code);
}

/**
 * `symbols` is ⌥⌘C for menus and buttons; `words` is Option Command C for a
 * sentence, with `t` naming the arrow keys. The modifiers keep Apple's names.
 */
export function shortcutLabel(accelerator: string, platform: string, style: "symbols" | "words", t: TFunction): string {
  const parts = accelerator.split("+");
  const code = parts.at(-1) ?? "";
  const held = modifiers.filter((modifier) => parts.slice(0, -1).includes(modifier.token));
  const plain = code.replace(/^(Key|Digit)/, "");
  const word = isArrow(code) ? t(`key.${code}`) : plain;
  if (platform !== "macos") return [...held.map((m) => m.name), word].join("+");
  const key = isArrow(code) ? (style === "symbols" ? arrows[code] : word) : plain;
  if (style === "words") return [...held.map((m) => m.word), key].join(" ");
  return held.map((m) => m.symbol).join("") + key;
}

type Keys = Pick<KeyboardEvent, "code" | "ctrlKey" | "altKey" | "shiftKey" | "metaKey">;

/**
 * The accelerator for a key press, or null while only modifiers are down. Uses
 * `code`, the physical key, because Option changes the character typed.
 */
export function acceleratorFrom(event: Keys): string | null {
  if (/^(Control|Alt|Shift|Meta|OS)(Left|Right)?$|^(CapsLock|Fn)$/.test(event.code) || event.code === "") return null;
  const held = [event.ctrlKey && "control", event.altKey && "alt", event.shiftKey && "shift", event.metaKey && "super"];
  return [...held.filter((token) => token !== false), event.code].join("+");
}

/**
 * Shortcuts macOS or common apps already use. macOS lets them be registered, so
 * nothing but this list will mention it. What then happens to the other app's
 * shortcut hasn't been tested.
 */
export function clashWarning(accelerator: string, platform: string): "clash.hideOthers" | "clash.finderChrome" | null {
  if (platform !== "macos") return null;
  switch (accelerator) {
    case "alt+super+KeyH":
      return "clash.hideOthers";
    case "alt+super+KeyC":
      return "clash.finderChrome";
    default:
      return null;
  }
}
