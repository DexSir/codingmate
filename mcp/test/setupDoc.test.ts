import { test, expect } from "vitest";
import fs from "node:fs";
import path from "node:path";

// SETUP.md is what players' AI apps follow when they paste the robot's prompt.
const doc = () => fs.readFileSync(path.join(import.meta.dirname, "..", "..", "SETUP.md"), "utf8");

test("SETUP.md has every step an AI app needs", () => {
  const text = doc();
  for (const needed of [
    "https://github.com/DexSir/codingmate/archive/refs/heads/main.zip",
    "codingmate-main",
    "%LOCALAPPDATA%\\CodingMate",
    "~/Library/Application Support/CodingMate",
    "~/.local/share/codingmate",
    "npm install --omit=dev",
    "--check",
    "CodingMate is ready.",
    "claude mcp remove codingmate --scope user",
    'claude mcp add --scope user codingmate -- "<full path to node>"',
    "the full path to node",
    "CODINGMATE_GMOD_DIR",
    "open a new chat",
    "22.18",
  ]) {
    expect(text, `SETUP.md should mention ${needed}`).toContain(needed);
  }
});

test("Claude Code gets the environment variable after the server name", () => {
  const text = doc();
  // -e takes several values, so before the name it would swallow `codingmate` too.
  expect(text).toContain('claude mcp add --scope user codingmate -e CODINGMATE_GMOD_DIR=<folder> -- "<full path to node>"');
  expect(text).not.toContain("before `codingmate`");
});

test("a Node.js too old to run the check is still recognized", () => {
  expect(doc()).toContain('Unknown file extension ".ts"');
});

test("Node.js installs work without prompts and on Linux", () => {
  const text = doc();
  for (const needed of ["--accept-source-agreements", "--accept-package-agreements", "nodejs.org/en/download", "npm.cmd"]) {
    expect(text, `SETUP.md should mention ${needed}`).toContain(needed);
  }
});

test("the download blocks never leave a half install", () => {
  const text = doc();
  const ps = /```powershell\n([\s\S]*?)```/.exec(text)?.[1] ?? "";
  const sh = /```sh\n([\s\S]*?)```/.exec(text)?.[1] ?? "";
  expect(ps).toContain("$ErrorActionPreference = 'Stop'");
  // Download and extract first; the old folder goes only once the new one is ready.
  expect(ps.indexOf("Invoke-WebRequest")).toBeGreaterThan(-1);
  expect(ps.indexOf("Invoke-WebRequest")).toBeLessThan(ps.indexOf("Remove-Item -Recurse -Force $dir"));
  expect(sh).toContain("mktemp -d");
  expect(sh).toContain("uname");
  expect(sh).toContain("main.tar.gz");
  expect(sh.indexOf("curl")).toBeGreaterThan(-1);
  expect(sh.indexOf("curl")).toBeLessThan(sh.indexOf('rm -rf "$dir"'));
});

test("only CodingMate itself is pinned to the repo", () => {
  const text = doc();
  expect(text).toContain("CodingMate itself only comes from `github.com/DexSir/codingmate`");
  expect(text).not.toContain("Only download from");
});
