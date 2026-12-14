-- Command registry plus the `status` command.
CodingMate = CodingMate or {}
CodingMate.Commands = CodingMate.Commands or {}
CodingMate.Editors = CodingMate.Editors or {}

--- Register a command handler. fn(args, reply, answered); reply(ok, resultOrError) may be
--- called later; answered() says whether the command was already answered or given up on.
function CodingMate.RegisterCommand(name, fn)
	CodingMate.Commands[name] = fn
end

--- Runs fn after `delay` seconds of real time. Unlike timer.Simple it keeps going while the
--- game is paused (singleplayer menu or console), so a command waiting on it is still answered.
local due = CodingMate.DueJobs or {}
CodingMate.DueJobs = due
function CodingMate.After(delay, fn)
	due[#due + 1] = { at = SysTime() + delay, fn = fn }
end

--- Runs the jobs whose time has come (each once).
function CodingMate.RunDue(now)
	local ready = {}
	for i = #due, 1, -1 do
		if due[i].at <= now then ready[#ready + 1] = table.remove(due, i).fn end
	end
	for i = #ready, 1, -1 do
		local ok, err = pcall(ready[i])
		if not ok then ErrorNoHalt("[CodingMate] " .. tostring(err) .. "\n") end
	end
end
hook.Add("Think", "CodingMate_After", function() if #due > 0 then CodingMate.RunDue(SysTime()) end end)

local POLL_S = 0.2

--- Calls done(true) as soon as check() passes (at once if it already does), or done(false)
--- after timeoutS seconds. schedule(delay, fn) and clock() default to real time.
function CodingMate.WaitFor(check, done, timeoutS, schedule, clock)
	schedule, clock = schedule or CodingMate.After, clock or SysTime
	local giveUpAt = clock() + timeoutS
	local function poll()
		if check() then return done(true) end
		if clock() >= giveUpAt then return done(false) end
		schedule(POLL_S, poll)
	end
	poll()
end

--- The text with every byte that isn't valid UTF-8 replaced by U+FFFD. The MCP server reads
--- answers as UTF-8 and would replace them itself, so code sent to the AI and code compared
--- with what the AI sends back must both be made valid the same way, here.
function CodingMate.ValidUTF8(s)
	if utf8.len(s) then return s end
	local out, i, n = {}, 1, #s
	while i <= n do
		local len, bad = utf8.len(s, i)
		if len then
			out[#out + 1] = string.sub(s, i)
			break
		end
		out[#out + 1] = string.sub(s, i, bad - 1)
		out[#out + 1] = "\239\191\189"
		i = bad + 1
	end
	return table.concat(out)
end

-- Wrapping functions other addons own (net receivers, WireLib.Expression2Upload) -------

CodingMate.WrapState = CodingMate.WrapState or {}

local function sourceOf(f)
	local info = debug.getinfo(f, "S")
	return info and info.short_src or "?"
end

--- Puts make(current) in tbl[key] in place of the function there, once. Capture runs this
--- again every few seconds, because the owning addon may register its function after us or
--- again later. A function found there later is wrapped only if it comes from the same file
--- as the one first wrapped (the addon registered it again); one from another file is another
--- addon's wrapper around ours, and wrapping that again would stack wrappers without end.
function CodingMate.WrapOnce(tbl, key, id, make)
	local state = CodingMate.WrapState[id]
	if not state then
		state = { mine = setmetatable({}, { __mode = "k" }) }
		CodingMate.WrapState[id] = state
	end
	local cur = tbl[key]
	if not isfunction(cur) or state.mine[cur] then return end
	local src = sourceOf(cur)
	if state.src and src ~= state.src then return end
	state.src = src
	local wrapper = make(cur)
	state.mine[wrapper] = true
	tbl[key] = wrapper
end

local function sfMode()
	local cv = GetConVar("sf_editor_tab_editor")
	return cv and cv:GetString() or nil
end

--- What the heartbeat and `status` report about this game.
function CodingMate.EnvInfo()
	local ply = LocalPlayer()
	local hasSF = SF ~= nil and SF.Editor ~= nil
	return {
		v = 1,
		player = IsValid(ply) and ply:Nick() or "",
		map = game.GetMap(),
		e2 = E2Lib ~= nil and isfunction(openE2Editor),
		starfall = hasSF,
		sfMode = hasSF and sfMode() or nil,
		unread = CodingMate.Log and CodingMate.Log.UnreadCount() or 0,
	}
end

CodingMate.RegisterCommand("status", function(_, reply)
	local info = CodingMate.EnvInfo()
	info.v = nil
	info.editors = {}
	for _, lang in ipairs({ "e2", "starfall" }) do
		local ed = CodingMate.Editors[lang]
		local usable = ed and ed.IsAvailable()
		info.editors[lang] = {
			open = usable and ed.IsOpen() or false,
			tabs = usable and ed.TabCount() or 0,
		}
	end
	reply(true, info)
end)
