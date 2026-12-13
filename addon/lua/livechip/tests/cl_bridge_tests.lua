-- Self-tests for the client file bridge. Run: LiveChip.SelfTest("bridge")
local DIR = "livechip_test"

local function wipe()
	for _, sub in ipairs({ "inbox", "outbox" }) do
		for _, f in ipairs(file.Find(DIR .. "/" .. sub .. "/*", "DATA")) do file.Delete(DIR .. "/" .. sub .. "/" .. f) end
		file.Delete(DIR .. "/" .. sub)
	end
	for _, f in ipairs(file.Find(DIR .. "/*", "DATA")) do file.Delete(DIR .. "/" .. f) end
	file.Delete(DIR)
end

local function fresh(commands)
	wipe()
	local b = LiveChip.Bridge.New(DIR, commands)
	b:Ensure()
	return b
end

local function put(id, cmd, args)
	file.Write(DIR .. "/inbox/" .. id .. ".json", util.TableToJSON({ id = id, cmd = cmd, args = args or {} }))
end

local function out(id)
	local raw = file.Read(DIR .. "/outbox/" .. id .. ".json", "DATA")
	return raw and util.JSONToTable(raw)
end

return {
	["unknown command gets a clear error"] = function(T)
		local b = fresh({})
		put("u1", "nope")
		b:Poll()
		local r = out("u1")
		T.ok(r ~= nil, "result written")
		T.eq(r and r.ok, false)
		T.eq(r and r.error, "Unknown command: nope")
		T.ok(not file.Exists(DIR .. "/inbox/u1.json", "DATA"), "inbox file removed")
		wipe()
	end,

	["handler error becomes ok=false with the error text"] = function(T)
		local b = fresh({ boom = function() error("kaboom") end })
		put("e1", "boom")
		b:Poll()
		local r = out("e1")
		T.eq(r and r.ok, false)
		T.ok(r and string.find(r.error, "kaboom", 1, true), "error text kept: " .. tostring(r and r.error))
		wipe()
	end,

	["result of a successful command is written"] = function(T)
		local b = fresh({ hi = function(args, reply) reply(true, { echo = args.x }) end })
		put("s1", "hi", { x = "héllo ✓" })
		b:Poll()
		local r = out("s1")
		T.eq(r and r.ok, true)
		T.eq(r and r.result and r.result.echo, "héllo ✓")
		T.ok(#file.Find(DIR .. "/outbox/*.txt", "DATA") == 0, "no .part.txt left behind")
		wipe()
	end,

	["a later reply holds the next command back"] = function(T)
		local saved
		local b = fresh({
			later = function(_, reply) saved = reply end,
			quick = function(_, reply) reply(true, { q = 1 }) end,
		})
		put("a1", "later")
		put("b2", "quick")
		b:Poll()
		T.ok(out("a1") == nil, "no result before reply")
		b:Poll()
		T.ok(file.Exists(DIR .. "/inbox/b2.json", "DATA"), "second command not touched while busy")
		saved(true, { x = 1 })
		T.eq(out("a1") and out("a1").result.x, 1)
		b:Poll()
		T.eq(out("b2") and out("b2").result.q, 1)
		wipe()
	end,

	["heartbeat is JSON with v = 1"] = function(T)
		local b = fresh({})
		b:WriteHeartbeat()
		local hb = util.JSONToTable(file.Read(DIR .. "/heartbeat.json", "DATA") or "")
		T.eq(hb and hb.v, 1)
		T.eq(hb and hb.player, LocalPlayer():Nick())
		T.eq(hb and hb.map, game.GetMap())
		wipe()
	end,
}
