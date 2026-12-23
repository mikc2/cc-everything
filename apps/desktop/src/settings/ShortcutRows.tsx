import { useEffect, useState } from "react";
import { changeSetting, setRecording } from "../host/client.ts";
import { type Action, actions, type Snapshot } from "../host/snapshot.ts";
import { acceleratorFrom, clashWarning, shortcutLabel } from "../shortcuts.ts";
import { Group } from "./controls.tsx";

const labels: Record<Action, string> = {
  toggleCaptions: "Start or stop captions",
  toggleStrip: "Show or hide the strip",
  scrollBack: "Scroll back",
  returnLive: "Return to live",
};

export function ShortcutRows({ snapshot }: { snapshot: Snapshot }) {
  const [recording, setAction] = useState<Action | null>(null);

  useEffect(() => {
    if (recording === null) return;
    setRecording(true);
    const stop = () => setAction(null);
    // On the window, not the button: WebKit doesn't focus a clicked button.
    const onKey = (event: KeyboardEvent) => {
      event.preventDefault();
      if (event.code === "Escape") return stop();
      const accelerator = acceleratorFrom(event);
      if (accelerator === null) return;
      // The host takes the other shortcuts back as part of this change.
      changeSetting({ kind: "shortcut", value: { action: recording, accelerator } });
      stop();
    };
    const onBlur = () => stop();
    window.addEventListener("keydown", onKey);
    window.addEventListener("blur", onBlur);
    return () => {
      window.removeEventListener("keydown", onKey);
      window.removeEventListener("blur", onBlur);
      setRecording(false);
    };
  }, [recording]);

  const { platform, settings, shortcutErrors } = snapshot;
  return (
    <Group title="Shortcuts">
      {actions.map((action) => {
        const accelerator = settings.shortcuts[action];
        const error = shortcutErrors[action];
        const warning = clashWarning(accelerator, platform);
        return (
          <div className="shortcut" key={action}>
            <div className="row">
              <span>{labels[action]}</span>
              <button type="button" onClick={() => setAction(recording === action ? null : action)}>
                {recording === action ? "Press keys, or Esc" : shortcutLabel(accelerator, platform, "symbols")}
              </button>
            </div>
            {error !== undefined && (
              <p className="error" role="alert">
                {error}
              </p>
            )}
            {warning !== null && <p className="warning">{warning}</p>}
          </div>
        );
      })}
    </Group>
  );
}
