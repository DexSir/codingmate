// Talks to the LiveChip GMod addon through files in garrysmod/data/livechip/.
import fs from "node:fs";
import path from "node:path";
import { randomUUID } from "node:crypto";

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
  "GMod isn't responding (closed, loading or paused). Start GMod with the LiveChip addon installed, then try again.";

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

export class Bridge implements BridgeLike {
  private readonly dir: string;
  private readonly pollMs: number;
  private readonly staleMs: number;
  private chain: Promise<unknown> = Promise.resolve();
  private lastBody: Omit<Heartbeat, "ageMs"> | null = null;

  constructor(livechipDataDir: string, opts: { pollMs?: number; staleMs?: number } = {}) {
    this.dir = livechipDataDir;
    this.pollMs = opts.pollMs ?? 50;
    this.staleMs = opts.staleMs ?? 3000;
  }

  heartbeat(): Heartbeat | null {
    const file = path.join(this.dir, "heartbeat.json");
    let ageMs: number;
    try {
      ageMs = Math.max(0, Date.now() - fs.statSync(file).mtimeMs);
    } catch {
      return null;
    }
    if (ageMs > this.staleMs) return null;
    try {
      this.lastBody = JSON.parse(fs.readFileSync(file, "utf8"));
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

    const id = randomUUID();
    const cmdFile = path.join(inbox, `${id}.json`);
    const tmp = path.join(inbox, `${id}.tmp`);
    fs.writeFileSync(tmp, JSON.stringify({ id, cmd, args }));
    fs.renameSync(tmp, cmdFile);

    const resultFile = path.join(outbox, `${id}.json`);
    const deadline = Date.now() + timeoutMs;
    while (Date.now() < deadline) {
      if (fs.existsSync(resultFile)) {
        const body = JSON.parse(fs.readFileSync(resultFile, "utf8"));
        fs.rmSync(resultFile, { force: true });
        return body.ok ? { ok: true, result: body.result } : { ok: false, error: String(body.error) };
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
