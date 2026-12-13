// Test helper: behaves like the GMod client side of the shared-folder protocol.
import fs from "node:fs";
import path from "node:path";

export type FakeAnswer = { ok: true; result: unknown } | { ok: false; error: string } | "noreply";
export type FakeHandler = (cmd: string, args: any) => FakeAnswer | Promise<FakeAnswer>;

export interface FakeGmod {
  seen: { cmd: string; args: any }[];
  parseFailures: number;
  maxSimultaneous: number;
  stop(): void;
}

export function startFakeGmod(dir: string, handler: FakeHandler, opts: { heartbeat?: boolean } = {}): FakeGmod {
  const inbox = path.join(dir, "inbox");
  const outbox = path.join(dir, "outbox");
  fs.mkdirSync(inbox, { recursive: true });
  fs.mkdirSync(outbox, { recursive: true });
  const state: FakeGmod = { seen: [], parseFailures: 0, maxSimultaneous: 0, stop };
  const handled = new Set<string>();
  let busy = false;

  const writeHeartbeat = () => {
    if (opts.heartbeat === false) return;
    fs.writeFileSync(
      path.join(dir, "heartbeat.json"),
      JSON.stringify({ v: 1, player: "Tester", map: "gm_test", e2: true, starfall: true, sfMode: "wire", unread: 0 }),
    );
  };
  writeHeartbeat();

  const poll = async () => {
    const files = fs.readdirSync(inbox).filter((f) => f.endsWith(".json"));
    state.maxSimultaneous = Math.max(state.maxSimultaneous, files.length);
    if (busy) return;
    for (const f of files) {
      if (handled.has(f)) continue;
      handled.add(f);
      const full = path.join(inbox, f);
      let msg: any;
      try {
        msg = JSON.parse(fs.readFileSync(full, "utf8"));
      } catch {
        state.parseFailures++;
        continue;
      }
      state.seen.push({ cmd: msg.cmd, args: msg.args });
      busy = true;
      const answer = await handler(msg.cmd, msg.args);
      busy = false;
      try { fs.unlinkSync(full); } catch { /* bridge may have removed it */ }
      if (answer === "noreply") return;
      const part = path.join(outbox, `${msg.id}.part.txt`);
      fs.writeFileSync(part, JSON.stringify({ id: msg.id, ...answer }));
      fs.renameSync(part, path.join(outbox, `${msg.id}.json`));
      return;
    }
  };

  const pollTimer = setInterval(() => { void poll(); }, 10);
  const hbTimer = setInterval(writeHeartbeat, 200);
  function stop() {
    clearInterval(pollTimer);
    clearInterval(hbTimer);
  }
  return state;
}
