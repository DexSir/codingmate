// Live end-to-end checks against the real game: node scripts/e2e.ts <scenario>
import fs from "node:fs";
import path from "node:path";
import { spawn } from "node:child_process";
import { Bridge } from "../src/bridge.ts";
import { findGmodDir } from "../src/gmodPath.ts";
import { computeEditOps, normalizeCode } from "../src/diff.ts";
import { typingDurationMs } from "../src/pacing.ts";
import { createTools } from "../src/tools.ts";

type Scenario = (b: Bridge) => Promise<string>;

class Fail extends Error {}
export function check(cond: unknown, msg: string): asserts cond {
  if (!cond) throw new Fail(msg);
}
export async function must(b: Bridge, cmd: string, args: object, timeoutMs = 10_000): Promise<any> {
  const r = await b.send(cmd, args, timeoutMs);
  if (!r.ok) throw new Fail(`${cmd} failed: ${r.error}`);
  return r.result;
}

export const scenarios: Record<string, Scenario> = {
  async status(b) {
    const hb = b.heartbeat();
    check(hb, "no fresh heartbeat");
    check(hb.ageMs < 3000, `heartbeat is ${hb.ageMs} ms old`);
    const s = await must(b, "status", {});
    check(s.player, "status has no player");
    check(s.editors && s.editors.e2 && s.editors.starfall, "status has no editors block");
    return `player ${s.player}, map ${s.map}, heartbeat age ${hb.ageMs} ms`;
  },
  "write-e2": (b) => writeScenario(b, "e2", E2_FIXTURE),
  "edit-e2": (b) => editScenario(b, "e2", E2_EDIT_BASE),
  "compile-e2": (b) => compileScenario(b, "e2", "@name lc-test-compile\nprint(Undefined + 1)\n"),
  "write-sf": (b) => writeScenario(b, "starfall", SF_FIXTURE),
  "edit-sf": (b) => editScenario(b, "starfall", SF_EDIT_BASE),
  "compile-sf": (b) => compileScenario(b, "starfall", "--@name lc-test-sf-compile\n--@client\nlocal x = (1 +\nprint(x)\n"),
  "monaco-sf": monacoScenario,
  chips: chipsScenario,
  "update-e2": (b) => updateScenario(b, "e2", "LC_E2_CHIP", "@name lc-test-upd-e2\n@outputs Out\nOut = 7\n"),
  "update-sf": (b) => updateScenario(b, "starfall", "LC_SF_CHIP", "--@name lc-test-upd-sf\n--@server\nprint(\"lc update ✓\")\n"),
  "update-refused": refusedScenario,
  "update-sf-foreign": foreignScenario,
  "roundtrip-e2": (b) => roundtripScenario(b, "e2"),
  "roundtrip-sf": (b) => roundtripScenario(b, "starfall"),
  logs: logsScenario,
  "merge-e2": (b) => mergeScenario(b, "e2", "@name lc-test-merge\nA = 1\nB = 2\n", "# player was here\n", "B = 3"),
  "merge-sf": (b) => mergeScenario(b, "starfall", "--@name lc-test-merge\nlocal A = 1\nlocal B = 2\n", "-- player was here\n", "local B = 3"),
  robot: robotScenario,
};

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

/** Polls the robot's state until `ok` holds or `ms` pass; returns the last state seen. */
async function waitRobot(b: Bridge, ok: (s: any) => boolean, ms: number): Promise<{ s: any; afterMs: number; ok: boolean }> {
  const start = Date.now();
  let s: any;
  while (true) {
    s = await must(b, "robot_state", {});
    if (ok(s)) return { s, afterMs: Date.now() - start, ok: true };
    if (Date.now() - start > ms) return { s, afterMs: Date.now() - start, ok: false };
    await sleep(250);
  }
}

// A real CodingMate server starts like an AI app would start it: the robot wakes up with the
// app's name. Closing the server's input (the app quits) puts it back to sleep.
async function robotScenario(b: Bridge): Promise<string> {
  const before = await must(b, "robot_state", {});
  check(before.state === "asleep", `another AI app is already connected (${before.tooltip}); close it first`);
  const quit = await robotRun(b, "quit");
  const killed = await robotRun(b, "kill");
  return `${quit}; ${killed}`;
}

