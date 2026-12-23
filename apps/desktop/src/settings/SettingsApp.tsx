import { changeSetting, useSnapshot } from "../host/client.ts";
import { positions, speechModels, translators } from "../host/snapshot.ts";
import { CheckRow, Group, RadioGroup, RangeRow, SelectRow } from "./controls.tsx";
import { ShortcutRows } from "./ShortcutRows.tsx";

const lineCounts = ["2", "3", "4", "5", "6"].map((count) => ({ value: count, label: count }));
const positionLabels = { bottom: "Bottom", top: "Top" };
const speechLabels = {
  tiny: { label: "Moonshine tiny", note: "fastest" },
  small: { label: "Moonshine small", note: "balanced" },
  medium: { label: "Moonshine medium", note: "default" },
};
const translatorLabels = {
  opusMt: { label: "Opus-MT", note: "Mac and Windows" },
  apple: { label: "Apple Translation", note: "Mac only" },
};

export default function SettingsApp() {
  const snapshot = useSnapshot();
  if (!snapshot) return null;
  const { settings, session } = snapshot;

  return (
    <main className="settings">
      {session.notice !== null && (
        <p className="error" role="alert">
          {session.notice}
        </p>
      )}
      <Group title="Captions">
        <CheckRow
          label="Show Traditional Chinese"
          checked={settings.translation}
          onChange={(value) => changeSetting({ kind: "translation", value })}
        />
        <SelectRow
          label="Lines on screen"
          value={String(settings.linesHeld)}
          options={lineCounts}
          onChange={(value) => changeSetting({ kind: "linesHeld", value: Number(value) })}
        />
        <RangeRow
          label="Text size"
          value={settings.textSize}
          min={16}
          max={30}
          onChange={(value) => changeSetting({ kind: "textSize", value })}
        />
      </Group>
      <Group title="Caption strip">
        <SelectRow
          label="Position"
          value={settings.position}
          options={positions.map((value) => ({ value, label: positionLabels[value] }))}
          onChange={(value) => changeSetting({ kind: "position", value })}
        />
        <RangeRow
          label="Background strength"
          value={settings.background}
          min={0}
          max={100}
          onChange={(value) => changeSetting({ kind: "background", value })}
        />
        <CheckRow
          label="Let clicks pass through"
          checked={settings.clickThrough}
          onChange={(value) => changeSetting({ kind: "clickThrough", value })}
        />
      </Group>
      <ShortcutRows snapshot={snapshot} />
      {session.developerOpen && (
        <>
          <RadioGroup
            title="Developer: speech model"
            value={settings.speechModel}
            options={speechModels.map((value) => ({ value, ...speechLabels[value] }))}
            onChange={(value) => changeSetting({ kind: "speechModel", value })}
          />
          <RadioGroup
            title="Developer: translator"
            value={settings.translator}
            options={translators.map((value) => ({ value, ...translatorLabels[value] }))}
            onChange={(value) => changeSetting({ kind: "translator", value })}
          />
          <Group title="Developer: diagnostics">
            <CheckRow
              label="Show lag on the strip (sample figure)"
              checked={settings.showLag}
              onChange={(value) => changeSetting({ kind: "showLag", value })}
            />
          </Group>
          <p className="footnote">These choices are only saved. No speech or translation model is connected yet.</p>
        </>
      )}
    </main>
  );
}
