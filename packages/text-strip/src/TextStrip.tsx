import type { CSSProperties, ReactNode } from "react";
import type { CaptionLine, CaptionView } from "./captions.ts";

export interface TextStripProps {
  view: CaptionView;
  showTranslation: boolean;
  /** Whether a line without a translation is still going to get one. */
  awaitTranslation: boolean;
  /** Size of the first line in px; the translation is one px smaller. */
  textSize: number;
  /** How the caption lines are aligned. The scrolled-back header stays put. */
  textAlign: "left" | "center" | "right";
  /** The first line of the scrolled-back header, in the reader's language. */
  scrolledBackHeading: (counts: { linesBack: number; newBelow: number }) => string;
  /** How to get back, shown while scrolled back. Text only: clicks pass through the strip. */
  returnHint: string;
  /** Whether each finished line says how far behind the sound it was. */
  showLag: boolean;
  /**
   * For lines cut into short pieces. In the live view, finished lines older than
   * the newest show their translation alone, and the line still being said has no
   * placeholder under it.
   */
  shortPieces?: boolean;
}

/** The held caption lines, each with its translation, and the scroll-back header. */
export function TextStrip({ view, showTranslation, awaitTranslation, textSize, textAlign, scrolledBackHeading, returnHint, showLag, shortPieces = false }: TextStripProps): ReactNode {
  const compact = shortPieces && view.kind === "live";
  const newestFinished = view.lines.map((line) => line.final).lastIndexOf(true);
  return (
    <div style={column(12)}>
      {view.kind === "scrolledBack" && (
        <div style={header}>
          <span style={{ color: "#ffffff", fontWeight: 600 }}>{scrolledBackHeading(view)}</span>
          <span style={{ color: "#c4c4ca" }}>{returnHint}</span>
        </div>
      )}
      {view.lines.map((line, index) => {
        const awaited = awaitTranslation && !(shortPieces && !line.final);
        return (
          <Row
            key={line.id}
            line={line}
            // In the live view everything above the newest line is dimmed.
            dim={view.kind === "live" && index < view.lines.length - 1}
            // What was heard is only left out when there is a translation to stand for it.
            translationAlone={compact && index < newestFinished && showTranslation && !!line.translation}
            translation={showTranslation ? (line.translation ?? (awaited ? "…" : "")) : ""}
            textSize={textSize}
            textAlign={textAlign}
            note={showLag && line.final && line.lag !== undefined ? `lag ${line.lag.toFixed(1)} s` : undefined}
          />
        );
      })}
    </div>
  );
}

interface RowProps {
  line: CaptionLine;
  dim: boolean;
  translationAlone: boolean;
  /** Empty for none. */
  translation: string;
  textSize: number;
  textAlign: TextStripProps["textAlign"];
  note: string | undefined;
}

function Row({ line, dim, translationAlone, translation, textSize, textAlign, note }: RowProps): ReactNode {
  return (
    <div style={{ ...column(2), textAlign }}>
      {!translationAlone && (
        <div lang={line.lang} style={{ fontSize: textSize, lineHeight: 1.3, color: dim ? "#d0d0d4" : "#ffffff" }}>
          {line.text}
        </div>
      )}
      {translation !== "" && (
        <div lang={line.translationLang} style={{ fontSize: textSize - 1, lineHeight: 1.35, color: dim ? "#d9c88a" : "#ffe08a" }}>
          {translation}
        </div>
      )}
      {note !== undefined && <div style={{ fontSize: 11, color: "#9fd0ff" }}>{note}</div>}
    </div>
  );
}

function column(gap: number): CSSProperties {
  return { display: "flex", flexDirection: "column", gap };
}

const header: CSSProperties = {
  display: "flex",
  justifyContent: "space-between",
  alignItems: "center",
  gap: 16,
  borderBottom: "1px solid #55555c",
  paddingBottom: 8,
  fontSize: 14,
};
