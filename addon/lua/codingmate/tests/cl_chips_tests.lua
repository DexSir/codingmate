-- Self-tests for loading code onto chips. Run: CodingMate.SelfTest("chips")
-- Wiremod's and Starfall's upload functions are stubbed, so nothing reaches a real chip.
local function fakeEnt(id, sfdata) return { sfdata = sfdata, EntIndex = function() return id end } end

-- A placed chip as list_chips sees it. `fields` adds CPPIGetOwner, GetInstancePlayer or owner.
local function fakeChip(class, fields)
	local e = fields or {}
	e.IsValid = function() return true end
	e.GetClass = function() return class end
	return e
end
local function world() return game.GetWorld() end
local someoneElse = { IsValid = function() return true end, IsPlayer = function() return true end }

-- One of the player's own E2 chips, and an editor and tab for update_chip's last step.
local function myE2Chip()
	return fakeChip("gmod_wire_expression2", { EntIndex = function() return 4326 end, GetInstancePlayer = function() return LocalPlayer() end, GetInstanceName = function() return "mine" end })
end
local fakePanel = { IsValid = function() return true end }
local function fakeEditor(compiles)
	return {
		GetCode = function() return "@name mine" end,
		Validate = function() return compiles and { ok = true, errors = {} } or { ok = false, errors = { { message = "bad", line = 1 } } } end,
	}
end

local function withStub(tbl, key, stub, fn)
	local orig = tbl[key]
	tbl[key] = stub
	local ok, err = pcall(fn)
	tbl[key] = orig
	if not ok then error(err, 0) end
end

