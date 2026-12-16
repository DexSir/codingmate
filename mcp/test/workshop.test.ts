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

test("the moving thumbnail is one Steam takes: a 512×512 GIF under 1 MB", () => {
  const gif = fs.readFileSync(path.join(root, "workshop", "thumbnail.gif"));
  expect(gif.toString("latin1", 0, 6)).toBe("GIF89a");
  expect([gif.readUInt16LE(6), gif.readUInt16LE(8)]).toEqual([512, 512]);
  expect(gif.length).toBeLessThan(1024 * 1024);
});

test("an addon update leaves the moving thumbnail alone", () => {
  // gmpublish only takes JPEGs, so sending an icon would put the still one back.
  const publish = fs.readFileSync(path.join(root, "scripts", "publish-workshop.ps1"), "utf8");
  const update = publish.match(/@\('update'.*$/m)?.[0];
  expect(update, "the update command").toContain("-addon");
  expect(update).not.toContain("-icon");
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

// The pictures on the Workshop page are files in workshop/page/, loaded from GitHub.
const PAGE_BASE = "https://raw.githubusercontent.com/DexSir/codingmate/main/workshop/page/";
const description = () => fs.readFileSync(path.join(root, "workshop", "description.txt"), "utf8");

test("the description fits on Steam", () => {
  // Steam's limit is 8,000 characters, and it stores every line break as two.
  const stored = description().replace(/\r?\n/g, "\r\n");
  expect(Buffer.byteLength(stored, "utf8")).toBeLessThanOrEqual(7950);
});

test("every picture in the description exists and fits the page", () => {
  const urls = [...description().matchAll(/\[img\](.*?)\[\/img\]/gs)].map((m) => m[1]);
  expect(urls.length, "the banner, the strip, 6 headers, the dev picture and 3 recordings").toBeGreaterThanOrEqual(12);
  expect(new Set(urls).size, "no picture twice").toBe(urls.length);
  for (const url of urls) {
    expect(url.startsWith(PAGE_BASE), `${url} is in this repo`).toBe(true);
    const name = url.slice(PAGE_BASE.length);
    expect(name).toMatch(/^[a-z0-9-]+\.(png|gif)$/);
    const file = path.join(root, "workshop", "page", name);
    expect(fs.existsSync(file), `workshop/page/${name} exists`).toBe(true);
    if (name.endsWith(".gif")) {
      const gif = fs.readFileSync(file);
      expect(gif.toString("latin1", 0, 6), `${name} is a GIF`).toBe("GIF89a");
      expect(gif.readUInt16LE(6), `${name} is as wide as Steam shows it`).toBe(630);
      expect(gif.length, `${name} loads in a few seconds`).toBeLessThan(5 * 1024 * 1024);
      continue;
    }
    const png = fs.readFileSync(file);
    expect(png.toString("latin1", 1, 4), `${name} is a PNG`).toBe("PNG");
    expect(png.readUInt32BE(16), `${name} is twice as wide as Steam shows it`).toBe(1260);
    expect(png.length, `${name} loads fast`).toBeLessThan(400 * 1024);
  }
});

test("workshop/page/ holds no picture that the description doesn't use", () => {
  const files = fs.readdirSync(path.join(root, "workshop", "page")).filter((f) => /\.(png|gif|jpg)$/.test(f));
  expect(files.filter((f) => !description().includes(PAGE_BASE + f))).toEqual([]);
});

test("the description asks for feedback and says where to leave it", () => {
  const last = description().slice(description().indexOf(`${PAGE_BASE}header-feedback.gif`));
  expect(last, "bugs and ideas go to GitHub or the comments").toContain("[url=https://github.com/DexSir/codingmate/issues]");
  expect(last).toContain("comment");
  expect(last.match(/\[img\]|\[\/img\]/g), "it is the last section").toEqual(["[/img]"]);
});

test("the description speaks as one person: CodingMate has one creator", () => {
  expect(description().match(/\b(we|us|our|ours)\b/gi)).toBeNull();
});

test("the description's BBCode tags are all closed, in order", () => {
  const open: string[] = [];
  for (const [tag, slash, name] of description().matchAll(/\[(\/?)([a-z0-9]+|\*)(?:=[^\]]*)?\]/g)) {
    if (name === "*") expect(["list", "olist"], `${tag} is in a list`).toContain(open.at(-1));
    else if (slash) expect(open.pop(), `${tag} closes the last open tag`).toBe(name);
    else open.push(name);
  }
  expect(open, "tags left open").toEqual([]);
});

test("the setup download leaves the page's pictures out", () => {
  const lines = fs.readFileSync(path.join(root, ".gitattributes"), "utf8").split(/\r?\n/);
  expect(lines).toContain("workshop/page export-ignore");
  expect(lines).toContain("workshop/thumbnail* export-ignore");
});
