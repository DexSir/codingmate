-- Server: catch Expression 2 runtime errors and send them to the chip's owner only.
-- (Starfall already sends every error to the owner's client; cl_log.lua picks those up.)
-- Throttle per chip: an identical message within 1 s is merged into a later send that
-- carries a count, and a chip gets at most 5 sends per second.
CodingMate = CodingMate or {}

local MERGE_WINDOW = 1
local MAX_SENDS_PER_SEC = 5
local MAX_MESSAGE = 1024

local state = setmetatable({}, { __mode = "k" }) -- chip -> throttle state

local function ownerOf(ent)
	if ent.CPPIGetOwner then
		local o = ent:CPPIGetOwner()
		if IsValid(o) and o:IsPlayer() then return o end
		return nil -- prop protection knows no player owner: send to nobody
	end
	local p = ent.player
	if IsValid(p) and p:IsPlayer() then return p end
	return nil
end

local function send(ent, ply, kind, source, message, count)
	net.Start("codingmate_log")
	net.WriteString(kind)
	net.WriteString(source)
	net.WriteUInt(ent:EntIndex(), 16)
	net.WriteString(tostring(ent.name or ""))
	net.WriteString(string.sub(message, 1, MAX_MESSAGE))
	net.WriteUInt(math.Clamp(count, 1, 65535), 16)
	net.Send(ply)
end

local function stateFor(ent)
	local s = state[ent]
	if not s then
		s = { windowStart = 0, sends = 0, lastSent = {}, pending = {} }
		state[ent] = s
	end
	local now = SysTime()
	if now - s.windowStart >= 1 then
		s.windowStart = now
		s.sends = 0
	end
	return s, now
end

function CodingMate.Capture(ent, kind, source, message)
	if not IsValid(ent) then return end
	local ply = ownerOf(ent)
	if not ply then return end
	message = tostring(message or "")
	local s, now = stateFor(ent)
	local last = s.lastSent[message]
	if (not last or now - last >= MERGE_WINDOW) and s.sends < MAX_SENDS_PER_SEC then
		send(ent, ply, kind, source, message, 1)
		s.sends = s.sends + 1
		s.lastSent[message] = now
	else
		local p = s.pending[message]
		if p then p.count = p.count + 1 else s.pending[message] = { count = 1, kind = kind, source = source } end
	end
end

-- Send what the throttle held back, merged with its count.
timer.Create("CodingMate_CaptureFlush", MERGE_WINDOW, 0, function()
	for ent, _ in pairs(state) do
		if not IsValid(ent) then
			state[ent] = nil
		else
			local s, now = stateFor(ent)
			local ply = ownerOf(ent)
			for message, p in pairs(s.pending) do
				if not ply or s.sends >= MAX_SENDS_PER_SEC then break end
				send(ent, ply, p.kind, p.source, message, p.count)
				s.sends = s.sends + 1
				s.lastSent[message] = now
				s.pending[message] = nil
			end
			for message, t in pairs(s.lastSent) do
				if now - t > MERGE_WINDOW * 2 and not s.pending[message] then s.lastSent[message] = nil end
			end
		end
	end
end)

-- Wrap ENT:Error(message, overlaytext) of the E2 chip (entities/gmod_wire_expression2/init.lua).
-- E2 reports compile failures through the same Error, from inside ENT:CompileCode, so
-- CompileCode is wrapped too and marks the chip while it runs.
-- Each chip keeps its own copy of these functions from when it spawned, so chips that
-- already exist are patched as well, not only the entity class.
CodingMate.E2Originals = CodingMate.E2Originals or {}
local O = CodingMate.E2Originals

local function errorWrapper(self, message, ...)
	pcall(CodingMate.Capture, self, "e2", self.CodingMateCompiling and "compile" or "runtime", message)
	return O.Error(self, message, ...)
end

local function compileWrapper(self, ...)
	self.CodingMateCompiling = true
	local function done(ok, ...)
		self.CodingMateCompiling = nil
		if not ok then error((...), 0) end
		return ...
	end
	return done(pcall(O.CompileCode, self, ...))
end

local function wrapE2Error()
	if CodingMate.OldAddonLoaded() then CodingMate.WarnOldAddon() return end
	local stored = scripted_ents.GetStored("gmod_wire_expression2")
	local t = stored and stored.t
	if not t then return end
	-- Remember Wiremod's own functions; again if Wiremod reloaded and replaced ours.
	if t.Error and t.Error ~= CodingMate.E2ErrorWrapper then O.Error = t.Error end
	if t.CompileCode and t.CompileCode ~= CodingMate.E2CompileWrapper then O.CompileCode = t.CompileCode end
	if not (O.Error and O.CompileCode) then return end
	CodingMate.E2ErrorWrapper, CodingMate.E2CompileWrapper = errorWrapper, compileWrapper
	t.Error, t.CompileCode = errorWrapper, compileWrapper
	for _, ent in ipairs(ents.FindByClass("gmod_wire_expression2")) do
		if ent.Error ~= errorWrapper then ent.Error = errorWrapper end
		if ent.CompileCode ~= compileWrapper then ent.CompileCode = compileWrapper end
	end
end

hook.Add("InitPostEntity", "CodingMate_Capture", wrapE2Error)
timer.Create("CodingMate_CaptureWrap", 5, 0, wrapE2Error) -- Wiremod may load or reload after us
wrapE2Error()
