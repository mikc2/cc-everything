import { useTranslation } from "react-i18next";
import { changeSetting, openSystemSettings, useSnapshot } from "../host/client.ts";
import { appLanguages, captionStyles, cutsIntoPieces, nativeLanguages, ownNames, positions, quietSpells, speechModels, spokenLanguages, textAligns, translates } from "../host/snapshot.ts";
import { statusNotes } from "../strip/notes.ts";
import { CheckRow, Group, RadioGroup, RangeRow, SelectRow } from "./controls.tsx";
import { ShortcutRows } from "./ShortcutRows.tsx";

const lineCounts = ["2", "3", "4", "5", "6"].map((count) => ({ value: count, label: count }));
const positionKeys = { bottom: "settings.positionBottom", top: "settings.positionTop" } as const;
const textAlignKeys = { left: "settings.alignLeft", center: "settings.alignCenter", right: "settings.alignRight" } as const;
const captionStyleKeys = { lines: "settings.styleLines", pieces: "settings.stylePieces" } as const;
// The developer section stays in English.
const speechLabels = {
  tiny: { label: "Moonshine tiny", note: "fastest" },
  small: { label: "Moonshine small", note: "balanced" },
  medium: { label: "Moonshine medium", note: "default" },
};

export default function SettingsApp() {
  const snapshot = useSnapshot();
  const { t } = useTranslation();
  if (!snapshot) return null;
  const { settings, session } = snapshot;
  const quietOptions = quietSpells.map((value) => ({
    value,
    label: value === "off" ? t("settings.quietOff") : t("settings.quietAfter", { seconds: value }),
  }));
  const pieces = cutsIntoPieces(settings);
  // Only what has a part of System Settings to go to.
  const attention = statusNotes(snapshot.captions, settings, 0, t).flatMap(({ pane, text }) =>
    pane ? [{ pane, text }] : [],
  );

  return (
    <main className="settings">
      {session.notice !== null && (
        <p className="error" role="alert">
          {session.notice}
        </p>
      )}
      {attention.length > 0 && (
        <Group title={t("settings.attention")}>
          {attention.map(({ pane, text }) => (
            <div className="attention" key={pane}>
              <p>{text}</p>
              <button type="button" onClick={() => openSystemSettings(pane)}>
                {t("settings.openSystemSettings")}
              </button>
            </div>
          ))}
        </Group>
      )}
      <Group title={t("settings.languages")}>
        <SelectRow
          label={t("settings.appLanguage")}
          value={settings.appLanguage}
          options={appLanguages.map((value) => ({
            value,
            label: value === "system" ? t("settings.systemLanguage") : ownNames[value],
          }))}
          onChange={(value) => changeSetting({ kind: "appLanguage", value })}
        />
        {/* Japanese is on trial, so the spoken language can only be changed in developer mode. */}
        <SelectRow
          label={t("settings.spokenLanguage")}
          value={settings.spokenLanguage}
          options={spokenLanguages.map((value) => ({ value, label: ownNames[value] }))}
          disabled={!session.developerOpen}
          onChange={(value) => changeSetting({ kind: "spokenLanguage", value })}
        />
        <SelectRow
          label={t("settings.nativeLanguage")}
          value={settings.nativeLanguage}
          options={nativeLanguages.map((value) => ({ value, label: ownNames[value] }))}
          onChange={(value) => changeSetting({ kind: "nativeLanguage", value })}
        />
        <CheckRow
          label={t("settings.translation")}
          checked={settings.translation}
          disabled={!translates(settings)}
          onChange={(value) => changeSetting({ kind: "translation", value })}
        />
        {!translates(settings) && <p className="hint">{t("settings.oneLine", { spoken: t(`pack.${settings.spokenLanguage}`) })}</p>}
      </Group>
      <Group title={t("settings.captions")}>
        {/* Short pieces are on trial, and are only made of English. */}
        <SelectRow
          label={t("settings.captionStyle")}
          value={settings.captionStyle}
          options={captionStyles.map((value) => ({ value, label: t(captionStyleKeys[value]) }))}
          disabled={settings.spokenLanguage !== "en"}
          onChange={(value) => changeSetting({ kind: "captionStyle", value })}
        />
        {pieces && <p className="hint">{t("settings.piecesHint")}</p>}
        <SelectRow
          label={t("settings.linesHeld")}
          value={String(settings.linesHeld)}
          options={lineCounts}
          disabled={pieces}
          onChange={(value) => changeSetting({ kind: "linesHeld", value: Number(value) })}
        />
        <RangeRow
          label={t("settings.textSize")}
          value={settings.textSize}
          min={16}
          max={30}
          onChange={(value) => changeSetting({ kind: "textSize", value })}
        />
        <SelectRow
          label={t("settings.textAlign")}
          value={settings.textAlign}
          options={textAligns.map((value) => ({ value, label: t(textAlignKeys[value]) }))}
          onChange={(value) => changeSetting({ kind: "textAlign", value })}
        />
      </Group>
      <Group title={t("settings.strip")}>
        <SelectRow
          label={t("settings.position")}
          value={settings.position}
          options={positions.map((value) => ({ value, label: t(positionKeys[value]) }))}
          onChange={(value) => changeSetting({ kind: "position", value })}
        />
        <RangeRow
          label={t("settings.background")}
          value={settings.background}
          min={0}
          max={100}
          onChange={(value) => changeSetting({ kind: "background", value })}
        />
        <CheckRow
          label={t("settings.clickThrough")}
          checked={settings.clickThrough}
          onChange={(value) => changeSetting({ kind: "clickThrough", value })}
        />
        <SelectRow
          label={t("settings.autoClear")}
          value={settings.autoClear}
          options={quietOptions}
          onChange={(value) => changeSetting({ kind: "autoClear", value })}
        />
        <SelectRow
          label={t("settings.autoHide")}
          value={settings.autoHide}
          options={quietOptions}
          onChange={(value) => changeSetting({ kind: "autoHide", value })}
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
          <Group title="Developer: diagnostics">
            <CheckRow
              label="Show lag on the strip"
              checked={settings.showLag}
              onChange={(value) => changeSetting({ kind: "showLag", value })}
            />
          </Group>
          <p className="footnote">Changing the speech model restarts captions. A model not used before is downloaded first. Japanese has no medium model, so medium uses the small one.</p>
        </>
      )}
    </main>
  );
}
