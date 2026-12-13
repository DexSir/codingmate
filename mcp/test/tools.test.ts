import { test, expect } from "vitest";
import { createTools, type ToolDef } from "../src/tools.ts";
import type { BridgeLike, CommandResult, Heartbeat } from "../src/bridge.ts";
import { computeEditOps } from "../src/diff.ts";

class FakeBridge implements BridgeLike {
  calls: { cmd: string; args: any; timeoutMs: number }[] = [];
  private answer: (cmd: string, args: any, n: number) => CommandResult;
  constructor(answer: (cmd: string, args: any, n: number) => CommandResult) {
    this.answer = answer;
  }
  async send(cmd: string, args: object, timeoutMs: number): Promise<CommandResult> {
    this.calls.push({ cmd, args: JSON.parse(JSON.stringify(args)), timeoutMs });
    return this.answer(cmd, args, this.calls.length);
  }
  heartbeat(): Heartbeat | null {
    return { v: 1, player: "Dex", map: "gm_test", e2: true, starfall: true, sfMode: "wire", unread: 0, ageMs: 100 };
  }
}

const ok = (result: any): CommandResult => ({ ok: true, result });
function tool(tools: ToolDef[], name: string): ToolDef {
  const t = tools.find((x) => x.name === name);
  if (!t) throw new Error("no tool " + name);
  return t;
}
const text = (r: { content: { text: string }[] }) => r.content.map((c) => c.text).join("\n");

test("exactly the ten tools", () => {
  expect(createTools(new FakeBridge(() => ok({}))).map((t) => t.name)).toEqual([
    "status", "open_editor", "write_code", "edit_code", "read_code",
    "list_tabs", "list_chips", "update_chip", "get_logs", "clear_logs",
  ]);
});

test("write_code: duration and timeout from code length", async () => {
  const b = new FakeBridge(() => ok({ tab: "t1" }));
  await tool(createTools(b), "write_code").handler({ lang: "e2", code: "x".repeat(1000) });
  expect(b.calls[0]).toMatchObject({ cmd: "write_code", args: { lang: "e2", durationMs: 4000 }, timeoutMs: 14000 });
});

test("write_code: animate false is instant", async () => {
  const b = new FakeBridge(() => ok({ tab: "t1" }));
  await tool(createTools(b), "write_code").handler({ lang: "e2", code: "x".repeat(1000), animate: false });
  expect(b.calls[0]).toMatchObject({ args: { durationMs: 0 }, timeoutMs: 10000 });
});

test("write_code: CRLF arrives normalized", async () => {
  const b = new FakeBridge(() => ok({ tab: "t1" }));
  await tool(createTools(b), "write_code").handler({ lang: "starfall", code: "a\r\nb", name: "lc" });
  expect(b.calls[0].args).toMatchObject({ code: "a\nb", name: "lc" });
});

test("edit_code: reads, diffs, applies", async () => {
  const old = "a\nb\nc";
  const b = new FakeBridge((cmd) => (cmd === "read_code" ? ok({ tab: "t1", title: "x", code: old }) : ok({ tab: "t1", compile: { ok: true, errors: [] } })));
  await tool(createTools(b), "edit_code").handler({ lang: "e2", tab: "t1", new_code: "a\nB\nc" });
  expect(b.calls.map((c) => c.cmd)).toEqual(["read_code", "apply_edit"]);
  expect(b.calls[1].args).toMatchObject({ lang: "e2", tab: "t1", base: old, ops: computeEditOps(old, "a\nB\nc") });
});

test("edit_code: conflict is retried once against the user's version", async () => {
  const userVersion = "a\nb\nc\nuser line";
  const b = new FakeBridge((cmd, _args, n) => {
    if (cmd === "read_code") return ok({ tab: "t1", title: "x", code: "a\nb\nc" });
    if (n === 2) return ok({ conflict: true, code: userVersion });
    return ok({ tab: "t1", compile: { ok: true, errors: [] } });
  });
  const r = await tool(createTools(b), "edit_code").handler({ lang: "e2", tab: "t1", new_code: "a\nB\nc\nuser line" });
  expect(b.calls.map((c) => c.cmd)).toEqual(["read_code", "apply_edit", "apply_edit"]);
  expect(b.calls[2].args.base).toBe(userVersion);
  expect(text(r)).toContain("You had edited this tab");
  expect(r.isError).toBeFalsy();
});

test("edit_code: a second conflict is an error", async () => {
  const b = new FakeBridge((cmd, _a, n) => (cmd === "read_code" ? ok({ tab: "t1", title: "x", code: "a" }) : ok({ conflict: true, code: "z" + n })));
  const r = await tool(createTools(b), "edit_code").handler({ lang: "e2", tab: "t1", new_code: "b" });
  expect(r.isError).toBe(true);
});

test("edit_code: identical code sends nothing else", async () => {
  const b = new FakeBridge(() => ok({ tab: "t1", title: "x", code: "same\ncode" }));
  const r = await tool(createTools(b), "edit_code").handler({ lang: "e2", tab: "t1", new_code: "same\r\ncode" });
  expect(b.calls.map((c) => c.cmd)).toEqual(["read_code"]);
  expect(text(r)).toBe("No changes.");
});

test("bridge errors become tool errors with the same text", async () => {
  const b = new FakeBridge(() => ({ ok: false, error: "Chip 5 isn't yours." }));
  const r = await tool(createTools(b), "update_chip").handler({ chip: 5 });
  expect(r).toEqual({ content: [{ type: "text", text: "Chip 5 isn't yours." }], isError: true });
});

test("update_chip defaults to the chip under the crosshair", async () => {
  const b = new FakeBridge(() => ok({ chip: 1 }));
  await tool(createTools(b), "update_chip").handler({});
  expect(b.calls[0].args).toEqual({ chip: "aim" });
});

test("get_logs maps unread_only and defaults it to true", async () => {
  const b = new FakeBridge(() => ok({ entries: [] }));
  const t = tool(createTools(b), "get_logs");
  await t.handler({});
  await t.handler({ unread_only: false, chip: 3, since: 10 });
  expect(b.calls[0].args).toEqual({ unreadOnly: true });
  expect(b.calls[1].args).toEqual({ unreadOnly: false, chip: 3, since: 10 });
});
