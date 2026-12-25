import { captionsReducer, captionView, emptyCaptions, TextStrip } from "@cc-everything/text-strip";
import { useCallback, useEffect, useReducer, useRef, useState } from "react";
import { useTranslation } from "react-i18next";
import { setStripAsleep, setStripHeight, useCaptionLines, useSnapshot, useStripCommands } from "../host/client.ts";
import { cutsIntoPieces, type HostLine, translates } from "../host/snapshot.ts";
import { shortcutLabel } from "../shortcuts.ts";
import { commandEvent, lineEvents, offScreenEvents } from "./events.ts";
import { statusNotes } from "./notes.ts";
import { quietClocks } from "./quiet.ts";

/** How many finished short pieces are held, whatever "Lines on screen" says. */
const PIECES_HELD = 4;

export default function StripApp() {
  const snapshot = useSnapshot();
  const { t } = useTranslation();
  const [captions, dispatch] = useReducer(captionsReducer, emptyCaptions);
  useCaptionLines(useCallback((line: HostLine) => lineEvents(line).forEach((event) => dispatch(event)), []));

  const running = snapshot?.session.running ?? false;
  const stripVisible = snapshot?.session.stripVisible ?? false;
  useEffect(() => {
    offScreenEvents({ running, stripVisible }).forEach((event) => dispatch(event));
  }, [running, stripVisible]);

  const pieces = snapshot !== null && cutsIntoPieces(snapshot.settings);
  const held = pieces ? PIECES_HELD : (snapshot?.settings.linesHeld ?? 3);
  const heldNow = useRef(held);
  heldNow.current = held;

  // Asleep is remembered as the line it fell asleep on, so a newer one wakes it
  // at once, and a late translation of that one does not.
  const [sleptOn, setSleptOn] = useState<{ id: string | undefined } | null>(null);
  const newestId = captions.lines.at(-1)?.id;
  const asleep = sleptOn !== null && sleptOn.id === newestId;
  useStripCommands(
    useCallback((command) => {
      setSleptOn(null);
      if (command !== "wake") dispatch(commandEvent(command, heldNow.current));
    }, []),
  );

  const notes = snapshot ? statusNotes(snapshot.captions, snapshot.settings, captions.lines.length, t) : [];
  const noted = notes.length > 0;
  const shown = running && stripVisible;
  const autoHide = snapshot?.settings.autoHide ?? "off";
  const { clearAfter, hideAfter } = quietClocks(captions, {
    autoClear: snapshot?.settings.autoClear ?? "off",
    autoHide,
    shown,
    noted,
    asleep,
  });
  useEffect(() => setSleptOn(null), [newestId, noted, shown, autoHide]);
  // Each clock starts again at every change to the lines, a late translation included.
  useEffect(() => {
    if (clearAfter === null) return;
    const timer = setTimeout(() => dispatch({ kind: "clear" }), clearAfter);
    return () => clearTimeout(timer);
  }, [clearAfter, captions.lines]);
  useEffect(() => {
    if (hideAfter === null) return;
    const timer = setTimeout(() => setSleptOn({ id: newestId }), hideAfter);
    return () => clearTimeout(timer);
  }, [hideAfter, captions.lines, newestId]);
  useEffect(() => setStripAsleep(asleep), [asleep]);

  // The window is made exactly as tall as the strip, so it blocks no more than it draws.
  const [strip, setStrip] = useState<HTMLDivElement | null>(null);
  useEffect(() => {
    if (!strip) return;
    const observer = new ResizeObserver(() => setStripHeight(strip.offsetHeight));
    observer.observe(strip);
    return () => observer.disconnect();
  }, [strip]);

  if (!snapshot) return null;
  const { settings, platform } = snapshot;
  const status = snapshot.captions;

  return (
    <div
      ref={setStrip}
      className="strip"
      aria-live="polite"
      // Asleep it keeps its size, so the window isn't resized, and draws nothing.
      style={{ background: `rgba(18, 18, 20, ${settings.background / 100})`, visibility: asleep ? "hidden" : "visible" }}
    >
      <TextStrip
        view={captionView(captions, held, pieces)}
        shortPieces={pieces}
        showTranslation={settings.translation}
        awaitTranslation={
          translates(settings) && status.translator !== "languagePackMissing" && status.translator !== "unavailable"
        }
        textSize={settings.textSize}
        textAlign={settings.textAlign}
        scrolledBackHeading={({ linesBack, newBelow }) => t("strip.scrolledBack", { count: linesBack, newBelow })}
        returnHint={t("strip.returnHint", { keys: shortcutLabel(settings.shortcuts.returnLive, platform, "words", t) })}
        showLag={settings.showLag}
      />
      {/* Last, so they stay on screen when a tall strip is clipped from the top. */}
      {notes.map((note) => (
        <div key={note.text} className="status-note">
          {note.text}
        </div>
      ))}
    </div>
  );
}
