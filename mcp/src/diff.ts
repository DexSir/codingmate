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
