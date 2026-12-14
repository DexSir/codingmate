-- The error/output log Claude reads with get_logs, and everything that feeds it:
-- compile results, E2 runtime errors (from the server), Starfall errors, E2/Starfall prints.
CodingMate = CodingMate or {}

local MAX_ENTRIES = 200
local MAX_MESSAGE = 1024

local LogClass = {}
CodingMate.LogClass = LogClass

--- A log. `path` (relative to data/) persists it at most once a second; nil keeps it in memory.
function LogClass.New(path)
	local entries, nextId, dirty = {}, 1, false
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
				dirty = true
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
		dirty = true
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
			if not e.read then e.read = true dirty = true end
		end
		return out, first - 1
	end

	function self.Clear()
		local n = #entries
		entries = {}
		dirty = true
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

	function self.Save()
		if not path or not dirty then return end
		dirty = false
		file.Write(path, util.TableToJSON({ nextId = nextId, entries = entries }))
	end

	function self.Load()
		if not path then return end
		local data = util.JSONToTable(file.Read(path, "DATA") or "")
		if istable(data) and istable(data.entries) then
			entries = data.entries
			nextId = tonumber(data.nextId) or (#entries + 1)
			-- Saved entries are from an earlier game: entity numbers get reused, so the old
			-- chip number would point at whatever has it now. The chip's name is kept.
			for _, e in ipairs(entries) do e.chip = nil end
		end
	end

	return self
end

-- The live log --------------------------------------------------------------

file.CreateDir("codingmate")
CodingMate.Log = CodingMate.Log or LogClass.New("codingmate/log.json")
if not CodingMate.LogLoaded then
	CodingMate.Log.Load()
	CodingMate.LogLoaded = true
end
timer.Create("CodingMate_LogSave", 1, 0, function() CodingMate.Log.Save() end)

local function add(e) CodingMate.Log.Add(e) end

-- Compile results of Claude's own writes: Claude already has them in the tool result,
-- so they go in as read (no "tell Claude" note for them).
hook.Add("CodingMate_Compiled", "CodingMate_Log", function(lang, title, compile)
	if not compile or compile.ok then return end
	for _, err in ipairs(compile.errors or {}) do
		add({ kind = lang, source = "compile", chipName = title, message = err.message, line = err.line, col = err.col, read = true })
	end
end)

-- E2 runtime errors, sent by the server to this chip's owner only (sv_capture.lua).
net.Receive("codingmate_log", function()
	local kind, source = net.ReadString(), net.ReadString()
	local chip, chipName = net.ReadUInt(16), net.ReadString()
	local message, count = net.ReadString(), net.ReadUInt(16)
	add({ kind = kind, source = source, chip = chip > 0 and chip or nil, chipName = chipName, message = message, count = math.max(count, 1) })
end)

-- Starfall errors: this hook sees the owner's own client errors, and the server sends the
-- owner every other error of their chips exactly once.
hook.Add("StarfallError", "CodingMate_Log", function(chip, owner, client, mainfile, message, traceback)
	if owner ~= LocalPlayer() or not IsValid(chip) then return end
	local msg = tostring(message or "")
	if IsValid(client) and client:IsPlayer() and client ~= LocalPlayer() then
		msg = msg .. " (on " .. client:Nick() .. "'s client)"
	end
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

local function joinPrint(parts)
	local out = {}
	for _, v in ipairs(parts) do
		if not istable(v) then out[#out + 1] = tostring(v) end -- skip Color tables
	end
	return string.Trim(table.concat(out))
end

local function wrapE2Print()
	local orig = net.Receivers["wire_expression2_print"]
	if not orig or orig == CodingMate.E2PrintWrapper then return end
	local function wrapper(len, ply)
		local s = net.ReadString()
		if s ~= "" then add({ kind = "e2", source = "print", message = s }) end
		withReplay({ ReadString = { s } }, function() orig(len, ply) end)
	end
	CodingMate.E2PrintWrapper = wrapper
	net.Receivers["wire_expression2_print"] = wrapper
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
	local orig = net.Receivers["starfall_print"]
	if not orig or orig == CodingMate.SFPrintWrapper then return end
	local function wrapper(len, ply)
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
	CodingMate.SFPrintWrapper = wrapper
	net.Receivers["starfall_print"] = wrapper
end

-- Compile errors when the player uploads broken E2 code with the tool (E2 refuses the
-- upload and only shows a notice, so nothing would reach the log otherwise).
local function wrapE2Upload()
	if not (WireLib and WireLib.Expression2Upload) or WireLib.Expression2Upload == CodingMate.E2UploadWrapper then return end
	local orig = WireLib.Expression2Upload
	local function wrapper(targetEntID, code, filepath, ...)
		pcall(function()
			local src = code
			if filepath then src = file.Read(filepath) end
			if not src and wire_expression2_editor then src = wire_expression2_editor:GetCode() end
			local target = isentity(targetEntID) and targetEntID or (targetEntID and Entity(targetEntID))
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
	end
	CodingMate.E2UploadWrapper = wrapper
	WireLib.Expression2Upload = wrapper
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
	wrapE2Print()
	wrapSFPrint()
	wrapE2Upload()
	if wire_expression2_editor then wrapValidate(wire_expression2_editor, "e2") end
	if SF and SF.Editor and SF.Editor.editor then wrapValidate(SF.Editor.editor, "starfall") end
end
-- Wiremod and Starfall may register their receivers after us, and can re-register them.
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
