import { test, expect } from "vitest";
import { computeEditOps, normalizeCode, insertedChars, type EditOp } from "../src/diff.ts";

// Reference applier: ops in ascending order, applied top to bottom with an offset.
function applyOps(code: string, ops: EditOp[]): string {
  const lines = normalizeCode(code).split("\n");
  let offset = 0;
  for (const op of ops) {
    const start = op.at - 1 + offset;
    lines.splice(start, op.del, ...op.ins);
    offset += op.ins.length - op.del;
  }
  return lines.join("\n");
}

test("identical code needs no ops", () => {
  expect(computeEditOps("a\nb\nc", "a\nb\nc")).toEqual([]);
});
test("append a line", () => {
  expect(computeEditOps("a\nb", "a\nb\nc")).toEqual([{ at: 3, del: 0, ins: ["c"] }]);
});
test("delete a middle line", () => {
  expect(computeEditOps("a\nb\nc", "a\nc")).toEqual([{ at: 2, del: 1, ins: [] }]);
});
test("replace one line", () => {
  expect(computeEditOps("a\nb\nc", "a\nB\nc")).toEqual([{ at: 2, del: 1, ins: ["B"] }]);
});
test("empty old code is one empty line, replaced", () => {
  expect(computeEditOps("", "x\ny")).toEqual([{ at: 1, del: 1, ins: ["x", "y"] }]);
});
test("CRLF vs LF is not a change", () => {
  expect(computeEditOps("a\r\nb", "a\nb")).toEqual([]);
});
test("normalizeCode turns CRLF and CR into LF only", () => {
  expect(normalizeCode("a\r\nb\rc")).toBe("a\nb\nc");
  expect(normalizeCode("\tx é ✓\n")).toBe("\tx é ✓\n");
});
test("insertedChars counts inserted text including line breaks", () => {
  expect(insertedChars([{ at: 1, del: 0, ins: ["ab", "c"] }, { at: 4, del: 2, ins: [] }])).toBe(5);
});

const E2_40 = Array.from({ length: 40 }, (_, i) => `    Var${i} = ${i} * 2`).join("\n");
const E2_40_EDITED = E2_40.split("\n")
  .map((l, i) => (i === 5 ? "    Var5 = 999" : l))
  .filter((_, i) => i !== 30)
  .concat(["    Extra = 1"])
  .join("\n");

const FIXTURES: [string, string, string][] = [
  ["40-line script with separate changes", E2_40, E2_40_EDITED],
  ["full rewrite", "a\nb\nc", "x\ny"],
  ["delete everything", "a\nb\nc", ""],
  ["utf-8 and tabs", "\tprint(\"hé\")\n\tend", "\tprint(\"héllo ✓\")\n\t\tx = 1\n\tend\n"],
  ["crlf old, lf new", "a\r\nb\r\nc\r\n", "a\nB\nc\n"],
];

for (const [name, oldCode, newCode] of FIXTURES) {
  test(`round trip: ${name}`, () => {
    expect(applyOps(oldCode, computeEditOps(oldCode, newCode))).toBe(normalizeCode(newCode));
  });
}

test("separate changes stay separate ops in ascending order", () => {
  const ops = computeEditOps(E2_40, E2_40_EDITED);
  expect(ops.length).toBe(3);
  expect(ops.map((o) => o.at)).toEqual([6, 31, 41]);
});
