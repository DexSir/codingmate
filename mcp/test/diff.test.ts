import { test, expect } from "vitest";
import { computeEditOps, normalizeCode, insertedChars, mergeEdits, type EditOp } from "../src/diff.ts";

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

// mergeEdits(base, theirs, ours): the player's version (theirs) and Claude's (ours) both started from base.
test("merge: separate changes both survive", () => {
  expect(mergeEdits("a\nb\nc\nd", "a\nb\nc\nd\nplayer", "a\nB\nc\nd")).toEqual({ ok: true, code: "a\nB\nc\nd\nplayer" });
});
test("merge: neighbouring replaced lines both survive", () => {
  expect(mergeEdits("a\nb\nc", "a\nP\nc", "a\nb\nC")).toEqual({ ok: true, code: "a\nP\nC" });
});
test("merge: the same change on both sides is applied once", () => {
  expect(mergeEdits("a\nb", "a\nX\nb", "a\nX\nb")).toEqual({ ok: true, code: "a\nX\nb" });
});
test("merge: an insertion before the other side's replaced line goes first", () => {
  expect(mergeEdits("a\nb\nc", "a\nP\nc", "a\nnew\nb\nc")).toEqual({ ok: true, code: "a\nnew\nP\nc" });
});
test("merge: both changing the same line conflicts, at the player's line", () => {
  expect(mergeEdits("x\na\nb\nc", "top\nx\na\nPLAYER\nc", "x\na\nCLAUDE\nc")).toEqual({ ok: false, line: 4 });
});
test("merge: both inserting at the same place conflicts", () => {
  expect(mergeEdits("a\nb", "a\np\nb", "a\nq\nb")).toEqual({ ok: false, line: 2 });
});
test("merge: inserting inside a range the player deleted conflicts", () => {
  expect(mergeEdits("a\nb\nc\nd", "a\nd", "a\nb\nnew\nc\nd")).toEqual({ ok: false, line: 2 });
});
test("merge: the conflict line counts only the player's changes above it", () => {
  // The player added a line at the top and one below Claude's change; both changed line "b".
  expect(mergeEdits("a\nb\nc\nd", "top\na\nP\nc\nd\nend", "a\nC\nc\nd")).toEqual({ ok: false, line: 3 });
});

test("a huge change is replaced whole, not diffed line by line (a server could send any tab)", () => {
  const a = Array.from({ length: 50_000 }, (_, i) => "old " + i).join("\n");
  const b = Array.from({ length: 50_000 }, (_, i) => "new " + i).join("\n");
  const t0 = performance.now();
  const ops = computeEditOps("same\n" + a + "\nend", "same\n" + b + "\nend");
  expect(performance.now() - t0).toBeLessThan(2000);
  expect(applyOps("same\n" + a + "\nend", ops)).toBe("same\n" + b + "\nend");
});
