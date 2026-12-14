-- The player's own placed chips: list them, and load an editor tab's code onto one.
-- CodingMate never spawns chips; the server still checks every upload with prop protection.
CodingMate = CodingMate or {}
CodingMate.Chips = CodingMate.Chips or {}
local Chips = CodingMate.Chips
local Tabs = CodingMate.Tabs

local KIND_BY_CLASS = { gmod_wire_expression2 = "e2", starfall_processor = "starfall" }
local LABEL = { e2 = "E2", starfall = "Starfall" }

function Chips.Kind(ent)
	return IsValid(ent) and KIND_BY_CLASS[ent:GetClass()] or nil
end

function Chips.IsMine(ent)
	local me = LocalPlayer()
	-- Prop protection decides when it knows a player owner. Some never learn who placed a
	-- chip (ACF's stand-in answers "the world" for every tool-placed chip); then the chip's
	-- own owner decides, as without prop protection.
	local hasPP = ent.CPPIGetOwner ~= nil
	local pp = hasPP and ent:CPPIGetOwner() or nil
	if IsValid(pp) and pp:IsPlayer() then return pp == me end
	local kind = Chips.Kind(ent)
	if kind == "e2" then
		-- The server still checks prop protection on every E2 upload.
		return ent.GetInstancePlayer ~= nil and ent:GetInstancePlayer() == me
	end
	if kind == "starfall" then
		-- Starfall takes pushed code from the last uploader without asking prop protection,
		-- so with prop protection there, only its "the world" stand-in lets the chip decide.
		if hasPP and pp ~= game.GetWorld() then return false end
		return ent.owner == me
	end
	return false
end

function Chips.Name(ent)
	if Chips.Kind(ent) == "e2" then
		local n = ent.GetInstanceName and ent:GetInstanceName() or ""
		return n ~= "" and n or "(no name)"
	end
	return ent.name or (ent.sfdata and ent.sfdata.mainfile) or "(no name)"
end

-- Best effort from what the client sees: E2 turns its chip red on an error, Starfall marks
-- client-side errors on the entity. The log (get_logs) has the details.
function Chips.IsErroring(ent)
	if Chips.Kind(ent) == "e2" then
		local c = ent:GetColor()
		return c.r == 255 and c.g == 0 and c.b == 0
	end
	return ent.error ~= nil
end

local function aimedEnt()
	local tr = LocalPlayer():GetEyeTrace()
	return tr and tr.Entity or NULL
end

function Chips.List()
	local aimed = aimedEnt()
	local out = {}
	for class, kind in pairs(KIND_BY_CLASS) do
		for _, ent in ipairs(ents.FindByClass(class)) do
			if Chips.IsMine(ent) then
				out[#out + 1] = { id = ent:EntIndex(), kind = kind, name = Chips.Name(ent), erroring = Chips.IsErroring(ent), aimed = ent == aimed }
			end
		end
	end
	table.sort(out, function(a, b) return a.id < b.id end)
	return out
end

-- Which editor a tab belongs to.
local function langOfPanel(panel)
	for lang, ed in pairs(CodingMate.Editors) do
		if ed.IsAvailable() then
			for _, t in ipairs(ed.ListTabs()) do
				if t.panel == panel then return lang, ed end
			end
		end
	end
	return nil
end

local function resolveChip(chip)
	if chip == nil or chip == "aim" then
		local ent = aimedEnt()
		if not Chips.Kind(ent) then return nil, "No chip under your crosshair." end
		if not Chips.IsMine(ent) then return nil, "Chip " .. ent:EntIndex() .. " isn't yours." end
		return ent
	end
	local id = tonumber(chip)
	local ent = id and Entity(id) or NULL
	if not Chips.Kind(ent) then
		return nil, "Chip " .. tostring(chip) .. " isn't in the player's game right now: it was removed, or it's too far away for the game to know about it (E2 chips are only sent to players near them). Ask the player to go near it or aim at it, then use list_chips."
	end
	if not Chips.IsMine(ent) then return nil, "Chip " .. id .. " isn't yours." end
	return ent
end

local function resolveTab(tab, kind, id)
	if tab == nil then
		local ed = CodingMate.Editors[kind]
		local panel = ed and ed.IsAvailable() and ed.IsOpen() and ed.ActiveTab() or nil
		if not panel then return nil, "No " .. LABEL[kind] .. " tab is open to load from." end
		return panel, ed
	end
	local panel = Tabs.Panel(tab)
	local lang, ed = nil, nil
	if panel then lang, ed = langOfPanel(panel) end
	if not lang then return nil, "No tab with id " .. tostring(tab) .. " (it may have been closed). Use list_tabs." end
	if lang ~= kind then
		return nil, "Tab " .. tab .. " is " .. LABEL[lang] .. " code but chip " .. id .. " is " .. LABEL[kind] .. "."
	end
	return panel, ed
end

-- E2's upload records the editor's *active* tab's file on the chip. It can't be given the
-- uploaded tab's path directly (Wiremod would then re-read the code from that file), so the
-- editor reports that path for the length of the call.
local function e2Upload(id, code, tabPath)
	local f = wire_expression2_editor
	if not (IsValid(f) and tabPath) then return WireLib.Expression2Upload(id, code) end
	local own = rawget(f:GetTable(), "GetChosenFile")
	f.GetChosenFile = function() return tabPath end
	local ok, err = pcall(WireLib.Expression2Upload, id, code)
	f.GetChosenFile = own
	if not ok then error(err, 0) end
end

-- Wiremod's notice when it uploads before the function list arrived: a warning, not a refusal.
local NOT_A_REFUSAL = "function data has not been transferred"

--- Runs fn while noting the first error notice Wiremod shows; returns that notice, or nil.
--- Wiremod's own upload checks (already uploading, file unreadable, doesn't compile) refuse
--- with nothing but such a notice.
local function catchNotice(fn)
	local orig = WireLib.AddNotify
	local notice
	WireLib.AddNotify = function(a, b, ...)
		local msg = isstring(a) and a or b -- called as (msg, ...) or (ply, msg, ...)
		if notice == nil and isstring(msg) and not string.find(msg, NOT_A_REFUSAL, 1, true) then notice = msg end
		return orig(a, b, ...)
	end
	local ok, err = pcall(fn)
	WireLib.AddNotify = orig
	if not ok then error(err, 0) end
	return notice
end

--- Loads code onto a chip. Returns true, or false and why not. For E2 the server may still
--- refuse afterwards (see AwaitE2Refusal).
function Chips.Upload(ent, kind, code, tabPath)
	if kind == "e2" then
		local notice = catchNotice(function() e2Upload(ent:EntIndex(), code, tabPath) end)
		if notice then return false, "Wiremod didn't upload to chip " .. ent:EntIndex() .. ": " .. notice end
		return true
	end
	local sfdata = ent.sfdata
	if not (sfdata and sfdata.mainfile and sfdata.files) then
		return false, "Chip " .. ent:EntIndex() .. " has no code on your side yet. Upload to it once with the Starfall tool, then try again."
	end
	-- Starfall's server silently ignores code pushed by anyone but the chip's last uploader.
	local owner = sfdata.owner
	if owner ~= nil and owner ~= LocalPlayer() then
		local who = (IsValid(owner) and owner:IsPlayer()) and owner:Nick() or "someone else"
		return false, "Chip " .. ent:EntIndex() .. "'s code was last uploaded by " .. who
			.. ", so Starfall only takes new code from them. Upload to it once yourself with the Starfall tool, then try again."
	end
	local files = table.Copy(sfdata.files) -- keep the chip's included files, swap in the main one
	files[sfdata.mainfile] = code
	SF.PushStarfall(ent, { files = files, mainfile = sfdata.mainfile })
	return true
end

-- The server's refusals of E2 uploads (prop protection, already uploading) come back as a
-- net message that Wiremod only shows as a notice; the last one is kept here.
local E2_CONFIRM_S = 1.5 -- a refusal comes back within one round trip to the server

function Chips.NoteE2Refusal(reason, at)
	Chips.lastE2Refusal = { reason = tostring(reason), at = at or SysTime() }
end

-- The server's own compile check can still fail after it accepted the upload (a hook on the
-- server, or an extension it doesn't have); the log notes the last such error here.
function Chips.NoteE2CompileError(chip, message, at)
	Chips.lastE2CompileError = { chip = chip, message = tostring(message), at = at or SysTime() }
end

--- Waits E2_CONFIRM_S, then calls done(reason) if the server refused an upload sent at
--- `since`, or done(nil). schedule(delay, fn) defaults to real time.
function Chips.AwaitE2Refusal(since, done, schedule)
	(schedule or CodingMate.After)(E2_CONFIRM_S, function()
		local r = Chips.lastE2Refusal
		done((r and r.at >= since) and r.reason or nil)
	end)
end

function Chips.CaptureRefusals()
	if not net.Receivers["wire_expression2_upload"] then return end
	CodingMate.WrapOnce(net.Receivers, "wire_expression2_upload", "e2_upload_refusal", function(orig)
		return function(len, ply)
			local reason = net.ReadString()
			Chips.NoteE2Refusal(reason)
			local real = net.ReadString
			net.ReadString = function() net.ReadString = real return reason end
			local ok, err = pcall(orig, len, ply)
			net.ReadString = real
			if not ok then ErrorNoHalt("[CodingMate] upload receiver: " .. tostring(err) .. "\n") end
		end
	end)
end

--- The last step of update_chip, once the editor can compile-check (`ready`) or gave up
--- waiting. Nothing is loaded if the command was already answered (`answered()`): the AI
--- has been told it failed by then. schedule(delay, fn) defaults to real time.
function Chips.FinishUpdate(ent, kind, panel, ed, ready, reply, answered, schedule)
	if answered and answered() then return end
	local id = ent:EntIndex()
	if not (IsValid(ent) and IsValid(panel)) then
		return reply(false, "Chip " .. id .. " or its tab went away before the code could be checked.")
	end
	if not Chips.IsMine(ent) then return reply(false, "Chip " .. id .. " isn't yours.") end
	if not ready then
		return reply(false, "Chip " .. id .. " wasn't updated: the server is still sending E2's function list to the game, so the code can't be checked yet. Try again in a few seconds.")
	end
	local code = ed.GetCode(panel)
	local compile = ed.Validate(code)
	if not compile.ok then
		local e = compile.errors[1] or {}
		return reply(false, "Tab " .. tostring(Tabs.IdFor(panel, false)) .. " doesn't compile, so chip " .. id .. " wasn't updated: "
			.. (e.line and ("line " .. e.line .. ": ") or "") .. tostring(e.message))
	end
	local since = SysTime()
	local ok, uerr = Chips.Upload(ent, kind, code, ed.FilePath and ed.FilePath(panel) or nil)
	if not ok then return reply(false, uerr) end
	local result = { chip = id, kind = kind, name = Chips.Name(ent), uploaded = true }
	if kind ~= "e2" then return reply(true, result) end
	Chips.AwaitE2Refusal(since, function(reason)
		if reason then return reply(false, "The server refused the upload to chip " .. id .. ": " .. reason) end
		local ce = Chips.lastE2CompileError
		if ce and ce.chip == id and ce.at >= since then
			return reply(false, "Chip " .. id .. " got the code, but the server's compile check failed, so the chip isn't running: " .. ce.message)
		end
		reply(true, result)
	end, schedule)
end

CodingMate.RegisterCommand("list_chips", function(args, reply)
	reply(true, { chips = Chips.List() })
end)

CodingMate.RegisterCommand("update_chip", function(args, reply, answered)
	local ent, err = resolveChip(args.chip)
	if not ent then return reply(false, err) end
	local kind, id = Chips.Kind(ent), ent:EntIndex()
	local panel, ed = resolveTab(args.tab, kind, id)
	if not panel then return reply(false, ed) end

	CodingMate.Editing.whenReady(ed, function(ready)
		local ran, ferr = pcall(Chips.FinishUpdate, ent, kind, panel, ed, ready, reply, answered)
		if not ran then reply(false, "CodingMate hit an error loading the code onto chip " .. id .. ": " .. tostring(ferr)) end
	end)
end)
