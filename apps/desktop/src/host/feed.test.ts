import { expect, test } from "bun:test";
import { captionFeed } from "./feed.ts";

const line = (id: string) => ({ id, text: id, lang: "en" as const, translation: null, translationLang: "zh-Hant" as const, final: true, lag: 0 });

test("earlier lines go ahead of those that arrived while asking for them", () => {
  const got: string[] = [];
  const feed = captionFeed((said) => got.push(said.id));
  feed.live(line("3"));
  expect(got).toEqual([]);
  feed.earlier([line("1"), line("2")]);
  feed.live(line("4"));
  expect(got).toEqual(["1", "2", "3", "4"]);
});
