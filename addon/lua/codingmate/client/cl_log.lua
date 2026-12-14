-- The error/output log Claude reads with get_logs, and everything that feeds it:
-- compile results, E2 runtime errors, Starfall errors, E2/Starfall prints.
-- All of it is caught here on the client, from what Wiremod and Starfall already send this
-- player: CodingMate runs no code on the server.
CodingMate = CodingMate or {}

local MAX_ENTRIES = 200
local MAX_MESSAGE = 1024

local LogClass = {}
CodingMate.LogClass = LogClass

--- A log. It lives in memory only: a server's Lua can write any file under data/, so a
--- saved log could carry a server's text into a later game.
function LogClass.New()
	local entries, nextId = {}, 1
	local self = {}

	local function isError(e) return e.source ~= "print" end

	-- When the log is full, drop the least useful entry first: read prints, unread prints,
	-- read errors, and an unread error only when nothing else is left (oldest of that kind).
	local function rank(e) return (isError(e) and 2 or 0) + (e.read and 0 or 1) end
	local function evictOne()
		local best, bestRank = 1, math.huge
		for i, e in ipairs(entries) do
			local r = rank(e)
			if r < bestRank then best, bestRank = i, r end
			if r == 0 then break end
		end
		table.remove(entries, best)
	end

	function self.Add(e)
		local message = string.sub(tostring(e.message or ""), 1, MAX_MESSAGE)
		local n = tonumber(e.count) or 1
		for i = #entries, 1, -1 do -- merge into the newest unread match
			local x = entries[i]
			if not x.read and x.chip == e.chip and x.source == e.source and x.kind == e.kind and x.message == message then
				x.count = x.count + n
				x.time = os.time()
				return x
			end
		end
		local entry = {
			id = nextId, time = os.time(), kind = e.kind, source = e.source,
			chip = e.chip, chipName = e.chipName, message = message,
			line = e.line, col = e.col, count = n, read = e.read == true,
		}
		nextId = nextId + 1
		entries[#entries + 1] = entry
		while #entries > MAX_ENTRIES do evictOne() end
		return entry
	end

	--- Matching entries (copies, as they were), oldest first; marks them read.
	--- With `limit`, only the newest `limit` matches are returned (and marked read); the
	--- second result says how many older matches were left out.
	function self.Query(q)
		q = q or {}
		local since, chip, limit = tonumber(q.since), tonumber(q.chip), tonumber(q.limit)
		local matches = {}
		for _, e in ipairs(entries) do
			if (not since or e.id > since) and (not chip or e.chip == chip) and (not q.unreadOnly or not e.read)
				and (not q.errorsOnly or isError(e)) then
				matches[#matches + 1] = e
			end
		end
		local first = 1
		if limit and limit >= 0 and #matches > limit then first = #matches - limit + 1 end
		local out = {}
		for i = first, #matches do
			local e = matches[i]
			out[#out + 1] = table.Copy(e)
			e.read = true
		end
		return out, first - 1
	end

	function self.Clear()
		local n = #entries
		entries = {}
		return n
	end

	function self.UnreadCount()
		local n = 0
		for _, e in ipairs(entries) do if not e.read then n = n + 1 end end
		return n
	end

	function self.UnreadErrors()
		local n = 0
		for _, e in ipairs(entries) do if not e.read and isError(e) then n = n + 1 end end
		return n
	end

	return self
end

-- The live log --------------------------------------------------------------

-- Earlier versions saved the log to this file. It isn't read: a server could have written it.
local OLD_LOG_FILE = "codingmate/log.json"

--- The log for this game: empty, and any old saved log file is deleted.
function CodingMate.NewLiveLog()
	file.Delete(OLD_LOG_FILE)
	return LogClass.New()
end

CodingMate.Log = CodingMate.Log or CodingMate.NewLiveLog()
timer.Remove("CodingMate_LogSave") -- from an earlier version of this file

local function add(e) return CodingMate.Log.Add(e) end

-- Compile results of Claude's own writes: Claude already has them in the tool result,
-- so they go in as read (no "tell Claude" note for them).
hook.Add("CodingMate_Compiled", "CodingMate_Log", function(lang, title, compile)
	if not compile or compile.ok then return end
	for _, err in ipairs(compile.errors or {}) do
		add({ kind = lang, source = "compile", chipName = title, message = err.message, line = err.line, col = err.col, read = true })
	end
end)

-- E2 errors. Wiremod's server sends each chip error to the chip's owner only, through
-- WireLib.ClientError (net message wire_clienterror), which shows it as a notice. The same
-- message also carries a few Wiremod notices that aren't chip errors.
local NOT_CHIP_ERRORS = {
	"^FPGA: ", "^Wire error %(", "^This command has a 1 second anti spam protection",
	"^You do not have permission to halt this E2", "^You do not have permission to reset this E2",
}

--- The log entry for a message Wiremod sent this player through WireLib.ClientError, or nil
--- when it isn't an E2 chip error. chipByName(name) gives the id of the player's E2 chip with
--- that name, or nil (none, or more than one). recentUpload() gives { chip, name } of the
--- player's upload of the last few seconds, or nil.
--- Runtime errors start with "Expression 2 (name): ". The server's compile check sends the bare
--- compile error, which names no chip: it belongs to the chip the player just uploaded to.
function CodingMate.E2ServerError(message, chipByName, recentUpload)
	message = string.sub(tostring(message or ""), 1, MAX_MESSAGE * 2)
	if message == "" then return nil end
	for _, p in ipairs(NOT_CHIP_ERRORS) do
		if string.find(message, p) then return nil end
	end
	local e = { kind = "e2", source = "runtime", message = message }
	local name = string.match(message, "^Expression 2 %((.-)%): ")
	if name then
		e.chipName = name
		e.chip = chipByName(name)
	elseif string.find(message, "^json%a+ error: ") or string.find(message, "^von[%.%a]+ error: ") then
		-- E2's json and von functions report bad input this way while the chip runs.
	else
		e.source = "compile"
		local up = recentUpload and recentUpload()
		if up then e.chip, e.chipName = up.chip, up.name end
	end
	local line, col = string.match(message, "at line (%d+), char (%d+)")
	e.line, e.col = tonumber(line), tonumber(col)
	return e
end

--- Remembers the player's last E2 upload for 10 seconds. now() gives the time in seconds.
function CodingMate.NewRecentUpload(now)
	local last
	return {
		Note = function(chip, name) last = { chip = chip, name = name, at = now() } end,
		Get = function()
			if last and now() - last.at <= 10 then return { chip = last.chip, name = last.name } end
		end,
	}
end
CodingMate.RecentE2Upload = CodingMate.RecentE2Upload or CodingMate.NewRecentUpload(SysTime)

-- The id of the player's only E2 chip with this name.
local function myE2ChipByName(name)
	local found
	for _, c in ipairs(CodingMate.Chips.List()) do
		if c.kind == "e2" and c.name == name then
			if found then return nil end
			found = c.id
		end
	end
	return found
end

--- Logs an E2 error Wiremod sent. chipByName, schedule(delay, fn) and recentUpload are for tests.
function CodingMate.LogE2ServerError(message, chipByName, schedule, recentUpload)
	chipByName, schedule = chipByName or myE2ChipByName, schedule or CodingMate.After
	-- printTable lines wait for the next frame; ones the chip sent before this error go first.
	CodingMate.FlushServerChat()
	local e = CodingMate.E2ServerError(message, chipByName, recentUpload or CodingMate.RecentE2Upload.Get)
	if not e then return end
	if e.source == "compile" and e.chip then CodingMate.Chips.NoteE2CompileError(e.chip, e.message) end
	local entry = add(e)
	-- A chip that errors on its first run may not have reached this game yet: look again soon.
	if e.chipName and not e.chip then
		schedule(1, function()
			if entry.chip == nil then entry.chip = chipByName(e.chipName) end
		end)
	end
end

-- Starfall errors: this hook sees the owner's own client errors, and the server sends the
-- owner every other error of their chips exactly once.
-- An error from another player's client is only what that player's game says: any player
-- can send Starfall such a report with any text, and their name is theirs to choose. Logging
-- that text would let anyone put words in front of the AI, so only the fact is logged.
local OTHER_CLIENT_ERROR = "This chip's client code errored on another player's game. Their error text isn't shown, because any player can send text here. Errors on the player's own game are logged in full; if there are none, the code may only fail for others (for example a permission they haven't given)."
hook.Add("StarfallError", "CodingMate_Log", function(chip, owner, client, mainfile, message, traceback)
	if owner ~= LocalPlayer() or not IsValid(chip) then return end
	local msg = tostring(message or "")
	if IsValid(client) and client:IsPlayer() and client ~= LocalPlayer() then msg = OTHER_CLIENT_ERROR end
	add({ kind = "starfall", source = "runtime", chip = chip:EntIndex(), chipName = chip.name or mainfile, message = msg })
end)

-- Prints. A net message can only be read once, so the wrapper reads the values, logs
-- them, then replays the same values to the original receiver.
local function withReplay(queues, fn)
	local saved = {}
	for name, queue in pairs(queues) do
		local real = net[name]
		saved[name] = real
		net[name] = function(...)
			if #queue > 0 then return table.remove(queue, 1) end
			return real(...)
		end
	end
	local ok, err = pcall(fn)
	for name, f in pairs(saved) do net[name] = f end
	if not ok then ErrorNoHalt("[CodingMate] print receiver: " .. tostring(err) .. "\n") end
end

-- Print text is cut to what the log keeps before it's trimmed: trimming a long run of spaces
-- takes time that grows with the square of its length, and would freeze the game.
local function trimmed(text)
	return string.Trim(string.sub(text, 1, MAX_MESSAGE * 2))
end

local function joinPrint(parts)
	local out = {}
	for _, v in ipairs(parts) do
		if not istable(v) then out[#out + 1] = tostring(v) end -- skip Color tables
	end
	return trimmed(table.concat(out))
end

local function wrapE2ServerErrors()
	CodingMate.WrapOnce(net.Receivers, "wire_clienterror", "e2_clienterror", function(orig)
		return function(len, ply)
			local message = net.ReadString()
			local ok, err = pcall(CodingMate.LogE2ServerError, message)
			if not ok then ErrorNoHalt("[CodingMate] E2 error capture: " .. tostring(err) .. "\n") end
			withReplay({ ReadString = { message } }, function() orig(len, ply) end)
		end
	end)
end

-- E2's printTable sends each line as a plain server chat line (Player:ChatPrint), which
-- doesn't say which chip sent it. Its lines have a fixed shape, so they can be picked out of
-- the other chat lines the server sends at the same moment.
local PRINTTABLE_NOTICES = {
	"^Table has more than %d+ %(%d+%) elements%. PrintTable cancelled to prevent lag$",
	"^PrintTable attempted to print too much%. PrintTable was cancelled to prevent lag$",
}

local function isPrintTableValue(line)
	if string.find(line, "^\t*[^\t]+\t=\t") then return true end
	for _, p in ipairs(PRINTTABLE_NOTICES) do
		if string.find(line, p) then return true end
	end
	return false
end

--- The E2 printTable output among chat lines the server sent at one moment, or nil when
--- there is none. A "key:" line (a nested table) only counts next to "key = value" lines.
function CodingMate.PrintTableText(lines)
	local out, values = {}, 0
	for _, line in ipairs(lines) do
		if isPrintTableValue(line) then
			values = values + 1
			out[#out + 1] = line
		elseif string.find(line, "^\t*[^\t]+:$") then
			out[#out + 1] = line
		end
	end
	return values > 0 and table.concat(out, "\n") or nil
end

local MAX_CHAT_LINES = 200
local chatLines = {}

--- Logs the printTable output among the server chat lines that arrived together.
function CodingMate.FlushServerChat()
	local lines = chatLines
	chatLines = {}
	local text = #lines > 0 and CodingMate.PrintTableText(lines)
	if text then add({ kind = "e2", source = "print", message = text }) end
end

--- A chat line the server sent. Lines that arrive together are looked at together, once
--- the game has handled them all (the next frame).
function CodingMate.NoteServerChat(text)
	if #chatLines >= MAX_CHAT_LINES then return end
	if #chatLines == 0 then CodingMate.After(0, CodingMate.FlushServerChat) end
	chatLines[#chatLines + 1] = string.sub(tostring(text), 1, 500)
end

hook.Add("ChatText", "CodingMate_Log", function(index, _, text, kind)
	if index == 0 and kind == "none" and isstring(text) then CodingMate.NoteServerChat(text) end
end)

local function wrapE2Print()
	CodingMate.WrapOnce(net.Receivers, "wire_expression2_print", "e2_print", function(orig)
		return function(len, ply)
			local s = net.ReadString()
			if s ~= "" then add({ kind = "e2", source = "print", message = s }) end
			withReplay({ ReadString = { s } }, function() orig(len, ply) end)
		end
	end)
end

--- The log text of an E2 printColor message, or nil when it isn't the player's own chip
--- output. `sender` is the chip's owner: printColorDriver lets anyone's chip print into
--- the chat of whoever sits in their seat, and that's not the player's chip.
function CodingMate.E2PrintColorText(sender, parts)
	if sender ~= LocalPlayer() then return nil end
	local text = joinPrint(parts)
	return text ~= "" and text or nil
end

-- Wiremod's printColor message: the sender, a console flag, then values each led by a
-- 4-bit type (1 number, 2 string, 3 colour, 4 entity) up to a 0 (cl_debug.lua).
local PRINTCOLOR_READERS = {
	[1] = { "ReadDouble", function(v) return tostring(v) end },
	[2] = { "ReadString", function(v) return v end },
	[3] = { "ReadColor", function(v) return v end },
	[4] = { "ReadEntity", function(e) return IsValid(e) and (e:IsPlayer() and e:GetName() or e:GetClass()) or "NULL" end },
}

local function wrapE2PrintColor()
	local key = "wire_expression2_printcolor" -- net.Receive keeps names in lower case
	CodingMate.WrapOnce(net.Receivers, key, "e2_printcolor", function(orig) return function(len, ply)
		local queues = { ReadPlayer = {}, ReadBool = {}, ReadUInt = {}, ReadDouble = {}, ReadString = {}, ReadColor = {}, ReadEntity = {} }
		local sender = net.ReadPlayer()
		local console = net.ReadBool()
		queues.ReadPlayer[1], queues.ReadBool[1] = sender, console
		local parts = {}
		for _ = 1, 1024 do
			local kind = net.ReadUInt(4)
			table.insert(queues.ReadUInt, kind)
			local reader = PRINTCOLOR_READERS[kind]
			if not reader then break end
			local value = reader[1] == "ReadColor" and net.ReadColor(false) or net[reader[1]]()
			table.insert(queues[reader[1]], value)
			parts[#parts + 1] = reader[2](value)
		end
		local text = CodingMate.E2PrintColorText(sender, parts)
		if text then add({ kind = "e2", source = "print", message = text }) end
		withReplay(queues, function() orig(len, ply) end)
	end end)
end

--- Is a starfall_print message output of a chip, rather than a Starfall server notice
--- (for example another player's chip killed for CPU) or printHud text from a HUD chip
--- (which may be someone else's)? Only chip output belongs in the player's log.
function CodingMate.SFPrintIsChipOutput(console, parts)
	local first, second = parts[1], parts[2]
	if console and #parts == 1 and isstring(first) and string.StartWith(first, "[Starfall] ") then return false end
	if istable(first) and first.r == 5 and first.g == 125 and first.b == 222 and second == "[SF] " then return false end
	return true
end

local function wrapSFPrint()
	CodingMate.WrapOnce(net.Receivers, "starfall_print", "sf_print", function(orig)
		return function(len, ply)
			local console = net.ReadBool()
			local n = net.ReadUInt(32)
			local parts = {}
			for i = 1, n do parts[i] = net.ReadType() end
			local text = joinPrint(parts)
			if text ~= "" and CodingMate.SFPrintIsChipOutput(console, parts) then
				add({ kind = "starfall", source = "print", message = text })
			end
			withReplay({ ReadBool = { console }, ReadUInt = { n }, ReadType = table.Copy(parts) }, function() orig(len, ply) end)
		end
	end)
end

-- Starfall's client-side print (in a chip's client or shared code) goes straight to chat
-- on the owner's client, with no net message to catch. So the print function of each of
-- the player's own chip instances is wrapped as the instance is made.
local function logSFClientPrint(instance, ...)
	local out = {}
	for i = 1, select("#", ...) do
		local v = select(i, ...)
		if getmetatable(v) ~= "Color" then out[#out + 1] = tostring(v) end -- Starfall colours only tint
	end
	local text = trimmed(table.concat(out, "\t"))
	if text == "" then return end
	local chip = instance.entity
	add({ kind = "starfall", source = "print", chip = IsValid(chip) and chip:EntIndex() or nil,
		chipName = IsValid(chip) and chip.name or instance.mainfile, message = text })
end

--- Wraps `print` of a Starfall instance owned by the player; other instances are left alone.
function CodingMate.WrapSFInstancePrint(instance)
	if instance.player ~= LocalPlayer() then return end
	local env = instance.env
	local orig = env and env.print
	if not isfunction(orig) then return end
	env.print = function(...)
		pcall(logSFClientPrint, instance, ...)
		return orig(...)
	end
end

hook.Add("StarfallPostInstanceCompile", "CodingMate_Log", function(instance)
	if CodingMate.OldAddonLoaded() then return end
	CodingMate.WrapSFInstancePrint(instance)
end)

-- Compile errors when the player uploads broken E2 code with the tool (E2 refuses the
-- upload and only shows a notice, so nothing would reach the log otherwise).
local function wrapE2Upload()
	if not WireLib then return end
	CodingMate.WrapOnce(WireLib, "Expression2Upload", "e2_upload", function(orig) return function(targetEntID, code, filepath, ...)
		pcall(function()
			local src = code
			if filepath then src = file.Read(filepath) end
			if not src and wire_expression2_editor then src = wire_expression2_editor:GetCode() end
			local target = isentity(targetEntID) and targetEntID or (targetEntID and Entity(targetEntID))
			if IsValid(target) then CodingMate.RecentE2Upload.Note(target:EntIndex(), CodingMate.Chips.Name(target)) end
			if not isstring(src) or not E2Lib then return end
			local result = CodingMate.Editors.e2.Validate(src)
			if result.ok then return end
			local first = result.errors[1]
			if first and string.find(first.message, "Loading extensions", 1, true) then return end
			for _, err in ipairs(result.errors) do
				add({ kind = "e2", source = "compile", chip = IsValid(target) and target:EntIndex() or nil,
					chipName = IsValid(target) and CodingMate.Chips.Name(target) or nil, message = err.message, line = err.line, col = err.col })
			end
		end)
		return orig(targetEntID, code, filepath, ...)
	end end)
end

-- Explicit validation in either editor (the player clicked the validation bar): log its
-- compile errors. Automatic validation while typing is not logged.
local function wrapValidate(frame, lang)
	if not IsValid(frame) or frame.CodingMateValidate then return end
	local orig = frame.Validate
	frame.CodingMateValidate = true
	frame.Validate = function(f, gotoerror, ...)
		local r = orig(f, gotoerror, ...)
		if gotoerror and not CodingMate.Typer.IsRunning() then
			pcall(function()
				local ed = CodingMate.Editors[lang]
				local panel = ed.ActiveTab()
				if not panel then return end
				local result = ed.Validate(ed.GetCode(panel))
				for _, err in ipairs(result.errors) do
					add({ kind = lang, source = "compile", chipName = ed.Title(panel), message = err.message, line = err.line, col = err.col })
				end
			end)
		end
		return r
	end
end

hook.Add("WireEditorOpen", "CodingMate_Log", function(frame)
	if frame == wire_expression2_editor then wrapValidate(frame, "e2") end
end)
hook.Add("StarfallEditorOpen", "CodingMate_Log", function()
	if SF and SF.Editor then wrapValidate(SF.Editor.editor, "starfall") end
end)

function CodingMate.InstallCapture()
	if CodingMate.OldAddonLoaded() then CodingMate.WarnOldAddon() return end
	wrapE2ServerErrors()
	wrapE2Print()
	wrapE2PrintColor()
	wrapSFPrint()
	wrapE2Upload()
	CodingMate.Chips.CaptureRefusals()
	if wire_expression2_editor then wrapValidate(wire_expression2_editor, "e2") end
	if SF and SF.Editor and SF.Editor.editor then wrapValidate(SF.Editor.editor, "starfall") end
end
-- Wiremod and Starfall may register their receivers after us, and can re-register them
-- (WrapOnce wraps each one once).
timer.Create("CodingMate_Capture", 5, 0, CodingMate.InstallCapture)
hook.Add("InitPostEntity", "CodingMate_Capture", CodingMate.InstallCapture)
CodingMate.InstallCapture()

-- Commands -------------------------------------------------------------------

CodingMate.RegisterCommand("get_logs", function(args, reply)
	local entries, more = CodingMate.Log.Query({
		since = args.since, chip = args.chip, unreadOnly = args.unreadOnly == true,
		errorsOnly = args.errorsOnly == true, limit = tonumber(args.limit) or 50,
	})
	reply(true, { entries = entries, more = more })
end)

CodingMate.RegisterCommand("clear_logs", function(args, reply)
	reply(true, { cleared = CodingMate.Log.Clear() })
end)
