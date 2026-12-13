import { test, expect } from "vitest";
import { typingDurationMs } from "../src/pacing.ts";

test("duration scales with length inside 1.5–6 s, short snippets at a minimum speed", () => {
  expect([0, 5, 100, 375, 1000, 1500, 50000].map((c) => typingDurationMs(c, true))).toEqual([
    0, 125, 1500, 1500, 4000, 6000, 6000,
  ]);
});

test("no animation means zero duration", () => {
  expect(typingDurationMs(1000, false)).toBe(0);
});
