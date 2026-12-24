import { useEffect, useState } from "react";
import { useTranslation } from "react-i18next";
import { changeSetting, setRecording } from "../host/client.ts";
import { type Action, actions, type Snapshot } from "../host/snapshot.ts";
import { acceleratorFrom, clashWarning, shortcutLabel } from "../shortcuts.ts";
import { Group } from "./controls.tsx";

export function ShortcutRows({ snapshot }: { snapshot: Snapshot }) {
  const [recording, setAction] = useState<Action | null>(null);
  const { t } = useTranslation();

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
    <Group title={t("settings.shortcuts")}>
      {actions.map((action) => {
        const accelerator = settings.shortcuts[action];
        const error = shortcutErrors[action];
        const warning = clashWarning(accelerator, platform);
        return (
          <div className="shortcut" key={action}>
            <div className="row">
              <span>{t(`action.${action}`)}</span>
              <button type="button" onClick={() => setAction(recording === action ? null : action)}>
                {recording === action ? t("settings.recording") : shortcutLabel(accelerator, platform, "symbols", t)}
              </button>
            </div>
            {error !== undefined && (
              <p className="error" role="alert">
                {error}
              </p>
            )}
            {warning !== null && <p className="warning">{t(warning)}</p>}
          </div>
        );
      })}
    </Group>
  );
}
