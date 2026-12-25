import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import { useEffect, useState } from "react";
import { showIn } from "../i18n.ts";
import { guarded } from "./guarded.ts";
import { captionFeed } from "./feed.ts";
import { type Action, type HostLine, oneOf, parseLine, parseLines, parseSnapshot, type Settings, type Snapshot } from "./snapshot.ts";

// Event and command names match src-tauri/src/lib.rs.
const SNAPSHOT_EVENT = "host:snapshot";
const STRIP_COMMAND_EVENT = "host:strip-command";
const CAPTION_EVENT = "host:caption";

/** `Change` in src-tauri/src/host.rs: one setting and its new value. */
export type Change =
  | { [K in Exclude<keyof Settings, "shortcuts">]: { kind: K; value: Settings[K] } }[Exclude<keyof Settings, "shortcuts">]
  | { kind: "shortcut"; value: { action: Action; accelerator: string } };

export function changeSetting(change: Change): void {
  send("change_setting", { change });
}

/** While recording, the host lets go of the global shortcuts. */
export function setRecording(recording: boolean): void {
  send("set_recording", { recording });
}

export function setStripHeight(height: number): void {
  send("set_strip_height", { height });
}

/** Asleep, the strip draws nothing, so the host lets clicks through it. */
export function setStripAsleep(asleep: boolean): void {
  send("set_strip_asleep", { asleep });
}

/** `Pane` in src-tauri/src/lib.rs: opens that part of System Settings. */
export function openSystemSettings(pane: "audioPermission" | "languagePack"): void {
  send("open_system_settings", { pane });
}

function send(command: string, args: Record<string, unknown>): void {
  invoke(command, args).catch((error: unknown) => report(command, error));
}

function report(what: string, error: unknown): void {
  // The webview console is the only log a window has.
  console.error(`[host] ${what} failed`, error);
}

/** The host's latest state; null until the first one arrives. */
export function useSnapshot(): Snapshot | null {
  const [snapshot, setSnapshot] = useState<Snapshot | null>(null);
  useEffect(() => {
    let mounted = true;
    const accept = (payload: unknown) => {
      if (!mounted) return;
      const next = parseSnapshot(payload);
      setSnapshot((current) => (current !== null && current.revision >= next.revision ? current : next));
    };
    // Listen first, then ask, so no change falls between the two.
    const unlisten = listen<unknown>(
      SNAPSHOT_EVENT,
      guarded("snapshot", (event) => accept(event.payload), report),
    );
    unlisten
      .then(() => invoke<unknown>("get_snapshot"))
      .then(accept)
      .catch((error: unknown) => report("get_snapshot", error));
    return () => {
      mounted = false;
      unlisten.then((stop) => stop()).catch((error: unknown) => report("unlisten", error));
    };
  }, []);
  const language = snapshot?.uiLanguage;
  useEffect(() => {
    if (language) showIn(language);
  }, [language]);
  return snapshot;
}

/** Every caption line and each change to it. `handler` must keep its identity between renders. */
export function useCaptionLines(handler: (line: HostLine) => void): void {
  useEffect(() => {
    let mounted = true;
    const feed = captionFeed((line) => {
      if (mounted) handler(line);
    });
    // Listen first, then ask, so no line falls between the two.
    const unlisten = listen<unknown>(
      CAPTION_EVENT,
      guarded("caption", (event) => feed.live(parseLine(event.payload)), report),
    );
    unlisten
      .then(() => invoke<unknown>("get_captions"))
      .then((lines) => feed.earlier(parseLines(lines)))
      .catch((error: unknown) => {
        report("get_captions", error);
        feed.earlier([]);
      });
    return () => {
      mounted = false;
      unlisten.then((stop) => stop()).catch((error: unknown) => report("unlisten", error));
    };
  }, [handler]);
}

export const stripCommands = ["scrollBack", "returnToLive", "wake"] as const;
export type StripCommand = (typeof stripCommands)[number];

/** `handler` must keep its identity between renders. */
export function useStripCommands(handler: (command: StripCommand) => void): void {
  useEffect(() => {
    const unlisten = listen<unknown>(
      STRIP_COMMAND_EVENT,
      guarded("strip command", (event) => handler(oneOf(stripCommands, event.payload, "strip command")), report),
    );
    return () => {
      unlisten.then((stop) => stop()).catch((error: unknown) => report("unlisten", error));
    };
  }, [handler]);
}
