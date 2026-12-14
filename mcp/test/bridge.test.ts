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
  const d = fs.mkdtempSync(path.join(os.tmpdir(), "codingmate-"));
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

test("an answer too big to be real is refused, not read", async () => {
  const dir = tempDir();
  fake(dir, () => ({ ok: true, result: { s: "x".repeat(5000) } }));
  const b = new Bridge(dir, { pollMs: 10, maxAnswerBytes: 1000 });
  const r = await b.send("read_code", {}, 2000);
  expect(r.ok).toBe(false);
  expect((r as { error: string }).error).toMatch(/too big/);
  expect(jsonFiles(path.join(dir, "outbox"))).toEqual([]);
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
    "GMod isn't responding: it's closed, loading or paused, or the server the player is on doesn't have the CodingMate addon. Start GMod with CodingMate (singleplayer, or a server that has it), then try again.",
  );
});

test("an unreadable answer is a clear error, not a crash, and is removed", async () => {
  const dir = tempDir();
  const inbox = path.join(dir, "inbox");
  const outbox = path.join(dir, "outbox");
  fs.mkdirSync(inbox, { recursive: true });
  fs.mkdirSync(outbox, { recursive: true });
  const beat = () => fs.writeFileSync(path.join(dir, "heartbeat.json"), JSON.stringify({ v: 1, player: "T", map: "m", e2: true, starfall: true, sfMode: "wire", unread: 0 }));
  beat();
  const b = new Bridge(dir, { pollMs: 10 });
  const pending = b.send("status", {}, 2000);
  // Play a broken GMod: answer with a file that isn't JSON.
  for (let i = 0; i < 100 && jsonFiles(inbox).length === 0; i++) await sleep(5);
  const id = jsonFiles(inbox)[0].replace(/\.json$/, "");
  fs.rmSync(path.join(inbox, `${id}.json`));
  fs.writeFileSync(path.join(outbox, `${id}.json`), "{not json");
  beat();
  const r = await pending;
  expect(r.ok).toBe(false);
  expect(r.ok ? "" : r.error).toContain("couldn't read GMod's answer");
  expect(jsonFiles(outbox)).toEqual([]);
});

test("old answers nobody is waiting for are cleaned up, fresh ones are left", async () => {
  const dir = tempDir();
  fake(dir, () => ({ ok: true, result: {} }));
  const outbox = path.join(dir, "outbox");
  const old = path.join(outbox, "late-answer.json");
  const fresh = path.join(outbox, "other-process.json");
  fs.writeFileSync(old, "{}");
  fs.writeFileSync(fresh, "{}");
  const twoMinutesAgo = new Date(Date.now() - 120_000);
  fs.utimesSync(old, twoMinutesAgo, twoMinutesAgo);
  const b = new Bridge(dir, { pollMs: 10 });
  expect((await b.send("status", {}, 2000)).ok).toBe(true);
  expect(fs.existsSync(old)).toBe(false);
  expect(fs.existsSync(fresh)).toBe(true);
});

test("a huge heartbeat file counts as no heartbeat, and isn't read", () => {
  const dir = tempDir();
  fs.writeFileSync(path.join(dir, "heartbeat.json"), JSON.stringify({ v: 1, player: "x".repeat(1_000_000) }));
  expect(new Bridge(dir).heartbeat()).toBeNull();
});

test("heartbeat text is cleaned and fields of the wrong type are ignored", () => {
  const dir = tempDir();
  fs.writeFileSync(path.join(dir, "heartbeat.json"), JSON.stringify({ v: 1, player: "De\u202Ex", map: 5, e2: "yes", unread: 2 }));
  const hb = new Bridge(dir).heartbeat();
  expect(hb).toMatchObject({ player: "Dex", map: "", e2: false, unread: 2 });
});

test("an answer that names another command is refused", async () => {
  const dir = tempDir();
  fake(dir, () => ({ ok: true, result: { pong: 1 }, id: "someone-else" }) as any);
  const b = new Bridge(dir, { pollMs: 10 });
  const r = await b.send("status", {}, 2000);
  expect(r.ok).toBe(false);
});
