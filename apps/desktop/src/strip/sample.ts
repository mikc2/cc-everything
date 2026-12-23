/**
 * Made-up captions that drive the strip until speech and translation are wired
 * in. Nothing here listens to anything.
 */

import type { CaptionEvent } from "@cc-everything/text-strip";

export const SAMPLE_LAG_NOTE = "lag 0.2 s (sample figure)";

const script: readonly (readonly [string, string])[] = [
  ["I honestly didn’t think you’d come back after what happened last time.", "老實說，經過上次的事，我沒想到你會回來。"],
  ["Neither did I, but the train was cancelled and I had nowhere else to go.", "我也沒想到，不過火車取消了，我沒別的地方可去。"],
  ["We should talk about it somewhere quieter.", "我們應該找個安靜一點的地方談。"],
  ["Meet me by the old ferry terminal at nine, and don’t tell your brother.", "九點在舊渡輪碼頭等我，別告訴你弟弟。"],
  ["So you’re telling me this is all a coincidence?", "所以你是說這一切都是巧合？"],
  ["I’m telling you we are running out of time.", "我是說我們快沒時間了。"],
];

/**
 * An endless feed, one batch per tick: a line grows word by word, becomes
 * final, and its translation arrives a tick later by ID.
 */
export function* sampleCaptions(): Generator<CaptionEvent[], never> {
  for (let n = 0; ; n += 1) {
    const [english, chinese] = script[n % script.length] ?? ["", ""];
    const id = `sample-${n}`;
    const words = english.split(" ");
    for (let count = 1; count < words.length; count += 1) {
      yield [{ kind: "partial", id, text: words.slice(0, count).join(" ") }];
    }
    yield [{ kind: "final", id, text: english }];
    yield [{ kind: "translation", id, text: chinese }];
  }
}

/** The first few lines, already finished, so scroll-back has something to show. */
export function sampleHistory(feed: Generator<CaptionEvent[], never>, lines: number): CaptionEvent[] {
  const events: CaptionEvent[] = [];
  let translated = 0;
  while (translated < lines) {
    const batch = feed.next().value;
    events.push(...batch);
    translated += batch.filter((event) => event.kind === "translation").length;
  }
  return events;
}
