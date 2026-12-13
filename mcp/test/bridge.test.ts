import { test, expect, afterEach } from "vitest";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { Bridge, NOT_RESPONDING } from "../src/bridge.ts";
import { startFakeGmod, type FakeGmod } from "./fakeGmod.ts";

const cleanups: (() => void)[] = [];
afterEach(() => {
  while (cleanups.length) cleanups.pop()!();
});

function tempDir(): string {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), "livechip-"));
  cleanups.push(() => fs.rmSync(d, { recursive: true, force: true }));
  return d;
}
function fake(dir: string, ...rest: Parameters<typeof startFakeGmod> extends [any, ...infer R] ? R : never): FakeGmod {
  const g = startFakeGmod(dir, ...rest);
  cleanups.push(() => g.stop());
  return g;
}
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const jsonFiles = (d: string) => (fs.existsSync(d) ? fs.readdirSync(d).filter((f) => f.endsWith(".json")) : []);

test("round trip", async () => {
  const dir = tempDir();
  fake(dir, () => ({ ok: true, result: { pong: 1 } }));
  const b = new Bridge(dir, { pollMs: 10 });
  expect(await b.send("status", {}, 2000)).toEqual({ ok: true, result: { pong: 1 } });
  expect(jsonFiles(path.join(dir, "inbox"))).toEqual([]);
  expect(jsonFiles(path.join(dir, "outbox"))).toEqual([]);
});

test("atomic write: GMod never sees a half-written command", async () => {
  const dir = tempDir();
  const g = fake(dir, () => ({ ok: true, result: {} }));
  const b = new Bridge(dir, { pollMs: 5 });
  const big = "x".repeat(200_000);
  for (let i = 0; i < 10; i++) await b.send("write_code", { code: big }, 2000);
  expect(g.seen.length).toBe(10);
  expect(g.parseFailures).toBe(0);
});

test("serialized: one command in flight, answers in order", async () => {
  const dir = tempDir();
  const g = fake(dir, async (cmd) => {
    if (cmd === "first") await sleep(150);
    return { ok: true, result: { cmd } };
  });
  const b = new Bridge(dir, { pollMs: 10 });
  const order: string[] = [];
  const p1 = b.send("first", {}, 2000).then((r) => order.push((r as any).result.cmd));
  const p2 = b.send("second", {}, 2000).then((r) => order.push((r as any).result.cmd));
  await Promise.all([p1, p2]);
  expect(order).toEqual(["first", "second"]);
  expect(g.maxSimultaneous).toBe(1);
});

test("timeout removes the command and says so", async () => {
  const dir = tempDir();
  fake(dir, () => "noreply");
  const b = new Bridge(dir, { pollMs: 10 });
  expect(await b.send("status", {}, 300)).toEqual({ ok: false, error: "GMod didn't answer within 0.3s" });
  expect(jsonFiles(path.join(dir, "inbox"))).toEqual([]);
});

test("stale heartbeat answers at once and writes nothing", async () => {
  const dir = tempDir();
  fs.writeFileSync(path.join(dir, "heartbeat.json"), JSON.stringify({ v: 1, player: "x", map: "m", e2: true, starfall: true, sfMode: null, unread: 0 }));
  const old = new Date(Date.now() - 5000);
  fs.utimesSync(path.join(dir, "heartbeat.json"), old, old);
  const b = new Bridge(dir, { pollMs: 10 });
  const t0 = Date.now();
  expect(await b.send("status", {}, 2000)).toEqual({ ok: false, error: NOT_RESPONDING });
  expect(Date.now() - t0).toBeLessThan(200);
  expect(jsonFiles(path.join(dir, "inbox"))).toEqual([]);
  expect(b.heartbeat()).toBeNull();
});

test("missing heartbeat is not responding", async () => {
  const dir = tempDir();
  const b = new Bridge(dir, { pollMs: 10 });
  expect(await b.send("status", {}, 2000)).toEqual({ ok: false, error: NOT_RESPONDING });
  expect(b.heartbeat()).toBeNull();
});

test("heartbeat() returns the body plus its age", () => {
  const dir = tempDir();
  fake(dir, () => "noreply");
  const hb = new Bridge(dir).heartbeat();
  expect(hb).toMatchObject({ v: 1, player: "Tester", map: "gm_test", e2: true, starfall: true, sfMode: "wire", unread: 0 });
  expect(hb!.ageMs).toBeGreaterThanOrEqual(0);
  expect(hb!.ageMs).toBeLessThan(3000);
});

test("NOT_RESPONDING text is exact", () => {
  expect(NOT_RESPONDING).toBe(
    "GMod isn't responding (closed, loading or paused). Start GMod with the LiveChip addon installed, then try again.",
  );
});
