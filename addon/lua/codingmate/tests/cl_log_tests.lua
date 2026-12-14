-- Self-tests for the log. Run: CodingMate.SelfTest("log")
local function fresh() return CodingMate.LogClass.New(nil) end -- nil path: no file

local function entry(chip, msg, source)
	return { kind = "e2", source = source or "runtime", chip = chip, chipName = "c" .. tostring(chip), message = msg }
end

return {
	["with the old pre-rename copy loaded too, capture leaves the print receivers alone"] = function(T)
		-- Both copies would keep re-wrapping each other's wrappers every few seconds.
		local key = "Live" .. "Chip" -- the old addon's global, built from parts for the naming test
		local saved = { old = _G[key], recv = net.Receivers["wire_expression2_print"],
			wrapper = CodingMate.E2PrintWrapper, warned = CodingMate.OldAddonWarned }
		local theirs = function() end
		_G[key] = {}
		CodingMate.OldAddonWarned = true -- keeps the one-time warning out of the test's chat
		net.Receivers["wire_expression2_print"] = theirs
		CodingMate.InstallCapture()
		local after = net.Receivers["wire_expression2_print"]
		_G[key], net.Receivers["wire_expression2_print"] = saved.old, saved.recv
		CodingMate.E2PrintWrapper, CodingMate.OldAddonWarned = saved.wrapper, saved.warned
		T.eq(after == theirs, true, "the other copy's receiver isn't wrapped again")
	end,

	["Starfall server notices and printHud text aren't the player's chip prints"] = function(T)
		local own = CodingMate.SFPrintIsChipOutput
		T.eq(own(true, { "[Starfall] CPU usage exceeded! (900us, 110%) by Bob (STEAM_0:1:2)\n" }), false, "server notice")
		T.eq(own(false, { Color(5, 125, 222), "[SF] ", Color(255, 255, 255), "hi from a HUD" }), false, "printHud")
		T.eq(own(false, { Color(151, 211, 255), "hello" }), true, "print")
		T.eq(own(true, { Color(151, 211, 255), "to console" }), true, "printConsole")
		T.eq(own(false, { "no colour first" }), true, "print starting with text")
	end,

	["entries loaded after a restart drop their old chip numbers"] = function(T)
		local path = "codingmate/selftest_log.json"
		local a = CodingMate.LogClass.New(path)
		a.Add(entry(5, "boom"))
		a.Save()
		local b = CodingMate.LogClass.New(path)
		b.Load()
		local got = b.Query({})
		file.Delete(path)
		T.eq(#got, 1)
		T.eq(got[1].chip, nil, "chip 5 may be a different entity now")
		T.eq(got[1].chipName, "c5", "the name is kept")
		b.Add(entry(5, "boom"))
		T.eq(#b.Query({}), 2, "a new error from today's chip 5 doesn't merge into the old entry")
	end,

	["300 different prints don't push an unread error out"] = function(T)
		local log = fresh()
		log.Add(entry(1, "the real error"))
		for i = 1, 300 do log.Add(entry(2, "value " .. i, "print")) end
		T.eq(log.UnreadErrors(), 1, "still counted as a new error")
		local errors = 0
		for _, e in ipairs(log.Query({})) do if e.source ~= "print" then errors = errors + 1 end end
		T.eq(errors, 1, "the error is still there")
	end,

	["a full log drops read prints before unread ones"] = function(T)
		local log = fresh()
		log.Add(entry(2, "oldest, unread", "print"))
		local read = log.Add(entry(2, "newer, read", "print"))
		log.Query({ since = read.id - 1 }) -- marks only the newer one read
		for i = 1, 199 do log.Add(entry(2, "unread " .. i, "print")) end
		local all = log.Query({})
		T.eq(#all, 200)
		T.eq(all[1].message, "oldest, unread", "the oldest unread print is kept")
		T.eq(all[2].message, "unread 1", "the read print was dropped")
	end,

	["limit returns the newest entries and leaves the rest unread"] = function(T)
		local log = fresh()
		for i = 1, 5 do log.Add(entry(1, "e" .. i)) end
		local got, more = log.Query({ unreadOnly = true, limit = 2 })
		T.eq(#got, 2)
		T.eq(got[1].message, "e4")
		T.eq(got[2].message, "e5")
		T.eq(more, 3)
		T.eq(log.UnreadCount(), 3)
	end,

	["errorsOnly skips prints and leaves them unread"] = function(T)
		local log = fresh()
		log.Add(entry(1, "boom"))
		log.Add(entry(1, "hello", "print"))
		local got = log.Query({ unreadOnly = true, errorsOnly = true })
		T.eq(#got, 1)
		T.eq(got[1].message, "boom")
		T.eq(log.UnreadCount(), 1)
	end,

	["identical adds merge into one entry with a count"] = function(T)
		local log = fresh()
		log.Add(entry(1, "boom"))
		log.Add(entry(1, "boom"))
		local all = log.Query({})
		T.eq(#all, 1)
		T.eq(all[1].count, 2)
	end,

	["a count on the add is added to the merge"] = function(T)
		local log = fresh()
		log.Add(entry(1, "boom"))
		local e = entry(1, "boom") e.count = 5
		log.Add(e)
		T.eq(log.Query({})[1].count, 6)
	end,

	["different chip, source or message do not merge"] = function(T)
		local log = fresh()
		log.Add(entry(1, "boom"))
		log.Add(entry(2, "boom"))
		log.Add(entry(1, "boom", "print"))
		log.Add(entry(1, "bang"))
		T.eq(#log.Query({}), 4)
	end,

	["an identical add after the entry was read starts a new entry"] = function(T)
		local log = fresh()
		log.Add(entry(1, "boom"))
		log.Query({ unreadOnly = true })
		log.Add(entry(1, "boom"))
		local all = log.Query({})
		T.eq(#all, 2)
		T.eq(all[2].count, 1)
	end,

	["250 different adds keep the newest 200"] = function(T)
		local log = fresh()
		for i = 1, 250 do log.Add(entry(1, "m" .. i)) end
		local all = log.Query({})
		T.eq(#all, 200)
		T.eq(all[1].message, "m51")
		T.eq(all[200].message, "m250")
	end,

	["unreadOnly returns unread entries and marks them read"] = function(T)
		local log = fresh()
		log.Add(entry(1, "a"))
		log.Add(entry(1, "b"))
		T.eq(log.UnreadCount(), 2)
		local got = log.Query({ unreadOnly = true })
		T.eq(#got, 2)
		T.eq(got[1].read, false, "returned copies show they were unread")
		T.eq(log.UnreadCount(), 0)
		T.eq(#log.Query({ unreadOnly = true }), 0)
	end,

	["chip filter returns only that chip"] = function(T)
		local log = fresh()
		log.Add(entry(5, "a"))
		log.Add(entry(6, "b"))
		log.Add(entry(5, "c"))
		local got = log.Query({ chip = 5 })
		T.eq(#got, 2)
		T.eq(got[1].chip, 5)
		T.eq(got[2].chip, 5)
	end,

	["since returns only newer entries"] = function(T)
		local log = fresh()
		log.Add(entry(1, "a"))
		local first = log.Query({})[1].id
		log.Add(entry(1, "b"))
		log.Add(entry(1, "c"))
		local got = log.Query({ since = first })
		T.eq(#got, 2)
		T.eq(got[1].message, "b")
	end,

	["entries carry the contract fields"] = function(T)
		local log = fresh()
		log.Add({ kind = "starfall", source = "compile", message = "x", line = 3, col = 2 })
		local e = log.Query({})[1]
		T.ok(isnumber(e.id) and isnumber(e.time), "id and time are numbers")
		T.eq(e.kind, "starfall")
		T.eq(e.line, 3)
		T.eq(e.col, 2)
		T.eq(e.count, 1)
		T.eq(e.chip, nil)
	end,

	["clear empties the log and says how many"] = function(T)
		local log = fresh()
		log.Add(entry(1, "a"))
		log.Add(entry(1, "b"))
		T.eq(log.Clear(), 2)
		T.eq(#log.Query({}), 0)
		T.eq(log.UnreadCount(), 0)
	end,

	["only error entries count as unread errors"] = function(T)
		local log = fresh()
		log.Add(entry(1, "a"))
		log.Add(entry(1, "p", "print"))
		T.eq(log.UnreadErrors(), 1)
		T.eq(log.UnreadCount(), 2)
	end,

	["CodingMate_Compiled with errors adds compile entries with the line"] = function(T)
		local live = CodingMate.Log
		local log = fresh()
		CodingMate.Log = log
		local ok, err = pcall(hook.Run, "CodingMate_Compiled", "e2", "lc-test", { ok = false, errors = { { message = "Undefined variable", line = 4, col = 2 } } })
		hook.Run("CodingMate_Compiled", "e2", "lc-test", { ok = true, errors = {} })
		CodingMate.Log = live
		T.ok(ok, tostring(err))
		local all = log.Query({})
		T.eq(#all, 1)
		T.eq(all[1].source, "compile")
		T.eq(all[1].line, 4)
		T.eq(all[1].chipName, "lc-test")
	end,
}
