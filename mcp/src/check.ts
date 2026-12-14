// `node src/index.ts --check`: lets an AI app confirm a CodingMate install works, in plain lines.
import fs from "node:fs";
import path from "node:path";
import { findGmodDir, type GmodDirResult } from "./gmodPath.ts";

/** Node can run CodingMate's TypeScript directly from 22.18 (22 line), 23.6 (23 line) and any 24+. */
export function nodeVersionOk(version: string): boolean {
  const [major, minor] = version.replace(/^v/, "").split(".").map((n) => Number.parseInt(n, 10));
  if (!Number.isFinite(major)) return false;
  if (major >= 24) return true;
  if (major === 23) return (minor ?? 0) >= 6;
  if (major === 22) return (minor ?? 0) >= 18;
  return false;
}

export interface CheckDeps {
  nodeVersion?: string;
  findGmod?: () => GmodDirResult;
  heartbeatAgeMs?: (dataDir: string) => number | null;
}

// The addon rewrites heartbeat.json every second while GMod runs with CodingMate.
const RUNNING_MS = 3000;

function defaultHeartbeatAgeMs(dataDir: string): number | null {
  try {
    return Math.max(0, Date.now() - fs.statSync(path.join(dataDir, "codingmate", "heartbeat.json")).mtimeMs);
  } catch {
    return null;
  }
}

export function runCheck(deps: CheckDeps = {}): { ok: boolean; lines: string[] } {
  const version = deps.nodeVersion ?? process.versions.node;
  const findGmod = deps.findGmod ?? findGmodDir;
  const heartbeatAgeMs = deps.heartbeatAgeMs ?? defaultHeartbeatAgeMs;
  const lines: string[] = [];

  const nodeOk = nodeVersionOk(version);
  lines.push(
    nodeOk
      ? `Node.js ${version}: OK`
      : `Node.js ${version} is too old: CodingMate needs 22.18 or newer. Install the current LTS version.`,
  );

  const found = findGmod();
  const gmodOk = "dir" in found;
  lines.push("dir" in found ? `Garry's Mod: found at ${found.dir}` : `Garry's Mod: ${found.error}`);

  if ("dir" in found) {
    const age = heartbeatAgeMs(path.join(found.dir, "data"));
    lines.push(
      age !== null && age < RUNNING_MS
        ? "GMod with CodingMate: running now"
        : "GMod with CodingMate: not running right now (that's fine during setup)",
    );
  }

  const ok = nodeOk && gmodOk;
  lines.push(ok ? "CodingMate is ready." : "CodingMate is not ready: fix the line above.");
  return { ok, lines };
}