// "quit": the app closes the server's input, and the server removes its file.
// "kill": the server dies without cleaning up; its file goes stale and the robot sleeps anyway.
async function robotRun(b: Bridge, how: "quit" | "kill"): Promise<string> {
  const entry = path.join(import.meta.dirname, "..", "src", "index.ts");
  const child = spawn(process.execPath, [entry], { stdio: ["pipe", "pipe", "pipe"] });
  const exited = new Promise<void>((r) => child.on("exit", () => r()));
  let replied = false;
  child.stdout.on("data", (d) => {
    if (String(d).includes('"id":1')) replied = true;
  });
  try {
    child.stdin.write(
      JSON.stringify({
        jsonrpc: "2.0",
        id: 1,
        method: "initialize",
        params: { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "claude-code", version: "1" } },
      }) + "\n",
    );
    for (let i = 0; i < 60 && !replied; i++) await sleep(50);
    check(replied, "the server didn't answer initialize");
    child.stdin.write(JSON.stringify({ jsonrpc: "2.0", method: "notifications/initialized" }) + "\n");

    const awake = await waitRobot(b, (s) => s.state === "awake" && s.tooltip === "Connected · Claude Code", 4000);
    check(awake.ok, `robot not awake as Claude Code within 4 s: ${JSON.stringify(awake.s)}`);

    const found = findGmodDir();
    const leftover = "dir" in found ? path.join(found.dir, "data", "codingmate", "ai", `${child.pid}.json`) : "";
    if (how === "quit") child.stdin.end();
    else child.kill("SIGKILL");
    await Promise.race([exited, sleep(3000)]);
    const asleep = await waitRobot(b, (s) => s.state === "asleep", 8000);
    check(asleep.ok, `robot still awake 8 s after the server ${how === "quit" ? "quit" : "was killed"}: ${JSON.stringify(asleep.s)}`);
    if (leftover) fs.rmSync(leftover, { force: true }); // a killed server's file; the next server start would sweep it too
    return `${how}: awake after ${awake.afterMs} ms, asleep after ${asleep.afterMs} ms`;
  } finally {
    child.kill();
  }
}

// The harness first spawns erroring chips (LC_E2_CHIP, LC_SF_CHIP owned by the player,
// LC_ORPHAN_CHIP owned by nobody) and waits 3 s.
async function logsScenario(b: Bridge): Promise<string> {
  const e2 = chipId("LC_E2_CHIP"), sf = chipId("LC_SF_CHIP"), orphan = chipId("LC_ORPHAN_CHIP");
  const before = b.heartbeat();
  check(before && before.unread > 0, `heartbeat shows no unread entries: ${JSON.stringify(before)}`);
  const { entries } = await must(b, "get_logs", { unreadOnly: true });
  for (const [id, label] of [[e2, "E2"], [sf, "Starfall"]] as const) {
    const mine = entries.filter((e: any) => e.chip === id && e.source === "runtime");
    check(mine.length === 1, `${label} chip ${id}: expected one runtime entry, got ${JSON.stringify(mine)}`);
    check(mine[0].count >= 1 && String(mine[0].message).includes("lc boom"), `${label} entry wrong: ${JSON.stringify(mine[0])}`);
  }
  check(!entries.some((e: any) => e.chip === orphan), `ownerless chip ${orphan} produced an entry`);
  check(entries.length <= 4, `too many entries (${entries.length}): ${JSON.stringify(entries)}`);
  await new Promise((r) => setTimeout(r, 2500)); // let a fresh heartbeat land
  const after = b.heartbeat();
  check(after && after.unread === 0, `unread after the read is ${after?.unread}`);
  return `${entries.length} entries: ${entries.map((e: any) => `${e.chip}:${e.source}:${e.message}×${e.count}`).join(" | ")}`;
}

// Instant writes must read back exactly, trailing newlines included.
// Nobody touches the tab in these scenarios, so a "changed while typing" note is a false alarm.
function noFalseChangeNote(r: any, what: string): void {
  const notes: string[] = r?.notes ?? [];
  check(!notes.some((n) => n.includes("changed while typing")), `${what}: false "changed while typing" note`);
}

