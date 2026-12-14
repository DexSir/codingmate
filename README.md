# CodingMate

Ask your AI app (Claude, for example) for an Expression 2 or Starfall chip and watch it type
the code into the in-game editor. Then place the chip yourself. If something breaks, tell it
"there are errors": it already has the error log.

CodingMate has two parts:

- **The GMod addon** (`addon/`). It drives the E2 and Starfall editors, catches your chips'
  errors and prints, and shows a small "N new errors — tell your AI" note on screen. A small
  robot in the editor's corner shows whether an AI app is connected.
- **The MCP server** (`mcp/`). Your AI app starts it. It talks to the addon through files in
  `garrysmod/data/codingmate/`, because GMod blocks web requests to your own PC. It needs
  no other GMod addon or MCP.

## What your AI can do with it

| Tool | What it does |
|---|---|
| `status` | Is GMod running with CodingMate, which editors are open, how many unread log entries |
| `open_editor` | Opens the E2 or Starfall editor |
| `write_code` | Types new code into a **new** tab (about 1.5–6 s of typing), then compile-checks it |
| `edit_code` | Changes an existing tab: only the changed lines are retyped |
| `read_code`, `list_tabs` | Reads what's in your editor tabs |
| `list_chips` | Your own placed E2/Starfall chips, and which one you're aiming at |
| `update_chip` | Loads a tab's code onto one of **your** chips (default: the one under your crosshair) |
| `get_logs`, `clear_logs` | The error and print log |

The AI never spawns chips. It can only touch your editors, your own chips and the log.
It has no "run any Lua" tool.

## Install

You need Garry's Mod with Wiremod (for E2) and/or StarfallEx, plus an AI app that can run
commands, like Claude Code (the `claude` command or the Claude desktop app's Code tab) or
Cursor.

1. **Get the addon.** Until it's on the Steam Workshop: download this repo
   ([zip](https://github.com/DexSir/codingmate/archive/refs/heads/main.zip)) and copy its `addon`
   folder into `garrysmod/addons`, renamed to `codingmate` (so you have
   `garrysmod/addons/codingmate/lua`). Then start a game (singleplayer, or a server that has
   CodingMate).
2. **Open the E2 or Starfall editor.** A little robot peeks up from the bottom-right corner
   of the screen. While no AI app is connected it's asleep: click it.
3. **Press Copy and paste the prompt into your AI app.** The AI downloads CodingMate from this
   repo, installs it and adds it to its own settings, following [SETUP.md](SETUP.md).
   Then open a new chat in that app: apps only load new tools when a chat starts.

The robot wakes up (green antenna) once an AI app is connected; hover over it to see which.
Then ask for a chip, like *"write an E2 that …"*. To update CodingMate, paste the prompt again.

### If Garry's Mod isn't found

The MCP server looks in your Steam libraries, and in Steam's default folders on macOS and
Linux (Flatpak and Snap included).
If GMod lives somewhere else, set `CODINGMATE_GMOD_DIR` to its `garrysmod` folder, for example:

```powershell
setx CODINGMATE_GMOD_DIR "D:\Games\GarrysMod\garrysmod"
```

## In-game settings

| ConVar | Default | |
|---|---|---|
| `codingmate_typing` | `1` | `0` puts the AI's code in at once, without the typing animation |
| `codingmate_hud` | `1` | `0` hides the "N new errors — tell your AI" note |
| `codingmate_icon` | `1` | `0` hides the robot in the editor's corner |

While the AI types, a **Skip typing ▶▶** button in the editor finishes it at once.
One Ctrl+Z undoes a whole write or edit.

## What gets logged

- **Compile errors.** From the AI's writes (marked as already read, since the AI gets them
  right away), from E2 uploads with the tool, and from clicking the editor's validation bar.
- **Runtime errors** of your own chips. E2 errors come from the server, which sends them only
  to the chip's owner. A chip erroring every tick becomes one entry with a count.
- **Prints.** E2 `print(...)` and Starfall `print`, merged the same way. Starfall server
  notices and `printHud` messages (which can come from other players' chips) still show in
  chat but aren't logged.

The log keeps the last 200 entries. When it is full, prints are dropped before errors,
so a chatty chip can't push an error out.

## Limits

- **Other people's servers.** GMod only runs the Lua a server sends you, so the addon works
  in singleplayer, on your own hosted game, and on servers that install it.
- **Starfall's "monaco" editor** (`sf_editor_tab_editor monaco`, the default for new
  installs) is a web page that can't be typed into. The AI's code is pasted in at once
  there. The "wire" editor gets the typing animation.
- **Starfall chips need one normal upload first.** `update_chip` reuses the chip's file
  name, so a brand-new Starfall chip needs one upload with the Starfall tool.
- **Not logged:** E2 `printColor(...)`, and Starfall compile errors that the Starfall tool
  refuses before uploading.
- The `erroring` flag in `list_chips` is best effort: it reads E2's red chip colour and
  Starfall's client-side error mark. The log has the details.

## Development

To install from this folder instead of the robot's prompt (Windows, Claude Code):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\install-addon.ps1   # copies addon\ into garrysmod\addons\codingmate
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\register-mcp.ps1    # npm install + claude mcp add codingmate (user scope)
```

Restart GMod after installing the addon, and open a new Claude session after registering.
`node mcp\src\index.ts --check` tells you whether the server finds GMod.


```powershell
npm --prefix mcp test          # unit tests
npm --prefix mcp run typecheck
node mcp\scripts\smoke.ts      # starts the server over stdio and lists the tools
node mcp\scripts\e2e.ts status # live checks against a running game (see the script for all scenarios)
```

In-game self-tests (singleplayer console): `lua_run_cl PrintTable(CodingMate.SelfTest())`.
