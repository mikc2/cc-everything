import { expect, test } from "bun:test";
import type { CaptionStatus } from "../host/snapshot.ts";
import i18n from "../i18n.ts";
import { statusNotes } from "./notes.ts";

const listening: CaptionStatus = { phase: "listening", silent: false, translator: "ready", problem: null };
const t = i18n.getFixedT("en");
const wanted = { translation: true, nativeLanguage: "zh-Hant", spokenLanguage: "en" } as const;
const said = (status: Partial<CaptionStatus>, translation = true, lines = 2) =>
  statusNotes({ ...listening, ...status }, { ...wanted, translation }, lines, t)
    .map((note) => note.text)
    .join(" ");

test("nothing is said while captions are coming through", () => {
  expect(said({})).toBe("");
  expect(said({}, true, 0)).toBe("Listening for speech…");
});

test("silence says how to check the permission", () => {
  expect(said({ silent: true })).toContain("Hearing nothing");
  expect(said({ silent: true })).toContain("System Audio Recording Only");
  expect(statusNotes({ ...listening, silent: true }, wanted, 0, t)[0]?.pane).toBe("audioPermission");
});

test("a missing language pack is explained only if a translation is wanted", () => {
  expect(said({ translator: "languagePackMissing" })).toContain("Translation Languages");
  expect(said({ translator: "languagePackMissing" }, false)).toBe("");
  expect(said({ translator: "unavailable" })).toContain("continue in English");
});

test("both can be told at once", () => {
  expect(statusNotes({ ...listening, silent: true, translator: "languagePackMissing" }, wanted, 0, t)).toHaveLength(2);
});

test("a failure says why and what to do, and nothing stale besides", () => {
  const text = said({ phase: "failed", problem: "It broke.", translator: "languagePackMissing" });
  expect(text).toContain("It broke.");
  expect(text).toContain("Start captions");
  expect(text).not.toContain("language pack");
});

test("a problem while listening is told, and gone once it clears", () => {
  const text = said({ problem: "Speech recognition keeps failing." });
  expect(text).toContain("Speech recognition keeps failing.");
  expect(text).toContain("Start captions");
  expect(text).not.toContain("stopped working");
  expect(said({ problem: null })).toBe("");
});

test("stopped captions have nothing to say", () => {
  expect(said({ phase: "off", translator: null })).toBe("");
});

test("the missing language pack is the reader's own", () => {
  const status = { ...listening, translator: "languagePackMissing" } as const;
  const [note] = statusNotes(status, { ...wanted, nativeLanguage: "ja" }, 1, t);
  expect(note?.text).toContain("No 日本語 yet");
  expect(note?.text).toContain("English and Japanese");
  expect(statusNotes(status, { ...wanted, nativeLanguage: "en" }, 1, t)).toEqual([]);
});

test("a translation is wanted whenever the reader's language is not the one heard", () => {
  const status = { ...listening, translator: "languagePackMissing" } as const;
  const japanese = { ...wanted, spokenLanguage: "ja" } as const;
  const [note] = statusNotes(status, { ...japanese, nativeLanguage: "en" }, 1, t);
  expect(note?.text).toContain("No English yet");
  expect(note?.text).toContain("Japanese and English");
  expect(statusNotes(status, { ...japanese, nativeLanguage: "ja" }, 1, t)).toEqual([]);
  const [unavailable] = statusNotes({ ...status, translator: "unavailable" }, japanese, 1, t);
  expect(unavailable?.text).toContain("continue in Japanese");
});
