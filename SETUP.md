# LiveChip setup, for AI apps

You are reading this because a Garry's Mod player pasted LiveChip's setup prompt into your app.
Do every step below yourself, in order, without asking the player to type commands. When you're
done, tell the player the one thing left for them (step 6).

LiveChip lets you type Expression 2 and Starfall code into the player's in-game editors. It has
two parts: the GMod addon (the player already has it: that's where the prompt came from) and a
small MCP server that you install here. Only download from `github.com/DexSir/livechip`.

If your app can't run commands or add MCP servers, stop and tell the player: "This app can't set
up LiveChip by itself. Paste the prompt into an AI app that can run commands, like Claude Code
or Cursor."

## 1. Node.js 22.18 or newer

Run `node --version`. If Node.js is missing, or older than 22.18 (23.x needs 23.6), install the
current LTS version:

- Windows: `winget install --id OpenJS.NodeJS.LTS -e`
- macOS: `brew install node`, or the installer from nodejs.org
- Linux: the distribution's package manager, or nodejs.org

A new install isn't on the PATH of terminals that were already open. Use the full path to node
in that case (Windows: `C:\Program Files\nodejs\node.exe`).

## 2. Download LiveChip

Download `https://github.com/DexSir/livechip/archive/refs/heads/main.zip` and extract it. The zip
holds one folder, `livechip-main`. Its contents become the LiveChip folder. Delete an older
LiveChip folder first. No git is needed.

| System | LiveChip folder |
|---|---|
| Windows | `%LOCALAPPDATA%\LiveChip` |
| macOS | `~/Library/Application Support/LiveChip` |
| Linux | `~/.local/share/livechip` |

Windows (PowerShell):

```powershell
$dir = "$env:LOCALAPPDATA\LiveChip"; $tmp = "$env:TEMP\livechip-setup"
Remove-Item -Recurse -Force $tmp, $dir -ErrorAction SilentlyContinue
Invoke-WebRequest https://github.com/DexSir/livechip/archive/refs/heads/main.zip -OutFile "$tmp.zip"
Expand-Archive "$tmp.zip" $tmp -Force
Move-Item "$tmp\livechip-main" $dir
```

macOS / Linux:

```sh
dir="$HOME/Library/Application Support/LiveChip"   # Linux: dir="$HOME/.local/share/livechip"
rm -rf /tmp/livechip-setup "$dir" && mkdir -p "$(dirname "$dir")"
curl -fsSL -o /tmp/livechip-setup.zip https://github.com/DexSir/livechip/archive/refs/heads/main.zip
unzip -q /tmp/livechip-setup.zip -d /tmp/livechip-setup && mv /tmp/livechip-setup/livechip-main "$dir"
```

## 3. Install its packages

In `<LiveChip folder>/mcp`, run `npm install --omit=dev`.

## 4. Check it

Run `node "<LiveChip folder>/mcp/src/index.ts" --check`. It prints a few lines and ends with
`LiveChip is ready.` Go on only then. Otherwise fix what it says:

- **Node.js too old:** go back to step 1.
- **Garry's Mod not found:** ask the player where Garry's Mod is installed. Then set the
  environment variable `LIVECHIP_GMOD_DIR` to its `garrysmod` folder (the one that holds
  `gameinfo.txt`, like `D:\SteamLibrary\steamapps\common\GarrysMod\garrysmod`). Set it for the
  check, and in the server's settings in step 5.

"GMod with LiveChip: not running right now" is fine: the game doesn't need to be running.

## 5. Add LiveChip to your own MCP settings

Add an MCP server to your own app:

- name: `livechip`
- command: the full path to node
- argument: the full path of `<LiveChip folder>/mcp/src/index.ts`

Replace an existing `livechip` entry. It doesn't need a working directory or other settings,
apart from `LIVECHIP_GMOD_DIR` if step 4 needed it.

Claude Code: run `claude mcp remove livechip --scope user` (an error just means there was none),
then `claude mcp add --scope user livechip -- "<full path to node>" "<full path to index.ts>"`.
Add `--env LIVECHIP_GMOD_DIR=<folder>` before `livechip` if step 4 needed it.

Other apps: use your app's own way to add a stdio MCP server, for example its settings file or
its command for adding servers.

## 6. Tell the player

Tell the player: "LiveChip is installed. Please open a new chat. Apps only load new tools when a
chat starts. In Garry's Mod, the little robot in the bottom-right corner of the E2 or Starfall
editor wakes up once I'm connected."

## Updating

To update LiveChip, do the same steps again. Step 2 replaces the old folder, and step 5 keeps the
same entry.

## What LiveChip can do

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

They type into the player's E2 and Starfall editors, load code onto the player's own chips, and
read the error log. LiveChip has no "run Lua" tool, can't spawn anything, and can't touch other
players' chips.
