import { test, expect, afterEach } from "vitest";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawnSync } from "node:child_process";
import { nodeVersionOk, runCheck } from "../src/check.ts";

const cleanups: (() => void)[] = [];
afterEach(() => {
  while (cleanups.length) cleanups.pop()!();
});

function tempDir(): string {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), "codingmate-check-"));
  cleanups.push(() => fs.rmSync(d, { recursive: true, force: true }));
  return d;
}

test("node version floor", () => {
  expect(nodeVersionOk("22.17.1")).toBe(false);
  expect(nodeVersionOk("23.5.0")).toBe(false);
  expect(nodeVersionOk("22.18.0")).toBe(true);
  expect(nodeVersionOk("23.6.0")).toBe(true);
  expect(nodeVersionOk("24.0.0")).toBe(true);
  expect(nodeVersionOk("26.6.0")).toBe(true);
});

test("ready when GMod's folder is found", () => {
  const r = runCheck({ nodeVersion: "24.1.0", findGmod: () => ({ dir: "X/garrysmod" }), heartbeatAgeMs: () => null });
  expect(r.ok).toBe(true);
  expect(r.lines).toEqual([
    "Node.js 24.1.0: OK",
    "Garry's Mod: found at X/garrysmod",
    "GMod with CodingMate: not running right now (that's fine during setup)",
    "CodingMate is ready.",
  ]);
});

test("running GMod is reported", () => {
  const r = runCheck({ nodeVersion: "24.1.0", findGmod: () => ({ dir: "X/garrysmod" }), heartbeatAgeMs: () => 500 });
  expect(r.lines[2]).toBe("GMod with CodingMate: running now");
});

test("old Node fails with the fix", () => {
  const r = runCheck({ nodeVersion: "20.11.0", findGmod: () => ({ dir: "X/garrysmod" }), heartbeatAgeMs: () => null });
  expect(r.ok).toBe(false);
  expect(r.lines[0]).toBe("Node.js 20.11.0 is too old: CodingMate needs 22.18 or newer. Install the current LTS version.");
  expect(r.lines.at(-1)).toBe("CodingMate is not ready: fix the line above.");
});

test("missing GMod fails with its error", () => {
  const r = runCheck({
    nodeVersion: "24.1.0",
    findGmod: () => ({ error: "Couldn't find Garry's Mod. …" }),
    heartbeatAgeMs: () => null,
  });
  expect(r.ok).toBe(false);
  expect(r.lines[1]).toBe("Garry's Mod: Couldn't find Garry's Mod. …");
});

test("the real command", () => {
  const gmod = path.join(tempDir(), "garrysmod");
  fs.mkdirSync(gmod, { recursive: true });
  fs.writeFileSync(path.join(gmod, "gameinfo.txt"), "");
  const entry = path.join(import.meta.dirname, "..", "src", "index.ts");

  const good = spawnSync(process.execPath, [entry, "--check"], {
    env: { ...process.env, CODINGMATE_GMOD_DIR: gmod },
    encoding: "utf8",
    timeout: 15_000,
  });
  expect(good.status).toBe(0);
  expect(good.stdout).toContain("CodingMate is ready.");

  const bad = spawnSync(process.execPath, [entry, "--check"], {
    env: { ...process.env, CODINGMATE_GMOD_DIR: path.join(gmod, "nope") },
    encoding: "utf8",
    timeout: 15_000,
  });
  expect(bad.status).toBe(1);
}, 20_000);
