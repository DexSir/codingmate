-- Self-tests for loading code onto chips. Run: CodingMate.SelfTest("chips")
-- Wiremod's and Starfall's upload functions are stubbed, so nothing reaches a real chip.
local function fakeEnt(id, sfdata) return { sfdata = sfdata, EntIndex = function() return id end } end

local function withStub(tbl, key, stub, fn)
	local orig = tbl[key]
	tbl[key] = stub
	local ok, err = pcall(fn)
	tbl[key] = orig
	if not ok then error(err, 0) end
end

return {
	["a Starfall chip someone else uploaded to is refused, not silently dropped"] = function(T)
		local pushed = 0
		local ok, err
		withStub(SF, "PushStarfall", function() pushed = pushed + 1 end, function()
			ok, err = CodingMate.Chips.Upload(fakeEnt(4321, { owner = game.GetWorld(), mainfile = "m.txt", files = { ["m.txt"] = "old" } }), "starfall", "new")
		end)
		T.eq(ok, false)
		T.eq(pushed, 0, "nothing pushed")
		T.ok(string.find(tostring(err), "last uploaded by", 1, true) ~= nil, "says why: " .. tostring(err))
	end,

	["a Starfall chip the player uploaded to is pushed"] = function(T)
		local got
		local ok
		withStub(SF, "PushStarfall", function(ent, data) got = data end, function()
			ok = CodingMate.Chips.Upload(fakeEnt(4322, { owner = LocalPlayer(), mainfile = "m.txt", files = { ["m.txt"] = "old", ["lib.txt"] = "lib" } }), "starfall", "new")
		end)
		T.eq(ok, true)
		T.eq(got and got.files["m.txt"], "new")
		T.eq(got and got.files["lib.txt"], "lib", "includes kept")
	end,

	["an E2 upload records the uploaded tab's file, not the active one's"] = function(T)
		local f = wire_expression2_editor
		if not IsValid(f) then openE2Editor() f = wire_expression2_editor end
		local before = f:GetChosenFile()
		local seenPath, seenArg, seenCode
		withStub(WireLib, "Expression2Upload", function(id, code, filepath)
			seenPath, seenArg, seenCode = wire_expression2_editor:GetChosenFile(), filepath, code
		end, function()
			CodingMate.Chips.Upload(fakeEnt(4323), "e2", "@name x", "expression2/lc_test_tab.txt")
		end)
		T.eq(seenPath, "expression2/lc_test_tab.txt", "Wiremod sees the uploaded tab's file")
		T.eq(seenArg, nil, "no file path argument (Wiremod would re-read the code from disk)")
		T.eq(seenCode, "@name x")
		T.eq(f:GetChosenFile(), before, "the active tab's file is back afterwards")
	end,
}
