-- The shared-folder link with the CodingMate MCP server (garrysmod/data/codingmate/).
-- inbox/<id>.json  : commands from the MCP server (one at a time)
-- outbox/<id>.json : our answers (written as .part.txt, then renamed)
-- heartbeat.json   : rewritten every second so the MCP server knows we're alive
-- Any server's Lua can write files there too, so only commands written while this game runs
-- are run: a command left from an earlier game (perhaps planted by another server) never is.
CodingMate = CodingMate or {}
CodingMate.Bridge = CodingMate.Bridge or {}

local STALE_COMMAND_S = 30
local BUSY_LIMIT_S = 30 -- longer than any command takes (typing is capped at a few seconds)

local Bridge = {}
Bridge.__index = Bridge

--- dir: folder under data/. commands: name -> handler (defaults to CodingMate.Commands).
function CodingMate.Bridge.New(dir, commands)
	-- since: commands written before this (os.time) aren't run.
	return setmetatable({ dir = dir, commands = commands, busy = false, clock = SysTime, since = os.time() }, Bridge)
end

function Bridge:Ensure()
	file.CreateDir(self.dir .. "/inbox")
	file.CreateDir(self.dir .. "/outbox")
end

--- Deletes every waiting command, unrun.
function Bridge:ClearInbox()
	for _, name in ipairs(file.Find(self.dir .. "/inbox/*", "DATA")) do
		file.Delete(self.dir .. "/inbox/" .. name)
	end
end

function Bridge:WriteResult(id, ok, payload)
	local body = { id = id, ok = ok }
	if ok then body.result = payload or {} else body.error = tostring(payload) end
	local encoded, json = pcall(util.TableToJSON, body)
	if not encoded or not json then
		json = util.TableToJSON({ id = id, ok = false, error = "CodingMate couldn't encode the result: " .. tostring(json) })
	end
	local part = self.dir .. "/outbox/" .. id .. ".part.txt"
	file.Write(part, json)
	if not file.Rename(part, self.dir .. "/outbox/" .. id .. ".json") then
		file.Delete(part)
		ErrorNoHalt("[CodingMate] couldn't publish the result for " .. id .. "\n")
	end
end

function Bridge:Dispatch(msg)
	local id = tostring(msg.id)
	self.busy = true
	self.busySince = self.clock()
	local done = false
	local function reply(ok, payload)
		if done then return end
		done = true
		self.busy = false
		self.giveUp = nil
		self:WriteResult(id, ok, payload)
	end
	-- If a handler never answers (a bug), don't hold every later command back forever.
	self.giveUp = function() reply(false, "CodingMate gave up on this command: it never finished in GMod. Try again.") end
	local handlers = self.commands or CodingMate.Commands
	local fn = handlers[msg.cmd]
	if not fn then return reply(false, "Unknown command: " .. tostring(msg.cmd)) end
	-- A handler that finishes later checks this first: once the command was answered (or
	-- given up on), the AI has been told it failed, so it must not still change anything.
	local function answered() return done end
	local ran, err = pcall(fn, istable(msg.args) and msg.args or {}, reply, answered)
	if not ran then reply(false, err) end
end

function Bridge:Poll()
	if self.busy then
		if self.giveUp and self.clock() - self.busySince > BUSY_LIMIT_S then self.giveUp() end
		return
	end
	local files = file.Find(self.dir .. "/inbox/*.json", "DATA", "nameasc")
	for _, name in ipairs(files) do
		local path = self.dir .. "/inbox/" .. name
		local written = file.Time(path, "DATA") or 0
		local raw = file.Read(path, "DATA")
		file.Delete(path)
		if written >= self.since and os.time() - written <= STALE_COMMAND_S then
			local msg = raw and util.JSONToTable(raw)
			-- The id names the answer file, so only plain ids (the MCP server sends UUIDs) count.
			if istable(msg) and isstring(msg.id) and string.match(msg.id, "^[%w%-]+$") then
				self:Dispatch(msg)
				return
			end
		end
	end
end

function Bridge:WriteHeartbeat()
	file.CreateDir(self.dir)
	file.Write(self.dir .. "/heartbeat.json", util.TableToJSON(CodingMate.EnvInfo()))
end

-- The live link. Timed by SysTime so it keeps going while GMod is unfocused.
CodingMate.Live = CodingMate.Bridge.New("codingmate")
CodingMate.Live:Ensure()
CodingMate.Live:ClearInbox()
local nextPoll, nextBeat = 0, 0
hook.Add("Think", "CodingMate_Bridge", function()
	local now = SysTime()
	if now >= nextPoll then
		nextPoll = now + 0.1
		CodingMate.Live:Poll()
	end
	if now >= nextBeat and IsValid(LocalPlayer()) then
		nextBeat = now + 1
		CodingMate.Live:WriteHeartbeat()
	end
end)
