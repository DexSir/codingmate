-- Self-tests for the client file bridge. Run: CodingMate.SelfTest("bridge")
local DIR = "codingmate_test"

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
	local b = CodingMate.Bridge.New(DIR, commands)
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
	["a command id that isn't a plain id is dropped, never used as a file name"] = function(T)
		local ran = 0
		local b = fresh({ ping = function(_, reply) ran = ran + 1 reply(true, {}) end })
		for i, bad in ipairs({ "../escape", "a b", "x/y", "" }) do
			file.Write(DIR .. "/inbox/bad" .. i .. ".json", util.TableToJSON({ id = bad, cmd = "ping", args = {} }))
			b:Poll()
		end
		T.eq(ran, 0, "no bad-id command ran")
		T.eq(#file.Find(DIR .. "/inbox/*.json", "DATA"), 0, "bad commands were removed")
		T.ok(not file.Exists(DIR .. "/escape.json", "DATA"), "nothing written outside outbox")
		put("6f1c0d2e-aa11-4b7e-9f00-123456789abc", "ping")
		b:Poll()
		T.eq(ran, 1, "a UUID id still works")
		wipe()
	end,

	["a command that never answers is given up on, and the next one runs"] = function(T)
		local now = 1000
		local b = fresh({
			hang = function() end, -- never replies
			quick = function(_, reply) reply(true, { q = 1 }) end,
		})
		b.clock = function() return now end
		put("h1", "hang")
		put("q2", "quick")
		b:Poll()
		now = now + 10
		b:Poll()
		T.ok(out("h1") == nil, "still waiting after 10 s")
		now = now + 25
		b:Poll()
		local h = out("h1")
		T.eq(h and h.ok, false, "gave up on the hung command")
		T.ok(h and string.find(tostring(h.error), "never finished", 1, true) ~= nil, "says why: " .. tostring(h and h.error))
		b:Poll()
		T.eq(out("q2") and out("q2").result.q, 1, "the next command ran")
		wipe()
	end,

	["an error after typing still answers"] = function(T)
		local got
		local ed = {
			GetCode = function() return "x" end,
			Title = function() return "t" end,
			Validate = function() error("validator broke") end,
		}
		local panel = vgui.Create("DPanel")
		local ran = pcall(CodingMate.Editing.finishWrite, "e2", ed, panel, {}, function(ok, payload) got = { ok = ok, payload = payload } end)
		panel:Remove()
		T.ok(ran, "finishWrite didn't throw")
		T.eq(got and got.ok, false, "replied with an error")
		T.ok(got and string.find(tostring(got.payload), "validator broke", 1, true) ~= nil, "error says what broke: " .. tostring(got and got.payload))
	end,

	["text that changed during typing gets a note; matching text doesn't"] = function(T)
		local function run(actual, expected)
			local got
			local ed = {
				GetCode = function() return actual end,
				Title = function() return "t" end,
				Validate = function() return { ok = true, errors = {} } end,
			}
			local panel = vgui.Create("DPanel")
			pcall(CodingMate.Editing.finishWrite, "e2", ed, panel, { notes = {} }, function(ok, payload) got = payload end, expected)
			panel:Remove()
			return table.concat(got and got.notes or {}, " | ")
		end
		T.ok(string.find(run("a\nb\nX", "a\nb\n"), "changed while", 1, true) ~= nil, "a stray key press is reported")
		T.eq(run("a\nb\n", "a\nb\n"), "", "no note when the tab holds what was sent")
	end,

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

	["a handler can tell when its command was given up"] = function(T)
		local now = 1000
		local isDone
		local b = fresh({ hang = function(_, _, done) isDone = done end })
		b.clock = function() return now end
		put("g1", "hang")
		b:Poll()
		T.ok(isfunction(isDone), "handlers get a third argument")
		T.eq(isDone and isDone(), false, "not given up yet")
		now = now + 35
		b:Poll()
		T.eq(isDone and isDone(), true, "given up")
		wipe()
	end,

	["text that isn't valid UTF-8 is made valid before it goes to the AI"] = function(T)
		T.eq(CodingMate.ValidUTF8("caf\233 ok"), "caf\239\191\189 ok")
		T.eq(CodingMate.ValidUTF8("\255\254"), "\239\191\189\239\191\189")
		T.eq(CodingMate.ValidUTF8("plain \194\176 text"), "plain \194\176 text", "valid text is unchanged")
		T.eq(CodingMate.ValidUTF8(""), "")
	end,
	["a command written before the game started isn't run"] = function(T)
		local ran = 0
		local b = fresh({ ping = function(_, reply) ran = ran + 1 reply(true, {}) end })
		b.since = os.time() + 60 -- as if the game had started a minute after the command was written
		local id = "6f1c0d2e-aa11-4b7e-9f00-00000000000a"
		put(id, "ping")
		b:Poll()
		T.eq(ran, 0)
		T.ok(not file.Exists(DIR .. "/inbox/" .. id .. ".json", "DATA"), "it was deleted")
		T.eq(out(id), nil, "and not answered")
	end,

	["commands left from an earlier game are deleted at the start"] = function(T)
		local b = fresh({})
		put("6f1c0d2e-aa11-4b7e-9f00-00000000000b", "ping")
		put("6f1c0d2e-aa11-4b7e-9f00-00000000000c", "ping")
		file.Write(DIR .. "/inbox/half.tmp", "x")
		b:ClearInbox()
		T.eq(#file.Find(DIR .. "/inbox/*", "DATA"), 0)
	end,
}
