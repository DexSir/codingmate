-- Self-tests for the robot in the editor's corner. Run: LiveChip.SelfTest("robot")
local TEST_DIR = "livechip/selftest_ai"

local function R() return LiveChip.Robot end

-- Points the robot at a scratch folder for the test, then puts everything back.
local function withDir(fn)
	local robot = R()
	local old = robot.dir
	robot.dir = TEST_DIR
	file.CreateDir(TEST_DIR)
	local ok, err = pcall(fn)
	for _, f in ipairs(file.Find(TEST_DIR .. "/*", "DATA")) do file.Delete(TEST_DIR .. "/" .. f) end
	file.Delete(TEST_DIR)
	robot.dir = old
	if not ok then error(err, 0) end
end

local function put(name, tbl)
	file.Write(TEST_DIR .. "/" .. name, type(tbl) == "string" and tbl or util.TableToJSON(tbl))
end

return {
	["the prompt is exact"] = function(T)
		T.eq(R().Prompt, "Set up LiveChip so you can write Expression 2 and Starfall code in my Garry's Mod editors. Follow the steps at https://raw.githubusercontent.com/DexSir/livechip/main/SETUP.md and do them all yourself.")
	end,

	["fresh files count"] = function(T)
		withDir(function()
			local now = R().NowMs()
			put("1.json", { v = 1, app = "Claude Code", client = "claude-code", at = now - 1000 })
			local fresh = R().Fresh(now)
			T.eq(#fresh, 1, "one connected app")
			T.eq(fresh[1] and fresh[1].app, "Claude Code")
		end)
	end,

	["stale files are ignored"] = function(T)
		withDir(function()
			local now = R().NowMs()
			put("2.json", { v = 1, app = "Claude Code", client = "claude-code", at = now - 7000 })
			T.eq(#R().Fresh(now), 0)
		end)
	end,

	["broken files are ignored"] = function(T)
		withDir(function()
			put("3.json", "not json")
			put("4.json", '{"v":1}')
			T.eq(#R().Fresh(R().NowMs()), 0)
		end)
	end,

	["two apps, one gone"] = function(T)
		withDir(function()
			local now = R().NowMs()
			put("10.json", { v = 1, app = "Claude Code", client = "claude-code", at = now })
			put("11.json", { v = 1, app = "Cursor", client = "cursor", at = now })
			T.eq(R().Tooltip(R().Apps(R().Fresh(now))), "Connected · Claude Code, Cursor")
			file.Delete(TEST_DIR .. "/10.json")
			T.eq(R().Tooltip(R().Apps(R().Fresh(now))), "Connected · Cursor")
		end)
	end,

	["the same app twice shows once"] = function(T)
		T.eq(R().Apps({ { app = "Claude Code" }, { app = "Cursor" }, { app = "Claude Code" } }), { "Claude Code", "Cursor" })
	end,

	["states"] = function(T)
		T.eq(R().State({}, false), "asleep")
		T.eq(R().State({}, true), "asleep")
		T.eq(R().State({ "Claude Code" }, false), "awake")
		T.eq(R().State({ "Claude Code" }, true), "typing")
	end,

	["asleep tooltip"] = function(T)
		T.eq(R().Tooltip({}), "No AI connected · click to set one up")
	end,

	["shows only with an editor open and the setting on"] = function(T)
		local e2, sf = LiveChip.Editors.e2, LiveChip.Editors.starfall
		local oldE2, oldSF = e2.IsOpen, sf.IsOpen
		local oldIcon = GetConVar("livechip_icon"):GetString()
		local ok, err = pcall(function()
			RunConsoleCommand("livechip_icon", "1")
			e2.IsOpen = function() return false end
			sf.IsOpen = function() return false end
			T.eq(R().ShouldShow(), false, "both editors closed")
			e2.IsOpen = function() return true end
			T.eq(R().ShouldShow(), true, "E2 open")
			-- RunConsoleCommand applies on the next frame, so set the value directly too.
			GetConVar("livechip_icon"):SetInt(0)
			T.eq(R().ShouldShow(), false, "E2 open, livechip_icon 0")
		end)
		e2.IsOpen, sf.IsOpen = oldE2, oldSF
		GetConVar("livechip_icon"):SetString(oldIcon)
		RunConsoleCommand("livechip_icon", oldIcon)
		if not ok then error(err, 0) end
	end,

	["position follows the screen size"] = function(T)
		local x, y = R().Position(1920, 1080, 0)
		T.eq({ x, y }, { 1920 - 12 - 32, 1080 - 22 })
		x, y = R().Position(1280, 720, 8)
		T.eq({ x, y }, { 1280 - 44, 720 - 30 })
	end,
}