async function roundtripScenario(b: Bridge, lang: "e2" | "starfall"): Promise<string> {
  const cases = ["a\nb\n", "a", "", "\n\nx\n\n", "x\n"];
  const tabs: string[] = [];
  for (const code of cases) {
    for (const durationMs of [0, 300]) {
      const w = await must(b, "write_code", { lang, code, name: `lc-test-rt-${lang}`, durationMs }, 15_000);
      tabs.push(w.tab);
      noFalseChangeNote(w, `write ${JSON.stringify(code)}`);
      const back = await must(b, "read_code", { lang, tab: w.tab });
      check(back.code === code, `${durationMs ? "typed" : "instant"} ${JSON.stringify(code)} read back as ${JSON.stringify(back.code)}`);
    }
  }
  // Edits starting from an empty tab keep blank lines at the edges.
  for (const code of ["A\n", "\nA", "\n\nA\n\n"]) {
    for (const durationMs of [0, 300]) {
      const w = await must(b, "write_code", { lang, code: "", name: `lc-test-rt-${lang}`, durationMs: 0 }, 15_000);
      tabs.push(w.tab);
      noFalseChangeNote(await must(b, "apply_edit", { lang, tab: w.tab, base: "", ops: computeEditOps("", code), durationMs }, 15_000), `edit to ${JSON.stringify(code)}`);
      const back = await must(b, "read_code", { lang, tab: w.tab });
      check(back.code === code, `${durationMs ? "typed" : "instant"} edit of an empty tab to ${JSON.stringify(code)} read back as ${JSON.stringify(back.code)}`);
    }
  }
  return `${tabs.length} writes and edits round-tripped`;
}

// Chip scenarios: the dev harness spawns the test chips first and passes their ids in
// LC_E2_CHIP, LC_SF_CHIP (owned by the player) and LC_ORPHAN_CHIP (owned by nobody).
function chipId(env: string): number {
  const id = Number(process.env[env]);
  check(Number.isInteger(id) && id > 0, `set ${env} to the test chip's id`);
  return id;
}

async function chipsScenario(b: Bridge): Promise<string> {
  const e2 = chipId("LC_E2_CHIP"), sf = chipId("LC_SF_CHIP"), orphan = chipId("LC_ORPHAN_CHIP");
  const r = await must(b, "list_chips", {});
  const byId = new Map<number, any>(r.chips.map((c: any) => [c.id, c]));
  check(byId.get(e2)?.kind === "e2", `E2 chip ${e2} missing or wrong kind: ${JSON.stringify(byId.get(e2))}`);
  check(byId.get(sf)?.kind === "starfall", `Starfall chip ${sf} missing or wrong kind: ${JSON.stringify(byId.get(sf))}`);
  check(!byId.has(orphan), `ownerless chip ${orphan} was listed`);
  for (const c of r.chips) {
    check(typeof c.name === "string" && typeof c.erroring === "boolean" && typeof c.aimed === "boolean", `bad chip entry ${JSON.stringify(c)}`);
  }
  return `${r.chips.length} chips: ${JSON.stringify(r.chips)}`;
}

async function updateScenario(b: Bridge, lang: "e2" | "starfall", env: string, code: string): Promise<string> {
  const id = chipId(env);
  const w = await must(b, "write_code", { lang, code, name: `lc-test-upd-${lang}`, durationMs: 0 });
  const u = await must(b, "update_chip", { chip: id, tab: w.tab });
  check(u.chip === id && u.kind === lang && u.uploaded === true, `unexpected result ${JSON.stringify(u)}`);
  return `chip ${id} <- tab ${w.tab} (${u.name}); the harness checks the server-side code`;
}

async function refusedScenario(b: Bridge): Promise<string> {
  const id = chipId("LC_ORPHAN_CHIP");
  const r = await b.send("update_chip", { chip: id }, 10_000);
  check(!r.ok, "update_chip on someone else's chip succeeded");
  check(r.error === `Chip ${id} isn't yours.`, `wrong error: ${r.error}`);
  const missing = await b.send("update_chip", { chip: 65000 }, 10_000);
  check(!missing.ok && missing.error === "Chip 65000 doesn't exist.", `wrong error for a missing chip: ${JSON.stringify(missing)}`);
  return r.error;
}

// LC_SF_FOREIGN_CHIP: a Starfall chip the player owns but whose code someone else uploaded.
// Starfall's server would silently ignore a push, so CodingMate must refuse it out loud.
async function foreignScenario(b: Bridge): Promise<string> {
  const id = chipId("LC_SF_FOREIGN_CHIP");
  const w = await must(b, "write_code", { lang: "starfall", code: "--@name lc-test-foreign\n--@server\n", name: "lc-test-foreign", durationMs: 0 }, 15_000);
  const r = await b.send("update_chip", { chip: id, tab: w.tab }, 10_000);
  check(!r.ok, "update_chip reported success for a chip Starfall would ignore");
  check(!r.ok && r.error.includes("last uploaded by"), `wrong error: ${JSON.stringify(r)}`);
  return r.ok ? "" : r.error;
}

