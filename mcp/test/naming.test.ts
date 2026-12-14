import { test, expect } from "vitest";
import fs from "node:fs";
import path from "node:path";
import { execFileSync } from "node:child_process";

// The addon was called LiveChip before it became CodingMate. Players, AI apps and folders
// must never see the old name, so every shipped file is checked for it, in its path and text.
const root = path.join(import.meta.dirname, "..", "..");
const OLD = new RegExp(["live", "chip"].join("\\s*"), "i");
const BINARY = /\.(jpe?g|png|gma)$/i;
const THIS_FILE = "mcp/test/naming.test.ts";

function repoFiles(): string[] {
  // Tracked files plus new ones not yet added (but not ignored ones such as node_modules).
  const out = execFileSync("git", ["ls-files", "--cached", "--others", "--exclude-standard"], { cwd: root, encoding: "utf8" });
  return [...new Set(out.split("\n").map((f) => f.trim()).filter(Boolean))];
}

function leftovers(area: RegExp): string[] {
  return repoFiles()
    .filter((f) => area.test(f) && f !== THIS_FILE && fs.existsSync(path.join(root, f)))
    .filter((f) => OLD.test(f) || (!BINARY.test(f) && OLD.test(fs.readFileSync(path.join(root, f), "utf8"))))
    .sort();
}

const AREAS: Record<string, RegExp> = {
  addon: /^addon\//,
  scripts: /^scripts\//,
  mcp: /^mcp\//,
  docs: /^(README|SETUP)\.md$/,
  workshop: /^workshop\//,
};

test.each(Object.entries(AREAS))("no %s file uses the old name", (_area, re) => {
  expect(leftovers(re)).toEqual([]);
});