return {
	-- ACF's stand-in prop protection never learns who placed a chip and answers "the world".
	["an E2 prop protection gives no owner is the player's when E2 says so"] = function(T)
		local chip = fakeChip("gmod_wire_expression2", { CPPIGetOwner = world, GetInstancePlayer = function() return LocalPlayer() end })
		T.eq(CodingMate.Chips.IsMine(chip), true)
	end,

	["a Starfall chip prop protection gives no owner is the player's when Starfall says so"] = function(T)
		local chip = fakeChip("starfall_processor", { CPPIGetOwner = world, owner = LocalPlayer() })
		T.eq(CodingMate.Chips.IsMine(chip), true)
	end,

	["a chip prop protection gives another player isn't the player's"] = function(T)
		local chip = fakeChip("gmod_wire_expression2", { CPPIGetOwner = function() return someoneElse end, GetInstancePlayer = function() return LocalPlayer() end })
		T.eq(CodingMate.Chips.IsMine(chip), false, "prop protection decides when it knows")
	end,

	["a chip with no owner anywhere isn't the player's"] = function(T)
		local chip = fakeChip("gmod_wire_expression2", { CPPIGetOwner = world, GetInstancePlayer = world })
		T.eq(CodingMate.Chips.IsMine(chip), false)
	end,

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

	["a Starfall chip prop protection knows no owner of isn't the player's"] = function(T)
		-- Starfall takes pushed code without asking prop protection, so only a known owner counts.
		local chip = fakeChip("starfall_processor", { CPPIGetOwner = function() return nil end, owner = LocalPlayer() })
		T.eq(CodingMate.Chips.IsMine(chip), false)
	end,

	["an E2 chip prop protection knows no owner of is the player's when E2 says so"] = function(T)
		-- E2 uploads still go through the server's prop protection check.
		local chip = fakeChip("gmod_wire_expression2", { CPPIGetOwner = function() return nil end, GetInstancePlayer = function() return LocalPlayer() end })
		T.eq(CodingMate.Chips.IsMine(chip), true)
	end,

	["an E2 upload Wiremod refuses on the player's side reports why"] = function(T)
		local ok, err
		withStub(WireLib, "AddNotify", function() end, function()
			withStub(WireLib, "Expression2Upload", function() WireLib.AddNotify("You're already uploading that E2!", NOTIFY_ERROR, 7) end, function()
				ok, err = CodingMate.Chips.Upload(fakeEnt(4324), "e2", "@name x")
			end)
		end)
		T.eq(ok, false)
		T.ok(string.find(tostring(err), "already uploading", 1, true) ~= nil, tostring(err))
	end,

	["Wiremod's notice that the function list is still loading isn't a refusal"] = function(T)
		local ok
		withStub(WireLib, "AddNotify", function() end, function()
			withStub(WireLib, "Expression2Upload", function()
				WireLib.AddNotify("The Expression 2 function data has not been transferred to the client yet;\n uploading the E2 to the server for validation.", NOTIFY_ERROR, 14)
			end, function()
				ok = CodingMate.Chips.Upload(fakeEnt(4325), "e2", "@name x")
			end)
		end)
		T.eq(ok, true)
	end,

	["a refusal the server sends after an E2 upload is reported"] = function(T)
		local saved = CodingMate.Chips.lastE2Refusal
		local got, queue = "unset", {}
		CodingMate.Chips.AwaitE2Refusal(100, function(reason) got = reason end, function(_, fn) queue[#queue + 1] = fn end)
		CodingMate.Chips.NoteE2Refusal("You are not allowed to upload to the target Expression chip. Upload aborted.", 100.2)
		if queue[1] then queue[1]() end
		CodingMate.Chips.lastE2Refusal = saved
		T.ok(isstring(got) and string.find(got, "not allowed", 1, true) ~= nil, tostring(got))
	end,

	["a refusal from before an E2 upload isn't blamed on it"] = function(T)
		local saved = CodingMate.Chips.lastE2Refusal
		local got, queue = "unset", {}
		CodingMate.Chips.NoteE2Refusal("an old refusal", 10)
		CodingMate.Chips.AwaitE2Refusal(20, function(reason) got = reason end, function(_, fn) queue[#queue + 1] = fn end)
		if queue[1] then queue[1]() end
		CodingMate.Chips.lastE2Refusal = saved
		T.eq(got, nil)
	end,

	["a chip id the game doesn't know says it may be out of range"] = function(T)
		local got
		CodingMate.Commands.update_chip({ chip = 8190 }, function(ok, res) got = { ok = ok, res = res } end)
		T.eq(got and got.ok, false)
		T.ok(got and string.find(tostring(got.res), "near", 1, true) ~= nil, tostring(got and got.res))
	end,

	["update_chip loads nothing once the command was given up"] = function(T)
		local uploads = 0
		withStub(CodingMate.Chips, "Upload", function() uploads = uploads + 1 return true end, function()
			CodingMate.Chips.FinishUpdate(myE2Chip(), "e2", fakePanel, fakeEditor(true), true, function() end, function() return true end)
		end)
		T.eq(uploads, 0)
	end,

	["update_chip checks the chip is still the player's after the wait"] = function(T)
		local uploads, got = 0, nil
		local chip = myE2Chip()
		chip.CPPIGetOwner = function() return someoneElse end
		withStub(CodingMate.Chips, "Upload", function() uploads = uploads + 1 return true end, function()
			CodingMate.Chips.FinishUpdate(chip, "e2", fakePanel, fakeEditor(true), true, function(ok, res) got = { ok = ok, res = res } end, function() return false end)
		end)
		T.eq(uploads, 0)
		T.eq(got and got.ok, false)
		T.ok(got and string.find(tostring(got.res), "isn't yours", 1, true) ~= nil, tostring(got and got.res))
	end,

	["update_chip says when E2 can't check code yet"] = function(T)
		local uploads, got = 0, nil
		withStub(CodingMate.Chips, "Upload", function() uploads = uploads + 1 return true end, function()
			CodingMate.Chips.FinishUpdate(myE2Chip(), "e2", fakePanel, fakeEditor(true), false, function(ok, res) got = { ok = ok, res = res } end, function() return false end)
		end)
		T.eq(uploads, 0)
		T.eq(got and got.ok, false)
		T.ok(got and string.find(tostring(got.res), "function list", 1, true) ~= nil, tostring(got and got.res))
	end,

	["update_chip reports a compile error the server sent for the chip"] = function(T)
		local got, queue = nil, {}
		local saved = CodingMate.Chips.lastE2CompileError
		withStub(CodingMate.Chips, "Upload", function()
			CodingMate.Chips.NoteE2CompileError(4326, "Unknown function called: foo(n)")
			return true
		end, function()
			CodingMate.Chips.FinishUpdate(myE2Chip(), "e2", fakePanel, fakeEditor(true), true, function(ok, res) got = { ok = ok, res = res } end,
				function() return false end, function(_, fn) queue[#queue + 1] = fn end)
		end)
		if queue[1] then queue[1]() end
		CodingMate.Chips.lastE2CompileError = saved
		T.eq(got and got.ok, false)
		T.ok(got and string.find(tostring(got.res), "Unknown function called: foo(n)", 1, true) ~= nil, tostring(got and got.res))
	end,

	["a compile error for another chip, or from before the upload, isn't blamed on it"] = function(T)
		local saved = CodingMate.Chips.lastE2CompileError
		for _, case in ipairs({ { chip = 999, at = nil }, { chip = 4326, at = 0 } }) do
			local got, queue = nil, {}
			withStub(CodingMate.Chips, "Upload", function()
				CodingMate.Chips.NoteE2CompileError(case.chip, "old trouble", case.at)
				return true
			end, function()
				CodingMate.Chips.FinishUpdate(myE2Chip(), "e2", fakePanel, fakeEditor(true), true, function(ok, res) got = { ok = ok, res = res } end,
					function() return false end, function(_, fn) queue[#queue + 1] = fn end)
			end)
			if queue[1] then queue[1]() end
			T.eq(got and got.ok, true, "chip " .. case.chip)
		end
		CodingMate.Chips.lastE2CompileError = saved
	end,

	["update_chip reports an E2 upload once no refusal came"] = function(T)
		local got, queue = nil, {}
		withStub(CodingMate.Chips, "Upload", function() return true end, function()
			CodingMate.Chips.FinishUpdate(myE2Chip(), "e2", fakePanel, fakeEditor(true), true, function(ok, res) got = { ok = ok, res = res } end,
				function() return false end, function(_, fn) queue[#queue + 1] = fn end)
		end)
		T.eq(got, nil, "waits for a refusal first")
		if queue[1] then queue[1]() end
		T.eq(got and got.ok, true)
		T.eq(got and got.res and got.res.uploaded, true)
	end,
}
