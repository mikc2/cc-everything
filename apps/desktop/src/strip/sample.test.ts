import { captionsReducer, captionView, emptyCaptions } from "@cc-everything/text-strip";
import { expect, test } from "bun:test";
import { sampleCaptions, sampleHistory } from "./sample.ts";

test("the sample feed starts with finished, translated lines", () => {
  const state = sampleHistory(sampleCaptions(), 4).reduce(captionsReducer, emptyCaptions);
  expect(state.lines).toHaveLength(4);
  expect(state.lines.every((line) => line.final && line.translation !== null)).toBe(true);
});

test("a translation arrives after its line is final", () => {
  const feed = sampleCaptions();
  let state = emptyCaptions;
  while (!state.lines[0]?.final) state = feed.next().value.reduce(captionsReducer, state);
  expect(captionView(state, 3).lines[0]?.translation).toBeNull();
  state = feed.next().value.reduce(captionsReducer, state);
  expect(state.lines[0]?.translation).not.toBeNull();
});
