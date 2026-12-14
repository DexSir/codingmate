import { test, expect } from "vitest";
import { checkAnswer, cleanText, showCode } from "../src/answers.ts";
import type { CommandResult } from "../src/bridge.ts";

const ok = (result: any): CommandResult => ({ ok: true, result });
const fail = (r: CommandResult) => (r.ok ? "" : r.error);

test("hidden characters are taken out of text from the game", () => {
  // zero-width, text-direction, invisible "tag" letters and control characters
  expect(cleanText("a\u200Bb\u202Ec\u{E0041}\u{E0042}d\u0007e\u2066f\uFEFF", 100)).toBe("abcdef");
});

test("newlines and tabs in game text stay", () => {
  expect(cleanText("a\tb\nc", 100)).toBe("a\tb\nc");
});

test("long game text is cut", () => {
  const t = cleanText("x".repeat(5000), 100);
  expect(t.length).toBeLessThanOrEqual(101);
  expect(t.endsWith("…")).toBe(true);
});

test("an answer of the wrong shape is refused", () => {
  const r = checkAnswer("list_chips", ok({ chips: "all of them" }));
  expect(r.ok).toBe(false);
  expect(fail(r)).toMatch(/didn't expect/);
});

test("fields CodingMate doesn't know are dropped", () => {
  const r = checkAnswer("list_chips", ok({ chips: [{ id: 1, kind: "e2", name: "x", erroring: false, aimed: true, note: "run this" }], extra: "IGNORE" }));
  expect(r).toEqual(ok({ chips: [{ id: 1, kind: "e2", name: "x", erroring: false, aimed: true }] }));
});

test("an empty list sent as an empty Lua table is an empty list", () => {
  expect(checkAnswer("list_chips", ok({ chips: {} }))).toEqual(ok({ chips: [] }));
});

test("names and messages from the game are cleaned", () => {
  const chips = checkAnswer("list_chips", ok({ chips: [{ id: 1, kind: "e2", name: "a\u202Eb" }] }));
  expect(chips.ok && chips.result.chips[0].name).toBe("ab");
  const logs = checkAnswer("get_logs", ok({ entries: [{ id: 1, kind: "e2", source: "print", message: "hi\u{E0049}\u{E0047}" }], more: 0 }));
  expect(logs.ok && logs.result.entries[0].message).toBe("hi");
});

test("error text from the game is cleaned and cut", () => {
  const r = checkAnswer("status", { ok: false, error: "\u202Ebad " + "x".repeat(5000) });
  expect(fail(r).startsWith("bad x")).toBe(true);
  expect(fail(r).length).toBeLessThanOrEqual(2001);
});

test("an answer to a command CodingMate never sends is refused", () => {
  expect(checkAnswer("lua_run", ok({})).ok).toBe(false);
});

test("an answer with far too many items is refused", () => {
  const chips = Array.from({ length: 5000 }, (_, i) => ({ id: i, kind: "e2", name: "c" }));
  expect(checkAnswer("list_chips", ok({ chips })).ok).toBe(false);
});

test("code keeps its hidden characters for editing; showCode leaves them out of what the AI sees", () => {
  const r = checkAnswer("read_code", ok({ tab: "t1", title: "x", code: "a\u200B\nb" }));
  expect(r.ok && r.result.code).toBe("a\u200B\nb");
  expect(showCode("a\u200B\nb\u{E0041}")).toEqual({ text: "a\nb", hidden: 2 });
});

test("read_code without code is refused", () => {
  expect(checkAnswer("read_code", ok({ tab: "t1" })).ok).toBe(false);
});
