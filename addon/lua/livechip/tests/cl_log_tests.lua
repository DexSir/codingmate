-- Self-tests for the log. Run: LiveChip.SelfTest("log")
local function fresh() return LiveChip.LogClass.New(nil) end -- nil path: no file

local function entry(chip, msg, source)
	return { kind = "e2", source = source or "runtime", chip = chip, chipName = "c" .. tostring(chip), message = msg }
end

return {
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

	["LiveChip_Compiled with errors adds compile entries with the line"] = function(T)
		local live = LiveChip.Log
		local log = fresh()
		LiveChip.Log = log
		local ok, err = pcall(hook.Run, "LiveChip_Compiled", "e2", "lc-test", { ok = false, errors = { { message = "Undefined variable", line = 4, col = 2 } } })
		hook.Run("LiveChip_Compiled", "e2", "lc-test", { ok = true, errors = {} })
		LiveChip.Log = live
		T.ok(ok, tostring(err))
		local all = log.Query({})
		T.eq(#all, 1)
		T.eq(all[1].source, "compile")
		T.eq(all[1].line, 4)
		T.eq(all[1].chipName, "lc-test")
	end,
}
