import type { HostLine } from "./snapshot.ts";

/**
 * Puts the lines said before the window was listening ahead of those that
 * arrive while it is still asking for them, so they stay in order.
 */
export function captionFeed(handle: (line: HostLine) => void) {
  let waiting: HostLine[] | null = [];
  return {
    live(line: HostLine): void {
      if (waiting) waiting.push(line);
      else handle(line);
    },
    earlier(lines: readonly HostLine[]): void {
      const held = waiting ?? [];
      waiting = null;
      [...lines, ...held].forEach(handle);
    },
  };
}
