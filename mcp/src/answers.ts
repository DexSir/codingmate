// Checks every answer from the game before the AI sees it.
// On a server, all the Lua in the player's game (CodingMate's own client part included) comes
// from that server, so an answer may be written by whoever runs it. Each answer must have the
// shape CodingMate's addon sends: fields of the wrong type or size make it an error, unknown
// fields are dropped, and text loses the characters that can hide words from the player
// (zero-width, text-direction, invisible "tag" letters, control characters).
import { z } from "zod";
import type { CommandResult } from "./bridge.ts";

// Characters that show nothing, or reorder what is shown, but which the AI still reads.
const HIDDEN =
  /[\u00AD\u034F\u061C\u115F\u1160\u17B4\u17B5\u180B-\u180F\u200B-\u200F\u202A-\u202E\u2060-\u206F\u3164\uFE00-\uFE0F\uFEFF\uFFA0\uFFF0-\uFFF8\u{E0000}-\u{E0FFF}\u{1D173}-\u{1D17A}]/gu;
// Control characters other than tab, line feed and carriage return.
const CONTROL = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F-\u009F]/g;

/** Text from the game with hidden and control characters removed, cut to `max` characters. */
export function cleanText(s: string, max: number): string {
  const t = s.replace(CONTROL, "").replace(HIDDEN, "");
  return t.length > max ? t.slice(0, max) + "…" : t;
}

/**
 * Code as the AI is shown it: hidden and control characters (other than tab and line breaks)
 * left out, and how many there were. The raw code is kept for editing, so an edit based on
 * what the AI saw removes them.
 */
export function showCode(code: string): { text: string; hidden: number } {
  const hidden = (code.match(HIDDEN)?.length ?? 0) + (code.match(CONTROL)?.length ?? 0);
  return { text: hidden ? code.replace(CONTROL, "").replace(HIDDEN, "") : code, hidden };
}

// The biggest code the game may return: far above any real script (a few hundred KB).
const MAX_CODE = 4_000_000;
const MAX_ERROR = 2000;

const text = (max: number) => z.string().transform((s) => cleanText(s, max));
const int = z.number().int();
const bool = z.boolean();
/** A list. Lua's JSON writes an empty table as {}, so that counts as an empty list. */
const list = <T extends z.ZodTypeAny>(item: T, max: number) =>
  z.union([z.array(item).max(max), z.strictObject({}).transform(() => [] as z.output<T>[])]);

const compile = z.object({
  ok: bool.optional(),
  pending: bool.optional(),
  message: text(500).optional(),
  errors: list(z.object({ message: text(1000), line: int.optional(), col: int.optional() }), 100).optional(),
});
const written = z.object({
  tab: text(40).optional(),
  title: text(200).optional(),
  compile: compile.optional(),
  finishedEarly: bool.optional(),
  notes: list(text(500), 20).optional(),
});
const editors = z.object({ open: bool.optional(), tabs: int.optional() });

const ANSWERS: Record<string, z.ZodTypeAny> = {
  status: z.object({
    player: text(100).optional(),
    map: text(100).optional(),
    e2: bool.optional(),
    starfall: bool.optional(),
    sfMode: text(20).optional(),
    unread: int.optional(),
    editors: z.object({ e2: editors.optional(), starfall: editors.optional() }).optional(),
  }),
  open_editor: z.object({ lang: text(20).optional(), opened: bool.optional() }),
  write_code: written,
  apply_edit: z.union([z.object({ conflict: z.literal(true), code: z.string().max(MAX_CODE) }), written]),
  read_code: z.object({ tab: text(40), title: text(200).optional(), code: z.string().max(MAX_CODE) }),
  list_tabs: z.object({
    tabs: list(z.object({ tab: text(40).optional(), title: text(200).optional(), active: bool.optional(), ours: bool.optional() }), 500),
  }),
  list_chips: z.object({
    chips: list(
      z.object({ id: int, kind: text(20), name: text(200).optional(), erroring: bool.optional(), aimed: bool.optional() }),
      1000,
    ),
  }),
  update_chip: z.object({ chip: int.optional(), kind: text(20).optional(), name: text(200).optional(), uploaded: bool.optional() }),
  get_logs: z.object({
    entries: list(
      z.object({
        id: int,
        time: int.optional(),
        kind: text(20).optional(),
        source: text(20).optional(),
        chip: int.optional(),
        chipName: text(200).optional(),
        message: text(2100),
        line: int.optional(),
        col: int.optional(),
        count: int.optional(),
        read: bool.optional(),
      }),
      200,
    ),
    more: int.optional(),
  }),
  clear_logs: z.object({ cleared: int.optional() }),
  lookup: z.object({
    results: list(
      z.object({
        kind: text(20).optional(),
        signature: text(600),
        description: text(400).optional(),
        realm: text(20).optional(),
        extension: text(60).optional(),
        deprecated: bool.optional(),
        value: z.union([z.number(), text(200)]).optional(),
      }),
      60,
    ),
    more: int.optional(),
    note: text(300).optional(),
    realms: text(300).optional(),
  }),
};

/** The game's answer to `cmd`, checked and cleaned; an answer that doesn't fit becomes an error. */
export function checkAnswer(cmd: string, r: CommandResult): CommandResult {
  if (!r.ok) return { ok: false, error: cleanText(String(r.error), MAX_ERROR) };
  const schema = ANSWERS[cmd];
  const parsed = schema?.safeParse(r.result);
  if (!parsed?.success) {
    return {
      ok: false,
      error: `CodingMate didn't expect the answer the game sent to ${cmd}, so it was ignored. The addon in the game and this MCP server may be different versions, or the server the player is on changed CodingMate's part in the game.`,
    };
  }
  return { ok: true, result: parsed.data };
}
