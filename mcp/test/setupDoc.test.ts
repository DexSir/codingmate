import { test, expect } from "vitest";
import fs from "node:fs";
import path from "node:path";

// SETUP.md is what players' AI apps follow when they paste the robot's prompt.
const doc = () => fs.readFileSync(path.join(import.meta.dirname, "..", "..", "SETUP.md"), "utf8");

test("SETUP.md has every step an AI app needs", () => {
  const text = doc();
  for (const needed of [
    "https://github.com/DexSir/livechip/archive/refs/heads/main.zip",
    "%LOCALAPPDATA%\\LiveChip",
    "~/Library/Application Support/LiveChip",
    "~/.local/share/livechip",
    "npm install --omit=dev",
    "--check",
    "LiveChip is ready.",
    "claude mcp remove livechip --scope user",
    'claude mcp add --scope user livechip -- "<full path to node>"',
    "the full path to node",
    "LIVECHIP_GMOD_DIR",
    "open a new chat",
    "22.18",
  ]) {
    expect(text, `SETUP.md should mention ${needed}`).toContain(needed);
  }
});
