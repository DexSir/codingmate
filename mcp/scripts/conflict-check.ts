// Dev check: the player edits a tab between edit_code's read and its apply.
// Holds the first apply_edit for 6 s so the tab can be changed in-game meanwhile.
import path from "node:path";
import { Bridge, type BridgeLike } from "../src/bridge.ts";
import { findGmodDir } from "../src/gmodPath.ts";
import { createTools } from "../src/tools.ts";

const found = findGmodDir();
if (!("dir" in found)) throw new Error(found.error);
const real = new Bridge(path.join(found.dir, "data", "codingmate"));
let held = false;
const slow: BridgeLike = {
  heartbeat: () => real.heartbeat(),
  async send(cmd, args, timeoutMs) {
    if (cmd === "apply_edit" && !held) {
      held = true;
      console.log("WINDOW OPEN");
      await new Promise((r) => setTimeout(r, 6000));
    }
    return real.send(cmd, args, timeoutMs);
  },
};

const base = "@name lc-test-conflict\n@outputs Out\nOut = 1\n";
const w = await real.send("write_code", { lang: "e2", code: base, name: "lc-test-conflict", durationMs: 0 }, 10_000);
if (!w.ok) throw new Error(w.error);
console.log("TAB", w.result.tab);
const newCode = "@name lc-test-conflict\n@outputs Out\nOut = 2\n";
const r = await createTools(slow).find((t) => t.name === "edit_code")!.handler({ lang: "e2", tab: w.result.tab, new_code: newCode });
console.log("RESULT", r.isError ? "ERROR" : "OK", r.content[0].text.split("\n")[0]);
const back = await real.send("read_code", { lang: "e2", tab: w.result.tab }, 10_000);
console.log("FINAL", JSON.stringify(back.ok && back.result.code));
