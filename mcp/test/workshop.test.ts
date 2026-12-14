import { test, expect } from "vitest";
import fs from "node:fs";
import path from "node:path";
import { execFileSync } from "node:child_process";

// What gets uploaded to the Steam Workshop lives in workshop/ and addon/addon.json.
const root = path.join(import.meta.dirname, "..", "..");

/** The start-of-frame header of a JPEG: which kind it is, its size and its color sampling. */
function jpegFrame(buf: Buffer) {
  expect(buf.readUInt16BE(0), "starts like a JPEG").toBe(0xffd8);
  const kinds: number[] = [];
  let frame: { width: number; height: number; sampling: number[] } | null = null;
  let i = 2;
  while (i + 4 <= buf.length) {
    if (buf[i] !== 0xff) throw new Error(`no marker at byte ${i}`);
    const marker = buf[i + 1];
    if (marker === 0xd9 || marker === 0xda) break; // end of image, or the image data starts
    const len = buf.readUInt16BE(i + 2);
    if (marker >= 0xc0 && marker <= 0xcf && marker !== 0xc4 && marker !== 0xc8 && marker !== 0xcc) {
      kinds.push(marker);
      const n = buf[i + 9];
      const sampling: number[] = [];
      for (let c = 0; c < n; c++) sampling.push(buf[i + 10 + c * 3 + 1]);
      frame = { height: buf.readUInt16BE(i + 5), width: buf.readUInt16BE(i + 7), sampling };
    }
    i += 2 + len;
  }
  return { kinds, frame };
}

test("the thumbnail is a 512×512 baseline JPEG with 4:2:0 color", () => {
  const { kinds, frame } = jpegFrame(fs.readFileSync(path.join(root, "workshop", "thumbnail.jpg")));
  expect(kinds, "one baseline frame (SOF0), not progressive").toEqual([0xc0]);
  expect(frame).toEqual({ width: 512, height: 512, sampling: [0x22, 0x11, 0x11] });
});

test("addon.json has the Workshop title, type and tags", () => {
  const meta = JSON.parse(fs.readFileSync(path.join(root, "addon", "addon.json"), "utf8"));
  expect(meta.title).toBe("CodingMate – AI coder for E2 & Starfall");
  expect(meta.type).toBe("tool");
  expect(meta.tags).toEqual(["build", "fun"]);
  // Players don't need the in-game self-tests.
  expect(meta.ignore).toContain("lua/codingmate/tests/*");
});

test("the description covers what players need", () => {
  const text = fs.readFileSync(path.join(root, "workshop", "description.txt"), "utf8");
  for (const needed of ["Wiremod", "StarfallEx", "github.com/DexSir/codingmate", "Claude Code", "codingmate_icon", "singleplayer"]) {
    expect(text, `the description should mention ${needed}`).toContain(needed);
  }
  // Not tested with ChatGPT yet, so the page must not claim it.
  expect(text).not.toContain("ChatGPT");
});

// What gmpublish.exe prints for a first upload. Steam's DLL logs the uploader's own
// SteamID64 before gmpublish's lines; the strings are the ones inside the two binaries.
const STEAM_LINE = "SteamInternal_SetMinidumpSteamID:  Caching Steam ID:  76561198012345678 [API loaded no]";
const CREATED = [
  "Garry's Mod Workshop Publisher 1.2",
  STEAM_LINE,
  "Creating new item...",
  "Success! Your new item ID is 3412345678!",
  "It is located at http://steamcommunity.com/sharedfiles/filedetails/?id=3412345678",
].join("\n");
const REFUSED = [
  "Garry's Mod Workshop Publisher 1.2",
  STEAM_LINE,
  "Item creation failed! You must agree to Workshop ToS before you can publish content.",
].join("\n");

function newWorkshopId(output: string): string {
  const script = path.join(root, "scripts", "gmpublish-output.ps1").replace(/'/g, "''");
  return execFileSync("powershell", ["-NoProfile", "-ExecutionPolicy", "Bypass", "-Command",
    `. '${script}'; Get-NewWorkshopId $env:CM_GMPUBLISH_OUTPUT`],
    { env: { ...process.env, CM_GMPUBLISH_OUTPUT: output }, encoding: "utf8" }).trim();
}

test.skipIf(process.platform !== "win32")("a first upload saves the new item's id, not the uploader's Steam ID", () => {
  expect(newWorkshopId(CREATED)).toBe("3412345678");
  expect(newWorkshopId(REFUSED), "a refused upload has no id").toBe("");
});

test("the description doesn't claim the AI can't run any Lua (Starfall chips are Lua)", () => {
  const text = fs.readFileSync(path.join(root, "workshop", "description.txt"), "utf8");
  expect(text).not.toContain("can't run Lua");
  expect(text, "the same wording as the README").toContain('no "run any Lua" tool');
});