export const SF_FIXTURE = [
  "--@name lc-test-sf",
  "--@author CodingMate",
  "--@client",
  "",
  "-- CodingMate e2e fixture ✓ — é",
  "local count = 0",
  "local msg = \"héllo ✓\"",
  "",
  "hook.add(\"think\", \"lc_test\", function()",
  "\tcount = count + 1",
  "\tif count % 300 == 0 then",
  "\t\tprint(msg, count)",
  "\tend",
  "end)",
  "",
  "\t-- tab-indented comment",
  "",
  "local function double(n)",
  "\treturn n * 2",
  "end",
  "",
  "print(double(21))",
  "",
  "-- more lines",
  "-- so the fixture",
  "-- is thirty lines",
  "-- long and types",
  "-- for a while",
  "",
  "",
].join("\r\n");

const SF_EDIT_BASE = "--@name lc-test-sf-edit\n--@client\n\nlocal Out = 1\nprint(\"one\")\n";

// The dev harness sets `sf_editor_tab_editor monaco` before this and restores it after:
// CodingMate itself has no command that changes settings.
async function monacoScenario(b: Bridge): Promise<string> {
  const s = await must(b, "status", {});
  check(s.sfMode === "monaco", `set sf_editor_tab_editor to monaco first (it is ${s.sfMode})`);
  const code = normalizeCode(SF_EDIT_BASE.replace("lc-test-sf-edit", "lc-test-sf-monaco"));
  const w = await must(b, "write_code", { lang: "starfall", code, name: "lc-test-sf-monaco", durationMs: 1500 }, 15_000);
  check(w.notes.some((n: string) => n.includes("pasted")), `notes lack "pasted": ${JSON.stringify(w.notes)}`);
  const back = await must(b, "read_code", { lang: "starfall", tab: w.tab });
  check(back.code === code, `read-back differs: ${JSON.stringify(back.code)}`);
  return `tab ${w.tab}, notes ${JSON.stringify(w.notes)}`;
}

// 30 lines: UTF-8, tab indents, blank lines, CRLF line endings and a trailing newline.
export const E2_FIXTURE = [
  "@name lc-test-write",
  "@inputs",
  "@outputs Out",
  "@persist Count Msg:string",
  "",
  "# CodingMate e2e fixture ✓ — é",
  "if (first()) {",
  "\tCount = 0",
  "\tMsg = \"héllo ✓\"",
  "\tprint(Msg)",
  "}",
  "",
  "interval(1000)",
  "Count++",
  "",
  "\t# tab-indented comment",
  "",
  "if (Count > 3) {",
  "\tOut = Count * 2",
  "} else {",
  "\tOut = 0",
  "}",
  "",
  "# more lines",
  "# so the fixture",
  "# is thirty lines",
  "# long and types",
  "# for a while",
  "",
  "",
].join("\r\n");

const E2_EDIT_BASE = "@name lc-test-edit\n@outputs Out\n\nOut = 1\nprint(\"one\")\n";

async function writeScenario(b: Bridge, lang: "e2" | "starfall", fixture: string): Promise<string> {
  await must(b, "open_editor", { lang });
  const before = await must(b, "list_tabs", { lang });
  const active = before.tabs.find((t: any) => t.active);
  const activeCode = active ? (await must(b, "read_code", { lang, tab: active.tab })).code : null;

  const code = normalizeCode(fixture);
  const durationMs = typingDurationMs(code.length, true);
  const t0 = Date.now();
  const w = await must(b, "write_code", { lang, code, name: `lc-test-write-${lang}`, durationMs }, durationMs + 10_000);
  const elapsed = (Date.now() - t0) / 1000;

  check(w.compile && w.compile.ok, `compile failed: ${JSON.stringify(w.compile)}`);
  check(elapsed >= 1.5 && elapsed <= 9, `typing took ${elapsed}s (want 1.5–9 s)`);
  const back = await must(b, "read_code", { lang, tab: w.tab });
  check(back.code === code, `read-back differs:\n--- want\n${JSON.stringify(code)}\n--- got\n${JSON.stringify(back.code)}`);
  const after = await must(b, "list_tabs", { lang });
  check(after.tabs.length === before.tabs.length + 1, `tab count ${before.tabs.length} -> ${after.tabs.length}`);
  if (active) {
    const again = await must(b, "read_code", { lang, tab: active.tab });
    check(again.code === activeCode, "the previously active tab changed");
  }
  return `tab ${w.tab}, ${code.length} chars in ${elapsed.toFixed(2)} s, notes ${JSON.stringify(w.notes)}`;
}

