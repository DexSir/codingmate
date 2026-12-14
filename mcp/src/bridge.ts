// Talks to the CodingMate GMod addon through files in garrysmod/data/codingmate/.
import fs from "node:fs";
import path from "node:path";
import { randomUUID } from "node:crypto";
import { cleanText } from "./answers.ts";

export type CommandResult = { ok: true; result: any } | { ok: false; error: string };

export type Heartbeat = {
  v: 1;
  player: string;
  map: string;
  e2: boolean;
  starfall: boolean;
  sfMode: "wire" | "monaco" | null;
  unread: number;
  ageMs: number;
};

export interface BridgeLike {
  send(cmd: string, args: object, timeoutMs: number): Promise<CommandResult>;
  heartbeat(): Heartbeat | null;
}

export const NOT_RESPONDING =
  "GMod isn't responding: it's closed, loading or paused, or the server the player is on doesn't have the CodingMate addon. Start GMod with CodingMate (singleplayer, or a server that has it), then try again.";

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

// An answer this old has nobody waiting for it (its command timed out): delete it.
const ORPHAN_ANSWER_MS = 60_000;
// The biggest answer read. Real ones stay far below (a whole script is a few hundred KB).
const MAX_ANSWER_BYTES = 8 * 1024 * 1024;
// The real heartbeat is a few hundred bytes; it's read many times a second while waiting.
const MAX_HEARTBEAT_BYTES = 64 * 1024;
// Files looked at per sweep: anything under data/ can be written by a server's Lua, even
// a million files, and the sweep runs before every command.
const MAX_SWEEP = 1000;

function removeOrphanAnswers(outbox: string): void {
  let dir: fs.Dir;
  try {
    dir = fs.opendirSync(outbox);
  } catch {
    return;
  }
  try {
    for (let i = 0; i < MAX_SWEEP; i++) {
      const entry = dir.readSync();
      if (!entry) break;
      if (!entry.name.endsWith(".json")) continue;
      const full = path.join(outbox, entry.name);
      try {
        if (Date.now() - fs.statSync(full).mtimeMs > ORPHAN_ANSWER_MS) fs.rmSync(full, { force: true });
      } catch {
        // gone already
      }
    }
  } finally {
    dir.closeSync();
  }
}

/** The heartbeat's fields, typed and cleaned: the file may have been written by a server's Lua. */
function heartbeatBody(raw: any): Omit<Heartbeat, "ageMs"> {
  const str = (v: unknown) => (typeof v === "string" ? cleanText(v, 100) : "");
  return {
    v: 1,
    player: str(raw?.player),
    map: str(raw?.map),
    e2: raw?.e2 === true,
    starfall: raw?.starfall === true,
    sfMode: raw?.sfMode === "wire" || raw?.sfMode === "monaco" ? raw.sfMode : null,
    unread: Number.isInteger(raw?.unread) ? raw.unread : 0,
  };
}

export class Bridge implements BridgeLike {
  private readonly dir: string;
  private readonly pollMs: number;
  private readonly staleMs: number;
  private readonly maxAnswerBytes: number;
  private chain: Promise<unknown> = Promise.resolve();
  private lastBody: Omit<Heartbeat, "ageMs"> | null = null;

  constructor(codingmateDataDir: string, opts: { pollMs?: number; staleMs?: number; maxAnswerBytes?: number } = {}) {
    this.dir = codingmateDataDir;
    this.pollMs = opts.pollMs ?? 50;
    this.staleMs = opts.staleMs ?? 3000;
    this.maxAnswerBytes = opts.maxAnswerBytes ?? MAX_ANSWER_BYTES;
  }

  heartbeat(): Heartbeat | null {
    const file = path.join(this.dir, "heartbeat.json");
    let ageMs: number;
    try {
      const st = fs.statSync(file);
      if (st.size > MAX_HEARTBEAT_BYTES) return null;
      ageMs = Math.max(0, Date.now() - st.mtimeMs);
    } catch {
      return null;
    }
    if (ageMs > this.staleMs) return null;
    try {
      this.lastBody = heartbeatBody(JSON.parse(fs.readFileSync(file, "utf8")));
    } catch {
      // GMod may be rewriting it right now; a fresh mtime already proves it's alive.
    }
    const body = this.lastBody ?? { v: 1, player: "", map: "", e2: false, starfall: false, sfMode: null, unread: 0 };
    return { ...body, ageMs };
  }

  send(cmd: string, args: object, timeoutMs: number): Promise<CommandResult> {
    const run = this.chain.then(() => this.run(cmd, args, timeoutMs));
    this.chain = run.catch(() => undefined);
    return run;
  }

  private async run(cmd: string, args: object, timeoutMs: number): Promise<CommandResult> {
    if (!this.heartbeat()) return { ok: false, error: NOT_RESPONDING };

    const inbox = path.join(this.dir, "inbox");
    const outbox = path.join(this.dir, "outbox");
    fs.mkdirSync(inbox, { recursive: true });
    fs.mkdirSync(outbox, { recursive: true });
    removeOrphanAnswers(outbox);

    const id = randomUUID();
    const cmdFile = path.join(inbox, `${id}.json`);
    const tmp = path.join(inbox, `${id}.tmp`);
    fs.writeFileSync(tmp, JSON.stringify({ id, cmd, args }));
    fs.renameSync(tmp, cmdFile);

    const resultFile = path.join(outbox, `${id}.json`);
    const deadline = Date.now() + timeoutMs;
    while (Date.now() < deadline) {
      if (fs.existsSync(resultFile)) {
        let size = 0;
        try {
          size = fs.statSync(resultFile).size;
        } catch {
          // read below reports it
        }
        if (size > this.maxAnswerBytes) {
          fs.rmSync(resultFile, { force: true });
          return { ok: false, error: `GMod's answer was too big to be real (${size} bytes), so it was thrown away.` };
        }
        let body: any;
        try {
          body = JSON.parse(fs.readFileSync(resultFile, "utf8"));
        } catch (e) {
          fs.rmSync(resultFile, { force: true });
          return { ok: false, error: `CodingMate couldn't read GMod's answer (${(e as Error).message}). Try again.` };
        }
        fs.rmSync(resultFile, { force: true });
        if (body?.id !== id) return { ok: false, error: "GMod's answer didn't name the command it was sent for, so it was ignored." };
        return body.ok ? { ok: true, result: body.result } : { ok: false, error: String(body.error ?? "GMod sent an empty answer.") };
      }
      if (!this.heartbeat()) {
        fs.rmSync(cmdFile, { force: true });
        return { ok: false, error: NOT_RESPONDING };
      }
      await sleep(this.pollMs);
    }
    fs.rmSync(cmdFile, { force: true });
    return { ok: false, error: `GMod didn't answer within ${timeoutMs / 1000}s` };
  }
}
