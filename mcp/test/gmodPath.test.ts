import { test, expect } from "vitest";
import path from "node:path";
import { findGmodDir, parseLibraryFolders } from "../src/gmodPath.ts";

const VDF_TWO_LIBS = String.raw`"libraryfolders"
{
	"0"
	{
		"path"		"C:\\Program Files (x86)\\Steam"
		"label"		""
		"apps"
		{
			"228980"		"441229871"
		}
	}
	"1"
	{
		"path"		"D:\\SteamLibrary"
		"label"		""
		"apps"
		{
			"4000"		"12345"
		}
	}
}`;

test("env override wins when it exists", () => {
  expect(
    findGmodDir({
      env: { CODINGMATE_GMOD_DIR: "D:/gm/garrysmod" },
      exists: (p) => p === "D:/gm/garrysmod" || p === path.join("D:/gm/garrysmod", "gameinfo.txt"),
      steamPath: () => null,
    }),
  ).toEqual({ dir: "D:/gm/garrysmod" });
});

test("env override that doesn't exist is an error, not silently ignored", () => {
  const r = findGmodDir({ env: { CODINGMATE_GMOD_DIR: "X:/nope" }, exists: () => false, steamPath: () => null });
  expect(r).toEqual({ error: expect.stringContaining("X:/nope") });
});

test("parses every library path from libraryfolders.vdf", () => {
  expect(parseLibraryFolders(VDF_TWO_LIBS)).toEqual(["C:\\Program Files (x86)\\Steam", "D:\\SteamLibrary"]);
});

test("finds GarrysMod in the second library", () => {
  const want = path.join("D:\\SteamLibrary", "steamapps", "common", "GarrysMod", "garrysmod");
  const vdfPath = path.join("C:/Steam", "steamapps", "libraryfolders.vdf");
  const r = findGmodDir({
    env: {},
    steamPath: () => "C:/Steam",
    exists: (p) => p === want || p === vdfPath,
    readText: (p) => {
      if (p === vdfPath) return VDF_TWO_LIBS;
      throw new Error("unexpected read " + p);
    },
  });
  expect(r).toEqual({ dir: want });
});

test("nothing found gives a how-to-fix error", () => {
  expect(findGmodDir({ env: {}, exists: () => false, steamPath: () => null, readText: () => "" })).toEqual({
    error: expect.stringContaining("CODINGMATE_GMOD_DIR"),
  });
});

test("env override at the GarrysMod folder above is taken down to garrysmod", () => {
  const root = "D:/gm/GarrysMod";
  const inner = path.join(root, "garrysmod");
  expect(
    findGmodDir({
      env: { CODINGMATE_GMOD_DIR: root },
      exists: (p) => p === root || p === inner || p === path.join(inner, "gameinfo.txt"),
      steamPath: () => null,
    }),
  ).toEqual({ dir: inner });
});

test("env override that isn't a garrysmod folder says so", () => {
  const r = findGmodDir({ env: { CODINGMATE_GMOD_DIR: "D:/stuff" }, exists: (p) => p === "D:/stuff", steamPath: () => null });
  expect(r).toEqual({ error: expect.stringContaining("isn't a garrysmod folder") });
});

const gmodUnder = (steam: string) => path.join(steam, "steamapps", "common", "GarrysMod", "garrysmod");
function onlyExists(dir: string) {
  return (p: string) => path.normalize(p) === path.normalize(dir);
}

test("macOS default Steam folder", () => {
  const dir = gmodUnder(path.join("/Users/p", "Library", "Application Support", "Steam"));
  expect(findGmodDir({ env: {}, platform: "darwin", home: "/Users/p", steamPath: () => null, exists: onlyExists(dir) })).toEqual({ dir });
});

test("Linux ~/.local/share/Steam", () => {
  const dir = gmodUnder(path.join("/home/p", ".local", "share", "Steam"));
  expect(findGmodDir({ env: {}, platform: "linux", home: "/home/p", steamPath: () => null, exists: onlyExists(dir) })).toEqual({ dir });
});

test("Linux ~/.steam/steam", () => {
  const dir = gmodUnder(path.join("/home/p", ".steam", "steam"));
  expect(findGmodDir({ env: {}, platform: "linux", home: "/home/p", steamPath: () => null, exists: onlyExists(dir) })).toEqual({ dir });
});

test("Linux Flatpak Steam", () => {
  const dir = gmodUnder(path.join("/home/p", ".var", "app", "com.valvesoftware.Steam", ".local", "share", "Steam"));
  expect(findGmodDir({ env: {}, platform: "linux", home: "/home/p", steamPath: () => null, exists: onlyExists(dir) })).toEqual({ dir });
});

test("Linux Snap Steam", () => {
  const dir = gmodUnder(path.join("/home/p", "snap", "steam", "common", ".local", "share", "Steam"));
  expect(findGmodDir({ env: {}, platform: "linux", home: "/home/p", steamPath: () => null, exists: onlyExists(dir) })).toEqual({ dir });
});

test("Windows default unchanged", () => {
  const dir = gmodUnder("C:/Program Files (x86)/Steam");
  expect(findGmodDir({ env: {}, platform: "win32", home: "C:/Users/p", steamPath: () => null, exists: onlyExists(dir) })).toEqual({ dir });
});
