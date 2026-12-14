# CodingMate setup, for AI apps

You are reading this because a Garry's Mod player pasted CodingMate's setup prompt into your app.
Do every step below yourself, in order, without asking the player to type commands. When you're
done, tell the player the one thing left for them (step 6).

CodingMate lets you type Expression 2 and Starfall code into the player's in-game editors. It has
two parts: the GMod addon (the player already has it: that's where the prompt came from) and a
small MCP server that you install here. CodingMate itself only comes from `github.com/DexSir/codingmate`
(Node.js comes from the usual places in step 1).

If your app can't run commands or add MCP servers, stop and tell the player: "This app can't set
up CodingMate by itself. Paste the prompt into an AI app that can run commands, like Claude Code
or Cursor."

## 1. Node.js 22.18 or newer

Run `node --version`. If Node.js is missing, or older than 22.18 (23.x needs 23.6), install the
current LTS version:

- Windows: `winget install --id OpenJS.NodeJS.LTS -e --source winget --accept-source-agreements --accept-package-agreements`
- macOS: `brew install node`, or the installer from nodejs.org
- Linux: follow https://nodejs.org/en/download (nvm works without root). Many distributions'
  own Node.js packages are too old.

A new install isn't on the PATH of terminals that were already open. Use the full paths to node
and npm in that case (Windows: `C:\Program Files\nodejs\node.exe` and
`C:\Program Files\nodejs\npm.cmd`).

## 2. Download CodingMate

Download `https://github.com/DexSir/codingmate/archive/refs/heads/main.zip` (or `main.tar.gz`) and
extract it. It holds one folder, `codingmate-main`, which becomes the CodingMate folder. Replace an
older CodingMate folder only once the new one is downloaded and extracted. No git is needed. The
commands below do all of that and stop at the first error.

| System | CodingMate folder |
|---|---|
| Windows | `%LOCALAPPDATA%\CodingMate` |
| macOS | `~/Library/Application Support/CodingMate` |
| Linux | `~/.local/share/codingmate` |

Windows (PowerShell):

```powershell
& {
  $ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
  $dir = "$env:LOCALAPPDATA\CodingMate"; $tmp = "$env:LOCALAPPDATA\CodingMate-setup"
  if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
  New-Item -ItemType Directory $tmp | Out-Null
  Invoke-WebRequest https://github.com/DexSir/codingmate/archive/refs/heads/main.zip -OutFile "$tmp\main.zip" -UseBasicParsing
  Expand-Archive "$tmp\main.zip" $tmp
  if (Test-Path $dir) { Remove-Item -Recurse -Force $dir }
  Move-Item "$tmp\codingmate-main" $dir
  Remove-Item -Recurse -Force $tmp
}
```

macOS / Linux:

```sh
case "$(uname)" in Darwin) dir="$HOME/Library/Application Support/CodingMate" ;; *) dir="$HOME/.local/share/codingmate" ;; esac
tmp="$(mktemp -d)" &&
curl -fsSL https://github.com/DexSir/codingmate/archive/refs/heads/main.tar.gz | tar -xzf - -C "$tmp" &&
mkdir -p "$(dirname "$dir")" && rm -rf "$dir" && mv "$tmp/codingmate-main" "$dir" && rm -rf "$tmp"
```

## 3. Install its packages

In `<CodingMate folder>/mcp`, run `npm install --omit=dev` (after a new Node.js install, with the
full path to npm from step 1).

## 4. Check it

Run `node "<CodingMate folder>/mcp/src/index.ts" --check`. It prints a few lines and ends with
`CodingMate is ready.` Go on only then. Otherwise fix what it says:

- **Node.js too old**, or node stops with `Unknown file extension ".ts"` before printing
  anything: go back to step 1.
- **Garry's Mod not found:** ask the player where Garry's Mod is installed. Then set the
  environment variable `CODINGMATE_GMOD_DIR` to its `garrysmod` folder (the one that holds
  `gameinfo.txt`, like `D:\SteamLibrary\steamapps\common\GarrysMod\garrysmod`). Set it for the
  check, and in the server's settings in step 5.

"GMod with CodingMate: not running right now" is fine: the game doesn't need to be running.

## 5. Add CodingMate to your own MCP settings

Add an MCP server to your own app:

- name: `codingmate`
- command: the full path to node
- argument: the full path of `<CodingMate folder>/mcp/src/index.ts`

Replace an existing `codingmate` entry. It doesn't need a working directory or other settings,
apart from `CODINGMATE_GMOD_DIR` if step 4 needed it.

Claude Code: run `claude mcp remove codingmate --scope user` (an error just means there was none),
then `claude mcp add --scope user codingmate -- "<full path to node>" "<full path to index.ts>"`.
If step 4 needed `CODINGMATE_GMOD_DIR`, run this instead (`-e` goes after the name):
`claude mcp add --scope user codingmate -e CODINGMATE_GMOD_DIR=<folder> -- "<full path to node>" "<full path to index.ts>"`.

Other apps: use your app's own way to add a stdio MCP server, for example its settings file or
its command for adding servers.

## 6. Tell the player

Tell the player: "CodingMate is installed. Please open a new chat. Apps only load new tools when a
chat starts. In Garry's Mod, the little robot in the bottom-right corner of the E2 or Starfall
editor wakes up once I'm connected."

## Updating

To update CodingMate, do the same steps again. Step 2 replaces the old folder, and step 5 keeps the
same entry.

## What CodingMate can do

Once connected, you get these tools:

- `status`
- `open_editor`
- `write_code`
- `edit_code`
- `read_code`
- `list_tabs`
- `list_chips`
- `update_chip`
- `get_logs`
- `clear_logs`
- `search_api`
- `language_guide`

They type into the player's E2 and Starfall editors, load code onto the player's own chips,
read the error log, and look up the installed E2 and Starfall APIs. CodingMate has no "run Lua" tool, can't spawn anything, and can't touch other
players' chips.
