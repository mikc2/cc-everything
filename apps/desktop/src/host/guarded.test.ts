import { expect, test } from "bun:test";
import { guarded } from "./guarded.ts";
import { parseSnapshot } from "./snapshot.ts";

test("an unreadable snapshot in a listener reaches the report", () => {
  const reports: [string, unknown][] = [];
  const listener = guarded("snapshot", (payload: unknown) => void parseSnapshot(payload), (what, error) => reports.push([what, error]));
  listener({ revision: "one" });
  expect(reports).toHaveLength(1);
  expect(reports[0]?.[0]).toBe("snapshot");
  expect(String(reports[0]?.[1])).toContain("unreadable");
});
