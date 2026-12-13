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
      env: { LIVECHIP_GMOD_DIR: "D:/gm/garrysmod" },
      exists: (p) => p === "D:/gm/garrysmod",
      steamPath: () => null,
    }),
  ).toEqual({ dir: "D:/gm/garrysmod" });
});

test("env override that doesn't exist is an error, not silently ignored", () => {
  const r = findGmodDir({ env: { LIVECHIP_GMOD_DIR: "X:/nope" }, exists: () => false, steamPath: () => null });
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
    error: expect.stringContaining("LIVECHIP_GMOD_DIR"),
  });
});
