/** How accelerators are written, read from the keyboard, and where they clash. */

/** In the order macOS writes them. */
const modifiers = [
  { token: "control", symbol: "⌃", word: "Control", name: "Ctrl" },
  { token: "alt", symbol: "⌥", word: "Option", name: "Alt" },
  { token: "shift", symbol: "⇧", word: "Shift", name: "Shift" },
  { token: "super", symbol: "⌘", word: "Command", name: "Win" },
] as const;

const arrows: Record<string, { symbol: string; word: string }> = {
  ArrowUp: { symbol: "↑", word: "Up" },
  ArrowDown: { symbol: "↓", word: "Down" },
  ArrowLeft: { symbol: "←", word: "Left" },
  ArrowRight: { symbol: "→", word: "Right" },
};

/** `symbols` is ⌥⌘C for menus and buttons; `words` is Option Command C for a sentence. */
export function shortcutLabel(accelerator: string, platform: string, style: "symbols" | "words"): string {
  const parts = accelerator.split("+");
  const code = parts.at(-1) ?? "";
  const held = modifiers.filter((modifier) => parts.slice(0, -1).includes(modifier.token));
  const arrow = arrows[code];
  const key = arrow ? arrow[style === "symbols" ? "symbol" : "word"] : code.replace(/^(Key|Digit)/, "");
  if (platform !== "macos") return [...held.map((m) => m.name), arrow?.word ?? key].join("+");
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
export function clashWarning(accelerator: string, platform: string): string | null {
  if (platform !== "macos") return null;
  switch (accelerator) {
    case "alt+super+KeyH":
      return "macOS uses this for “Hide Others”, which may stop working while CC Everything is running.";
    case "alt+super+KeyC":
      return "Finder and Chrome also use this, and theirs may stop working while CC Everything is running.";
    default:
      return null;
  }
}
