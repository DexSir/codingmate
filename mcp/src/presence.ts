// Tells the game that an AI app is connected: while this server runs it keeps
// garrysmod/data/codingmate/ai/<pid>.json fresh. The addon's robot reads these files.
import fs from "node:fs";
import path from "node:path";

const FRIENDLY: Record<string, string> = {
  "claude-code": "Claude Code",
  "claude-ai": "Claude",
};

/** The name the robot shows for an MCP client name (from the MCP handshake). */
export function friendlyAppName(client: string | undefined): string {
  if (!client) return "an AI app";
  return FRIENDLY[client] ?? client;
}

/** Deletes presence files nobody has refreshed for a while (a server that was killed). */
export function sweepStalePresence(aiDir: string, maxAgeMs = 60_000, now: () => number = Date.now): void {
  let names: string[];
  try {
    names = fs.readdirSync(aiDir);
  } catch {
    return;
  }
  for (const name of names) {
    if (!name.endsWith(".json")) continue;
    const full = path.join(aiDir, name);
    try {
      if (now() - fs.statSync(full).mtimeMs > maxAgeMs) fs.rmSync(full, { force: true });
    } catch {
      // gone already
    }
  }
}

export class Presence {
  private readonly aiDir: string;
  private readonly file: string;
  private readonly tmp: string;
  private readonly intervalMs: number;
  private readonly now: () => number;
  private readonly clientFn: (() => string | undefined) | undefined;
  private client: string | undefined;
  private timer: ReturnType<typeof setInterval> | null = null;

  /** `client` is asked for the app's name on every write (the MCP handshake may finish later). */
  constructor(
    aiDir: string,
    opts: { intervalMs?: number; pid?: number; now?: () => number; client?: () => string | undefined } = {},
  ) {
    this.aiDir = aiDir;
    this.clientFn = opts.client;
    const pid = opts.pid ?? process.pid;
    this.file = path.join(aiDir, `${pid}.json`);
    this.tmp = path.join(aiDir, `${pid}.tmp`);
    this.intervalMs = opts.intervalMs ?? 2000;
    this.now = opts.now ?? Date.now;
  }

  setClient(raw: string | undefined): void {
    this.client = raw;
    this.refresh();
  }

  /** Writes the file now instead of at the next tick. */
  refresh(): void {
    if (this.timer) this.write();
  }

  start(): void {
    if (this.timer) return;
    this.write();
    this.timer = setInterval(() => this.write(), this.intervalMs);
    this.timer.unref();
  }

  stop(): void {
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
    // Runs while the process exits: a file GMod is reading right now must not crash that.
    for (const f of [this.file, this.tmp]) {
      try {
        fs.rmSync(f, { force: true });
      } catch {
        // The startup sweep removes it later.
      }
    }
  }

  private write(): void {
    const raw = this.clientFn?.() ?? this.client;
    const body = { v: 1, app: friendlyAppName(raw), client: raw ?? "", at: this.now() };
    try {
      fs.mkdirSync(this.aiDir, { recursive: true });
      fs.writeFileSync(this.tmp, JSON.stringify(body));
      fs.renameSync(this.tmp, this.file);
    } catch {
      // GMod may be reading the file right now; the next tick writes it again.
    }
  }
}
