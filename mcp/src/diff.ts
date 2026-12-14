// Line diff between the code in an editor tab and the code Claude wants there.
// Ops use 1-based line numbers in the *base* code, ascending, non-overlapping;
// GMod applies them top to bottom while tracking the line offset.

export type EditOp = { at: number; del: number; ins: string[] };

export function normalizeCode(code: string): string {
  return code.replace(/\r\n?/g, "\n");
}

/** Characters the typing animation will insert: every inserted line plus its line break. */
export function insertedChars(ops: EditOp[]): number {
  let n = 0;
  for (const op of ops) for (const line of op.ins) n += line.length + 1;
  return n;
}

// 20 million cells: an 80 MB table, a line-by-line diff of about 4,000 changed lines each side.
const MAX_LCS_CELLS = 20_000_000;

export function computeEditOps(oldCode: string, newCode: string): EditOp[] {
  const a = normalizeCode(oldCode).split("\n");
  const b = normalizeCode(newCode).split("\n");

  // Skip the common head and tail; only the middle needs the LCS table.
  let head = 0;
  while (head < a.length && head < b.length && a[head] === b[head]) head++;
  let tail = 0;
  while (tail < a.length - head && tail < b.length - head && a[a.length - 1 - tail] === b[b.length - 1 - tail]) tail++;
  const am = a.slice(head, a.length - tail);
  const bm = b.slice(head, b.length - tail);
  const n = am.length;
  const m = bm.length;
  // The LCS table holds (changed old lines + 1) × (changed new lines + 1) numbers. A tab can
  // hold anything (on a server, its Lua decides what read_code returns), so past this size the
  // changed middle is replaced whole instead: still correct, only retyped in full.
  if ((n + 1) * (m + 1) > MAX_LCS_CELLS) return [{ at: head + 1, del: n, ins: bm }];

  // lcs[i*(m+1)+j] = LCS length of am[i..] and bm[j..]
  const w = m + 1;
  const lcs = new Int32Array((n + 1) * w);
  for (let i = n - 1; i >= 0; i--) {
    for (let j = m - 1; j >= 0; j--) {
      lcs[i * w + j] = am[i] === bm[j] ? lcs[(i + 1) * w + j + 1] + 1 : Math.max(lcs[(i + 1) * w + j], lcs[i * w + j + 1]);
    }
  }

  const ops: EditOp[] = [];
  let pending: EditOp | null = null;
  const flush = () => {
    if (pending) ops.push(pending);
    pending = null;
  };
  const open = (i: number): EditOp => (pending ??= { at: head + i + 1, del: 0, ins: [] });

  let i = 0;
  let j = 0;
  while (i < n || j < m) {
    if (i < n && j < m && am[i] === bm[j]) {
      flush();
      i++;
      j++;
    } else if (j >= m || (i < n && lcs[(i + 1) * w + j] >= lcs[i * w + j + 1])) {
      open(i).del++;
      i++;
    } else {
      open(i).ins.push(bm[j]);
      j++;
    }
  }
  flush();
  return ops;
}

/** Apply ops (ascending, 1-based lines in `code`) top to bottom. */
export function applyEditOps(code: string, ops: EditOp[]): string {
  const lines = normalizeCode(code).split("\n");
  let offset = 0;
  for (const op of ops) {
    lines.splice(op.at - 1 + offset, op.del, ...op.ins);
    offset += op.ins.length - op.del;
  }
  return lines.join("\n");
}

export type MergeResult = { ok: true; code: string } | { ok: false; line: number };

const sameOp = (x: EditOp, y: EditOp) =>
  x.at === y.at && x.del === y.del && x.ins.length === y.ins.length && x.ins.every((l, i) => l === y.ins[i]);

// Two changes clash when the result would depend on which one wins: they replace
// overlapping lines, insert at the same place, or one inserts inside lines the other replaces.
function clash(x: EditOp, y: EditOp): boolean {
  if (x.del > 0 && y.del > 0) return x.at < y.at + y.del && y.at < x.at + x.del;
  if (x.del === 0 && y.del === 0) return x.at === y.at;
  const [ins, range] = x.del === 0 ? [x, y] : [y, x];
  return ins.at > range.at && ins.at < range.at + range.del;
}

/**
 * Three-way line merge. `theirs` (the player's current text) and `ours` (Claude's new
 * code) both started from `base`. On a clash, `line` is where it is in the player's text.
 */
export function mergeEdits(base: string, theirs: string, ours: string): MergeResult {
  const mine = computeEditOps(base, theirs);
  const claude = computeEditOps(base, ours);
  // Line x of base, as a line of the player's text: add the player's changes wholly above it.
  const theirsLine = (x: number) =>
    mine.reduce((n, m) => (m.at < x && m.at + m.del <= x ? n + m.ins.length - m.del : n), x);
  for (const p of mine) {
    for (const c of claude) {
      if (clash(p, c) && !sameOp(p, c)) return { ok: false, line: theirsLine(Math.min(p.at, c.at)) };
    }
  }
  const ops = [...mine, ...claude.filter((c) => !mine.some((p) => sameOp(p, c)))];
  ops.sort((x, y) => x.at - y.at || x.del - y.del);
  return { ok: true, code: applyEditOps(base, ops) };
}
