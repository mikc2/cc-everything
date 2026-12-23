import { captionsReducer, captionView, emptyCaptions, TextStrip } from "@cc-everything/text-strip";
import { useCallback, useEffect, useReducer, useRef, useState } from "react";
import { setStripHeight, useSnapshot, useStripCommands } from "../host/client.ts";
import { shortcutLabel } from "../shortcuts.ts";
import { commandEvent, offScreenEvents } from "./events.ts";
import { SAMPLE_LAG_NOTE, sampleCaptions, sampleHistory } from "./sample.ts";

const TICK_MS = 350;

export default function StripApp() {
  const snapshot = useSnapshot();
  const [feed] = useState(() => {
    const generator = sampleCaptions();
    const history = sampleHistory(generator, 4).reduce(captionsReducer, emptyCaptions);
    return { generator, history };
  });
  const [captions, dispatch] = useReducer(captionsReducer, feed.history);

  const running = snapshot?.session.running ?? false;
  useEffect(() => {
    if (!running) return;
    const timer = setInterval(() => feed.generator.next().value.forEach(dispatch), TICK_MS);
    return () => clearInterval(timer);
  }, [running, feed]);

  const stripVisible = snapshot?.session.stripVisible ?? false;
  useEffect(() => {
    offScreenEvents({ running, stripVisible }).forEach((event) => dispatch(event));
  }, [running, stripVisible]);

  const held = snapshot?.settings.linesHeld ?? 3;
  const heldNow = useRef(held);
  heldNow.current = held;
  useStripCommands(
    useCallback((command) => {
      dispatch(commandEvent(command, heldNow.current));
    }, []),
  );

  // The window is made exactly as tall as the strip, so it blocks no more than it draws.
  const strip = useRef<HTMLDivElement>(null);
  const ready = snapshot !== null;
  useEffect(() => {
    const element = strip.current;
    if (!element) return;
    const observer = new ResizeObserver(() => setStripHeight(element.offsetHeight));
    observer.observe(element);
    return () => observer.disconnect();
  }, [ready]);

  if (!snapshot) return null;
  const { settings, platform } = snapshot;

  return (
    <div ref={strip} className="strip" aria-live="polite" style={{ background: `rgba(18, 18, 20, ${settings.background / 100})` }}>
      <TextStrip
        view={captionView(captions, held)}
        showTranslation={settings.translation}
        textSize={settings.textSize}
        translationLang="zh-Hant"
        returnHint={`${shortcutLabel(settings.shortcuts.returnLive, platform, "words")}: return to live`}
        lineNote={settings.showLag ? SAMPLE_LAG_NOTE : undefined}
      />
      {/* Last, so it stays on screen when a tall strip is clipped from the top. */}
      <div className="sample-label">Sample captions. No audio is being captured.</div>
    </div>
  );
}
