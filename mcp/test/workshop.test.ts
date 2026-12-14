import { test, expect } from "vitest";
import fs from "node:fs";
import path from "node:path";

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
