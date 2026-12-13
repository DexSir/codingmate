-- The little robot that peeks up from the bottom-right corner while the E2 or Starfall
-- editor is open. Asleep: no AI app is connected; click it for the setup prompt.
-- Awake (green antenna): an AI app runs LiveChip's MCP server. Typing: the AI is writing.
-- An AI app is "connected" while its server keeps data/livechip/ai/<pid>.json fresh.
-- Turn it off with livechip_icon 0.
LiveChip = LiveChip or {}
LiveChip.Robot = LiveChip.Robot or {}
local Robot = LiveChip.Robot

local cvIcon = CreateClientConVar("livechip_icon", "1", true, false, "LiveChip: show the robot in the editor's corner")

Robot.Prompt = "Set up LiveChip so you can write Expression 2 and Starfall code in my Garry's Mod editors. Follow the steps at https://raw.githubusercontent.com/DexSir/livechip/main/SETUP.md and do them all yourself."
Robot.dir = Robot.dir or "livechip/ai"

-- The server rewrites its file every 2 s; three missed writes means it's gone.
local FRESH_MS = 6000
-- Size and placement, in pixels.
Robot.SIZE, Robot.PEEK, Robot.MARGIN = 32, 22, 12

--- Wall-clock milliseconds, comparable with the server's Date.now() on the same PC.
function Robot.NowMs()
	return os.time() * 1000
end

--- The presence files written within the last 6 s, as { app, client, at } tables.
function Robot.Fresh(nowMs)
	local out = {}
	for _, name in ipairs(file.Find(Robot.dir .. "/*.json", "DATA") or {}) do
		local body = file.Read(Robot.dir .. "/" .. name, "DATA")
		local t = body and util.JSONToTable(body)
		-- os.time() has whole seconds, so a file can look up to 1 s "from the future".
		if istable(t) and isnumber(t.at) and nowMs - t.at < FRESH_MS then
			out[#out + 1] = {
				app = isstring(t.app) and t.app ~= "" and t.app or "an AI app",
				client = isstring(t.client) and t.client or "",
				at = t.at,
			}
		end
	end
	return out
end

--- Unique app names, in first-seen order.
function Robot.Apps(entries)
	local seen, names = {}, {}
	for _, e in ipairs(entries) do
		if not seen[e.app] then
			seen[e.app] = true
			names[#names + 1] = e.app
		end
	end
	return names
end

function Robot.State(apps, typing)
	if #apps == 0 then return "asleep" end
	return typing and "typing" or "awake"
end

function Robot.Tooltip(apps)
	if #apps == 0 then return "No AI connected · click to set one up" end
	return "Connected · " .. table.concat(apps, ", ")
end

function Robot.ShouldShow()
	if not cvIcon:GetBool() then return false end
	local eds = LiveChip.Editors or {}
	local function open(ed) return ed ~= nil and isfunction(ed.IsOpen) and ed.IsOpen() end
	return open(eds.e2) or open(eds.starfall)
end

--- Top-left corner of the robot's 32 px square: it peeks 22 px over the bottom edge,
--- 12 px from the right, and rises by `lift` px on hover.
function Robot.Position(scrW, scrH, lift)
	return scrW - Robot.MARGIN - Robot.SIZE, scrH - Robot.PEEK - (lift or 0)
end

--- Is the AI writing into an editor right now?
function Robot.IsTyping()
	local typer = LiveChip.Typer
	if typer and isfunction(typer.IsRunning) and typer.IsRunning() then return true end
	return LiveChip.Live ~= nil and LiveChip.Live.busy == true
end
