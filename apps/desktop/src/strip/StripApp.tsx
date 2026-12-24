import { captionsReducer, captionView, emptyCaptions, TextStrip } from "@cc-everything/text-strip";
import { useCallback, useEffect, useReducer, useRef, useState } from "react";
import { useTranslation } from "react-i18next";
import { setStripHeight, useCaptionLines, useSnapshot, useStripCommands } from "../host/client.ts";
import { cutsIntoPieces, type HostLine, translates } from "../host/snapshot.ts";
import { shortcutLabel } from "../shortcuts.ts";
import { commandEvent, lineEvents, offScreenEvents } from "./events.ts";
import { statusNotes } from "./notes.ts";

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
  useStripCommands(
    useCallback((command) => {
      dispatch(commandEvent(command, heldNow.current));
    }, []),
  );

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
    <div ref={setStrip} className="strip" aria-live="polite" style={{ background: `rgba(18, 18, 20, ${settings.background / 100})` }}>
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
      {statusNotes(status, settings, captions.lines.length, t).map((note) => (
        <div key={note.text} className="status-note">
          {note.text}
        </div>
      ))}
    </div>
  );
}
