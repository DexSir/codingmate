-- Self-tests for tab ids. Run: CodingMate.SelfTest("tabs")
local Tabs = CodingMate.Tabs

return {
	["same panel keeps its id, different panels differ"] = function(T)
		local a, b = vgui.Create("DPanel"), vgui.Create("DPanel")
		local ia, ib = Tabs.IdFor(a, false), Tabs.IdFor(b, false)
		T.eq(Tabs.IdFor(a, false), ia)
		T.ok(ia ~= ib, "ids differ")
		T.ok(string.match(ia, "^t%d+$") ~= nil, "id looks like t<number>: " .. ia)
		T.eq(Tabs.Panel(ia), a)
		a:Remove() b:Remove()
	end,

	["ours flag sticks once set"] = function(T)
		local a, b = vgui.Create("DPanel"), vgui.Create("DPanel")
		local ia = Tabs.IdFor(a, true)
		local ib = Tabs.IdFor(b, false)
		T.eq(Tabs.IsOurs(ia), true)
		T.eq(Tabs.IsOurs(ib), false)
		Tabs.IdFor(a, false)
		T.eq(Tabs.IsOurs(ia), true, "asking again without ours keeps it ours")
		a:Remove() b:Remove()
	end,

	["removed panel has no tab any more"] = function(T)
		local a = vgui.Create("DPanel")
		local ia = Tabs.IdFor(a, false)
		a:Remove()
		T.eq(Tabs.Panel(ia), nil)
		T.eq(Tabs.Panel("t999999"), nil)
	end,

	["ids keep counting after a map change or restart"] = function(T)
		-- A map change restarts the client Lua state; old ids must never come back for other tabs.
		-- The counter is seeded high so the test can't hand out an id a real tab uses.
		local saved = { path = Tabs.counterPath, nextId = Tabs.nextId }
		local path = "codingmate/selftest_tab_counter.txt"
		file.Write(path, "900000")
		local ok, err = pcall(function()
			Tabs.Init(path)
			local a = vgui.Create("DPanel")
			local first = tonumber(string.match(Tabs.IdFor(a, false), "%d+"))
			a:Remove()
			Tabs.nextId = nil
			Tabs.Init(path) -- what the restarted Lua state does on load
			local b = vgui.Create("DPanel")
			local second = tonumber(string.match(Tabs.IdFor(b, false), "%d+"))
			b:Remove()
			T.ok(first > 900000, "first id continues from the saved counter: " .. tostring(first))
			T.ok(second > first, "id after the reload is new: " .. tostring(first) .. " then " .. tostring(second))
		end)
		Tabs.counterPath, Tabs.nextId = saved.path, saved.nextId
		file.Delete(path)
		if not ok then error(err, 0) end
	end,
}
