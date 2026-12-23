import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import { useEffect, useState } from "react";
import { guarded } from "./guarded.ts";
import { type Action, oneOf, parseSnapshot, type Settings, type Snapshot } from "./snapshot.ts";

// Event and command names match src-tauri/src/lib.rs.
const SNAPSHOT_EVENT = "host:snapshot";
const STRIP_COMMAND_EVENT = "host:strip-command";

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
  return snapshot;
}

export const stripCommands = ["scrollBack", "returnToLive"] as const;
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
