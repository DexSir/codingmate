import { test, expect, afterEach } from "vitest";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawn } from "node:child_process";
import { Presence, friendlyAppName, sweepStalePresence } from "../src/presence.ts";

const cleanups: (() => void)[] = [];
afterEach(() => {
  while (cleanups.length) cleanups.pop()!();
});

function tempDir(): string {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), "codingmate-presence-"));
  cleanups.push(() => fs.rmSync(d, { recursive: true, force: true }));
  return d;
}
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const readJson = (f: string) => JSON.parse(fs.readFileSync(f, "utf8"));

async function waitFor(check: () => boolean, ms: number): Promise<boolean> {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    if (check()) return true;
    await sleep(50);
  }
  return check();
}

test("friendly names", () => {
  expect(friendlyAppName("claude-code")).toBe("Claude Code");
  expect(friendlyAppName("claude-ai")).toBe("Claude");
  expect(friendlyAppName("cursor-vscode")).toBe("cursor-vscode");
  expect(friendlyAppName(undefined)).toBe("an AI app");
});

test("writes ai/<pid>.json and refreshes it", async () => {
  const dir = path.join(tempDir(), "ai");
  const p = new Presence(dir, { intervalMs: 20, pid: 4242 });
  cleanups.push(() => p.stop());
  p.setClient("claude-code");
  p.start();
  const file = path.join(dir, "4242.json");
  expect(fs.existsSync(file)).toBe(true);
  const first = readJson(file);
  expect(first).toMatchObject({ v: 1, app: "Claude Code", client: "claude-code" });
  expect(typeof first.at).toBe("number");
  await sleep(60);
  expect(readJson(file).at).toBeGreaterThan(first.at);
});

test("the app name is asked for on every write", async () => {
  const dir = tempDir();
  let name: string | undefined;
  const p = new Presence(dir, { intervalMs: 20, pid: 9, client: () => name });
  cleanups.push(() => p.stop());
  p.start();
  expect(readJson(path.join(dir, "9.json")).app).toBe("an AI app");
  name = "claude-ai";
  await sleep(60);
  expect(readJson(path.join(dir, "9.json")).app).toBe("Claude");
});

test("creates the ai folder if it's missing", () => {
  const dir = path.join(tempDir(), "nested", "ai");
  expect(fs.existsSync(dir)).toBe(false);
  const p = new Presence(dir, { pid: 7 });
  cleanups.push(() => p.stop());
  p.start();
  expect(fs.existsSync(dir)).toBe(true);
});

test("stop() deletes only its own file", () => {
  const dir = tempDir();
  const a = new Presence(dir, { pid: 1 });
  const b = new Presence(dir, { pid: 2 });
  cleanups.push(() => b.stop());
  a.start();
  b.start();
  a.stop();
  expect(fs.existsSync(path.join(dir, "1.json"))).toBe(false);
  expect(fs.existsSync(path.join(dir, "2.json"))).toBe(true);
});

test("stop() never throws, even when the file can't be removed", () => {
  const dir = tempDir();
  const p = new Presence(dir, { pid: 3 });
  // A folder where the file should be makes removing it fail, like a file GMod holds open on Windows.
  fs.mkdirSync(path.join(dir, "3.json", "x"), { recursive: true });
  expect(() => p.stop()).not.toThrow();
});

test("sweep removes files older than 60 s", () => {
  const dir = tempDir();
  const old = path.join(dir, "old.json");
  const fresh = path.join(dir, "new.json");
  fs.writeFileSync(old, "{}");
  fs.writeFileSync(fresh, "{}");
  const past = new Date(Date.now() - 61_000);
  fs.utimesSync(old, past, past);
  sweepStalePresence(dir);
  expect(fs.readdirSync(dir)).toEqual(["new.json"]);
});

test("the real server writes its file and removes it on exit", async () => {
  const gmod = path.join(tempDir(), "garrysmod");
  fs.mkdirSync(gmod, { recursive: true });
  fs.writeFileSync(path.join(gmod, "gameinfo.txt"), "");
  const entry = path.join(import.meta.dirname, "..", "src", "index.ts");
  const child = spawn(process.execPath, [entry], {
    env: { ...process.env, CODINGMATE_GMOD_DIR: gmod },
    stdio: ["pipe", "pipe", "pipe"],
  });
  const exited = new Promise<void>((r) => child.on("exit", () => r()));
  let replied = false;
  child.stdout.on("data", (d) => {
    if (String(d).includes('"id":1')) replied = true;
  });
  cleanups.push(() => child.kill());
  child.stdin.write(
    JSON.stringify({
      jsonrpc: "2.0",
      id: 1,
      method: "initialize",
      params: { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "claude-code", version: "1" } },
    }) + "\n",
  );
  // Like a real app: send "initialized" only after the server answered "initialize".
  await waitFor(() => replied, 3000);
  child.stdin.write(JSON.stringify({ jsonrpc: "2.0", method: "notifications/initialized" }) + "\n");

  const file = path.join(gmod, "data", "codingmate", "ai", `${child.pid}.json`);
  const named = await waitFor(() => fs.existsSync(file) && readJson(file).app === "Claude Code", 3000);
  expect(named).toBe(true);

  child.stdin.end();
  const gone = await Promise.race([exited.then(() => true), sleep(3000).then(() => false)]);
  expect(gone).toBe(true);
  expect(fs.existsSync(file)).toBe(false);
}, 10_000);
