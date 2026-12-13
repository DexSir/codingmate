import fs from "node:fs";
import path from "node:path";
import { spawnSync } from "node:child_process";

export type GmodDirResult = { dir: string } | { error: string };

export interface GmodPathDeps {
  env?: Record<string, string | undefined>;
  steamPath?: () => string | null;
  exists?: (p: string) => boolean;
  readText?: (p: string) => string;
}

const DEFAULT_STEAM = "C:/Program Files (x86)/Steam";

const NOT_FOUND =
  "Couldn't find Garry's Mod. Set LIVECHIP_GMOD_DIR to your garrysmod folder " +
  "(…/steamapps/common/GarrysMod/garrysmod) in the MCP server's environment.";

/** Reads Steam's install folder from the Windows registry, or null if it can't. */
export function readSteamPathFromRegistry(): string | null {
  if (process.platform !== "win32") return null;
  try {
    const r = spawnSync("reg", ["query", "HKCU\\Software\\Valve\\Steam", "/v", "SteamPath"], {
      encoding: "utf8",
      windowsHide: true,
    });
    const m = /SteamPath\s+REG_SZ\s+(.+)/.exec(r.stdout ?? "");
    return m ? m[1].trim() : null;
  } catch {
    return null;
  }
}

/** Every "path" entry in Steam's libraryfolders.vdf, with VDF escapes undone. */
export function parseLibraryFolders(vdf: string): string[] {
  const out: string[] = [];
  const re = /"path"\s+"((?:[^"\\]|\\.)*)"/g;
  for (let m = re.exec(vdf); m; m = re.exec(vdf)) {
    out.push(m[1].replace(/\\(.)/g, "$1"));
  }
  return out;
}

export function findGmodDir(deps: GmodPathDeps = {}): GmodDirResult {
  const env = deps.env ?? process.env;
  const exists = deps.exists ?? ((p: string) => fs.existsSync(p));
  const readText = deps.readText ?? ((p: string) => fs.readFileSync(p, "utf8"));
  const steamPath = deps.steamPath ?? readSteamPathFromRegistry;

  const override = env.LIVECHIP_GMOD_DIR;
  if (override) {
    if (!exists(override)) return { error: `LIVECHIP_GMOD_DIR points to ${override}, which doesn't exist.` };
    if (exists(path.join(override, "gameinfo.txt"))) return { dir: override };
    // Pointed at the GarrysMod folder above it: use the garrysmod folder inside.
    const inner = path.join(override, "garrysmod");
    if (exists(path.join(inner, "gameinfo.txt"))) return { dir: inner };
    return {
      error: `LIVECHIP_GMOD_DIR points to ${override}, which isn't a garrysmod folder (it should hold gameinfo.txt, like …/steamapps/common/GarrysMod/garrysmod).`,
    };
  }

  const roots = [steamPath(), DEFAULT_STEAM].filter((r): r is string => !!r);
  const libraries: string[] = [...roots];
  for (const root of roots) {
    const vdf = path.join(root, "steamapps", "libraryfolders.vdf");
    if (!exists(vdf)) continue;
    try {
      libraries.push(...parseLibraryFolders(readText(vdf)));
    } catch {
      // unreadable vdf: keep looking in the other places
    }
  }

  const seen = new Set<string>();
  for (const lib of libraries) {
    const dir = path.join(lib, "steamapps", "common", "GarrysMod", "garrysmod");
    const key = dir.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    if (exists(dir)) return { dir };
  }
  return { error: NOT_FOUND };
}
