-- Self-tests for tab ids. Run: LiveChip.SelfTest("tabs")
local Tabs = LiveChip.Tabs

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
}