async function editScenario(b: Bridge, lang: "e2" | "starfall", base: string): Promise<string> {
  const w = await must(b, "write_code", { lang, code: base, name: `lc-test-edit-${lang}`, durationMs: 0 });
  const newCode = base.replace("Out = 1", "Out = 42");
  const ops = computeEditOps(base, newCode);
  check(ops.length === 1, `expected one op, got ${ops.length}`);
  const edit = createTools(b).find((t) => t.name === "edit_code")!;
  const r = await edit.handler({ lang, tab: w.tab, new_code: newCode });
  check(!r.isError, `edit_code failed: ${r.content[0].text}`);
  const back = await must(b, "read_code", { lang, tab: w.tab });
  check(back.code === newCode, `read-back differs: ${JSON.stringify(back.code)}`);
  return `tab ${w.tab}, 1 op`;
}

async function compileScenario(b: Bridge, lang: "e2" | "starfall", bad: string): Promise<string> {
  const w = await must(b, "write_code", { lang, code: bad, name: `lc-test-compile-${lang}`, durationMs: 0 });
  check(w.compile && w.compile.ok === false, `expected a compile error, got ${JSON.stringify(w.compile)}`);
  check(typeof w.compile.errors[0]?.line === "number", `first error has no line: ${JSON.stringify(w.compile.errors[0])}`);
  return `error at line ${w.compile.errors[0].line}: ${w.compile.errors[0].message}`;
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === path.resolve(new URL(import.meta.url).pathname.replace(/^\/(\w:)/, "$1"));
if (isMain) {
  const name = process.argv[2];
  const found = findGmodDir();
  if (!("dir" in found)) {
    console.log(`FAIL setup: ${found.error}`);
    process.exit(1);
  }
  const bridge = new Bridge(path.join(found.dir, "data", "codingmate"));
  const names = name ? [name] : Object.keys(scenarios);
  let failed = 0;
  for (const n of names) {
    const s = scenarios[n];
    if (!s) {
      console.log(`FAIL ${n}: no such scenario`);
      failed++;
      continue;
    }
    try {
      console.log(`PASS ${n} (${await s(bridge)})`);
    } catch (e) {
      console.log(`FAIL ${n}: ${(e as Error).message}`);
      failed++;
    }
  }
  process.exit(failed ? 1 : 0);
}

// Claude writes a tab, the player adds a line, then Claude edits another line from its
// own (older) copy: both changes must be in the tab afterwards.
async function mergeScenario(b: Bridge, lang: "e2" | "starfall", code: string, playerLine: string, claudeLine: string): Promise<string> {
  const tools = createTools(b);
  const run = async (name: string, args: object) => {
    const r = await tools.find((t) => t.name === name)!.handler(args);
    const text = r.content.map((c) => c.text).join("\n");
    check(!r.isError, `${name} failed: ${text}`);
    return text;
  };
  const written = JSON.parse(await run("write_code", { lang, code, name: "lc-test-merge", animate: false }));
  const lines = code.split("\n");
  const playerVersion = [lines[0], playerLine.replace(/\n$/, ""), ...lines.slice(1)].join("\n");
  // The player's edit, made straight in GMod (not through the tools).
  await must(b, "apply_edit", { lang, tab: written.tab, base: code, ops: computeEditOps(code, playerVersion), durationMs: 0 });
  const claudeVersion = code.replace(/^.*B = 2$/m, claudeLine);
  const result = await run("edit_code", { lang, tab: written.tab, new_code: claudeVersion });
  check(result.includes("The player had edited this tab"), `no merge note: ${result.slice(0, 200)}`);
  const back = await must(b, "read_code", { lang, tab: written.tab });
  const want = playerVersion.replace(/^.*B = 2$/m, claudeLine);
  check(back.code === want, `merged tab is ${JSON.stringify(back.code)}, wanted ${JSON.stringify(want)}`);
  return `tab ${written.tab} kept the player's line and got Claude's change`;
}
