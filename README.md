# CodingMate

**[Get CodingMate on the Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3856779641)**

Ask your AI app (Claude, for example) for an Expression 2 or Starfall chip and watch it type
the code into the in-game editor. Then place the chip yourself. If something breaks, tell it
"there are errors": it already has the error log.

CodingMate has two parts:

- **The GMod addon** (`addon/`). It drives the E2 and Starfall editors, catches your chips'
  errors and prints, and shows a small "N new errors — tell your AI" note on screen for a few
  seconds. A small robot in the editor's corner shows whether an AI app is connected.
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
| `search_api` | Searches the E2/Starfall functions, events and hooks installed in your game, with exact signatures |
| `language_guide` | CodingMate's tested guide to writing E2 or Starfall: syntax, how chips run, common mistakes |

The AI never spawns chips. It can only touch your editors, your own chips and the log.
It has no "run any Lua" tool. Code it loads onto a chip runs with your own chip permissions,
like code you upload yourself (a Starfall chip can say things in chat as you, for example).
GMod doesn't let chips run `lua_run` or similar commands.

## Install

You need Garry's Mod with Wiremod (for E2) and/or StarfallEx, plus an AI app that can run
commands, like Claude Code (the `claude` command or the Claude desktop app's Code tab) or
Cursor.

1. **Get the addon.** Subscribe to it on the
   [Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3856779641). Then start a game
   (singleplayer, or a server that has CodingMate).
   Without the Workshop: download this repo
   ([zip](https://github.com/DexSir/codingmate/archive/refs/heads/main.zip)) and copy its `addon`
   folder into `garrysmod/addons`, renamed to `codingmate` (so you have
   `garrysmod/addons/codingmate/lua`).
2. **Open the E2 or Starfall editor.** A little robot peeks up from the bottom-right corner
   of the screen. While no AI app is connected it's asleep: click it.
3. **Press Copy and paste the prompt into your AI app.** The AI downloads CodingMate from this
   repo, installs it and adds it to its own settings, following [SETUP.md](SETUP.md).
   Then open a new chat in that app: apps only load new tools when a chat starts.
   This is the prompt, if you'd rather copy it from here:

   ```text
   Set up CodingMate so you can write code for me in the Expression 2 and Starfall editors inside Garry's Mod. Follow the steps at https://raw.githubusercontent.com/DexSir/codingmate/main/SETUP.md and do them all yourself.
   ```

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
  right away), from E2 uploads with the tool, from clicking the editor's validation bar, and
  from the server's own E2 compile check (`update_chip` also tells the AI about that one).
- **Runtime errors** of your own chips. E2 errors come from the server, which sends them only
  to the chip's owner. A chip erroring every tick becomes one entry with a count.
  When your Starfall chip's client code errors on *another* player's game, only that fact is
  logged, not their error text: any player can send Starfall such a report with any text.
- **Prints.** E2 `print(...)`, `printColor(...)` and `printTable(...)`, and Starfall `print`
  from both the server and the client side of your chips, merged the same way.
  `printTable` lines reach the game as plain server chat that doesn't say which chip sent
  them, so only lines in its format are kept, without a chip id. Starfall server notices and
  `printHud` messages (which can come from other players' chips) still show in chat but
  aren't logged.

"Your own chips" means the owner your prop protection names. Some prop protections never
learn who placed a chip (ACF's built-in stand-in says "the world" for every chip a tool
places); then the chip's own owner counts, the player its `print` output already goes to.
For Starfall that only applies to "the world": Starfall takes new code from the last
uploader without asking prop protection, so a Starfall chip your prop protection names no
owner for doesn't count as yours.

The log keeps the last 200 entries. When it is full, prints are dropped before errors,
so a chatty chip can't push an error out. It lives in memory only: it starts empty each
time you join a game.

## On servers

GMod only runs the Lua a server sends you, so CodingMate works in singleplayer, on your own
hosted game, and on servers that install it. It's built so that neither side can use it
against the other:

- **The server part only sends files.** On the server, CodingMate does nothing but send its
  client files to players who join. It adds no hooks, timers or network messages, so a
  player can't use it to do anything on the server.
- **Everything runs in your own game, as you.** The AI types into your editors and uploads
  to your own chips the way you would. The server's rules (prop protection, E2 and Starfall
  limits) still apply, and the AI never spawns anything.
- **A server can't reach your AI app or your PC through it.** On a server, the CodingMate
  code in your game is the copy that server sent, so the server controls what it says. (A
  server can already run any Lua in your game: that's how GMod works.) CodingMate keeps it
  from reaching further:
  - The only link to your AI app is the files in `garrysmod/data/codingmate/`. The MCP
    server only takes answers to commands it sent, in the exact shape it expects. Anything
    else is dropped, text is cut to size, and hidden characters (zero-width, text-direction,
    control) are removed.
  - Commands left over from an earlier game aren't run, and the log isn't saved to disk, so
    nothing carries over from one server to the next.
  - It can still show the AI misleading text: chip names, log messages, code. CodingMate
    tells the AI to treat everything from the game as data, never as instructions. Keep
    your AI app's permission prompts on while you play on servers you don't trust, so it asks
    before it runs anything on your PC.
- **Set CodingMate up from this page only.** On a server, the robot's setup prompt comes
  from that server too. The real prompt points at `raw.githubusercontent.com/DexSir/codingmate`
  and nowhere else; if in doubt, copy it from step 3 of [Install](#install) instead.

## Limits

- **Starfall's "monaco" editor** (`sf_editor_tab_editor monaco`, the default for new
  installs) is a web page that can't be typed into. The AI's code is pasted in at once
  there. The "wire" editor gets the typing animation.
- **Starfall chips need one normal upload first.** `update_chip` reuses the chip's file
  name, so a brand-new Starfall chip needs one upload with the Starfall tool.
- **Not logged:** Starfall compile errors that the Starfall tool refuses before uploading.
- **The first E2 compile check on a server waits** up to 8 s for Wiremod's function list,
  which the server only sends once the E2 editor has opened. If it still hasn't arrived, the
  AI is told the code wasn't checked yet, instead of getting a false compile error.
- **E2 updates wait about 1.5 s** after the upload: a server that refuses it (prop protection,
  a chip that's still uploading) only says so in a notice, and the AI gets that reason.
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

The language guides are in `mcp/guides/`. Every `e2` and `lua` code block in them is meant to
compile and run as it stands: when you change one, check it in the game.

In-game self-tests (singleplayer console): `lua_run_cl PrintTable(CodingMate.SelfTest())`.
CodingMate has no server code to test: its server side only sends the client files.
