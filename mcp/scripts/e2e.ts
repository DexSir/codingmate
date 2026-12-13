// Live end-to-end checks against the real game: node scripts/e2e.ts <scenario>
import path from "node:path";
import { Bridge } from "../src/bridge.ts";
import { findGmodDir } from "../src/gmodPath.ts";

type Scenario = (b: Bridge) => Promise<string>;

class Fail extends Error {}
export function check(cond: unknown, msg: string): asserts cond {
  if (!cond) throw new Fail(msg);
}
export async function must(b: Bridge, cmd: string, args: object, timeoutMs = 10_000): Promise<any> {
  const r = await b.send(cmd, args, timeoutMs);
  if (!r.ok) throw new Fail(`${cmd} failed: ${r.error}`);
  return r.result;
}

export const scenarios: Record<string, Scenario> = {
  async status(b) {
    const hb = b.heartbeat();
    check(hb, "no fresh heartbeat");
    check(hb.ageMs < 3000, `heartbeat is ${hb.ageMs} ms old`);
    const s = await must(b, "status", {});
    check(s.player, "status has no player");
    check(s.editors && s.editors.e2 && s.editors.starfall, "status has no editors block");
    return `player ${s.player}, map ${s.map}, heartbeat age ${hb.ageMs} ms`;
  },
};

const isMain = process.argv[1] && path.resolve(process.argv[1]) === path.resolve(new URL(import.meta.url).pathname.replace(/^\/(\w:)/, "$1"));
if (isMain) {
  const name = process.argv[2];
  const found = findGmodDir();
  if (!("dir" in found)) {
    console.log(`FAIL setup: ${found.error}`);
    process.exit(1);
  }
  const bridge = new Bridge(path.join(found.dir, "data", "livechip"));
  const names = name ? [name] : Object.keys(scenarios);
  let failed = 0;
  for (const n of names) {
    const s = scenarios[n];
    if (!s) {
      console.log(`FAIL ${n}: no such scenario`);
      failed++;
      continue;
    }
    try {
      console.log(`PASS ${n} (${await s(bridge)})`);
    } catch (e) {
      console.log(`FAIL ${n}: ${(e as Error).message}`);
      failed++;
    }
  }
  process.exit(failed ? 1 : 0);
}
