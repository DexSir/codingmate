-- Self-tests for the robot in the editor's corner. Run: CodingMate.SelfTest("robot")
local TEST_DIR = "codingmate/selftest_ai"

local function R() return CodingMate.Robot end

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

-- Pretends an editor is open for the test, then closes the card and puts things back.
local function withShown(fn)
	local robot = R()
	local old = robot.ShouldShow
	robot.ShouldShow = function() return true end
	local ok, err = pcall(fn)
	if robot.CloseCard then robot.CloseCard() end
	robot.ShouldShow = old
	local p = IsValid(robot.panel) and robot.panel
	if p then p:SetVisible(old()) end
	if not ok then error(err, 0) end
end

local function put(name, tbl)
	file.Write(TEST_DIR .. "/" .. name, type(tbl) == "string" and tbl or util.TableToJSON(tbl))
end

return {
	["the prompt is exact"] = function(T)
		T.eq(R().Prompt, "Set up CodingMate so you can write code for me in the Expression 2 and Starfall editors inside Garry's Mod. Follow the steps at https://raw.githubusercontent.com/DexSir/codingmate/main/SETUP.md and do them all yourself.")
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

	["files dated in the future are ignored"] = function(T)
		withDir(function()
			local now = R().NowMs()
			put("3.json", { v = 1, app = "Claude Code", client = "claude-code", at = now + 999 })
			put("4.json", { v = 1, app = "Spoof", client = "spoof", at = now + 60000 })
			local fresh = R().Fresh(now)
			T.eq(#fresh, 1, "only the file within the clock's rounding counts")
			T.eq(fresh[1] and fresh[1].app, "Claude Code")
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
		local e2, sf = CodingMate.Editors.e2, CodingMate.Editors.starfall
		local oldE2, oldSF = e2.IsOpen, sf.IsOpen
		local oldIcon = GetConVar("codingmate_icon"):GetString()
		local ok, err = pcall(function()
			RunConsoleCommand("codingmate_icon", "1")
			e2.IsOpen = function() return false end
			sf.IsOpen = function() return false end
			T.eq(R().ShouldShow(), false, "both editors closed")
			e2.IsOpen = function() return true end
			T.eq(R().ShouldShow(), true, "E2 open")
			-- RunConsoleCommand applies on the next frame, so set the value directly too.
			GetConVar("codingmate_icon"):SetInt(0)
			T.eq(R().ShouldShow(), false, "E2 open, codingmate_icon 0")
		end)
		e2.IsOpen, sf.IsOpen = oldE2, oldSF
		GetConVar("codingmate_icon"):SetString(oldIcon)
		RunConsoleCommand("codingmate_icon", oldIcon)
		if not ok then error(err, 0) end
	end,

	["position follows the screen size"] = function(T)
		local x, y = R().Position(1920, 1080, 0)
		T.eq({ x, y }, { 1920 - 12 - 32, 1080 - 22 })
		x, y = R().Position(1280, 720, 8)
		T.eq({ x, y }, { 1280 - 44, 720 - 30 })
	end,

	["the panel peeks from the corner"] = function(T)
		withShown(function()
			local p = R().Panel()
			T.ok(IsValid(p), "the panel exists")
			T.eq(p:GetWide(), 32)
			p.IsHovered = function() return false end
			p.lift = 0
			p:Think()
			p.IsHovered = nil
			T.eq(p:GetY(), ScrH() - 22, "peeks 22 px")
			T.eq(p:GetX(), ScrW() - 44, "12 px from the right")
		end)
	end,

	["click opens the card with the prompt"] = function(T)
		withDir(function()
			withShown(function()
				R().OpenCard()
				local card = R().Card()
				T.ok(IsValid(card), "the card is open")
				if not IsValid(card) then return end
				T.eq(card.PromptBox:GetText(), R().Prompt)
				T.eq(card.Title:GetText(), "No AI connected")
				T.ok(card.PromptBox:IsVisible(), "the prompt shows right away")
				T.eq(R().Panel().tip, "", "no tooltip over the open card")
				R().CloseCard()
				T.eq(R().Panel().tip, "No AI connected · click to set one up", "tooltip back after closing")
			end)
		end)
	end,

	["Copy puts the prompt on the clipboard"] = function(T)
		withDir(function()
			withShown(function()
				local real = SetClipboardText
				local got
				SetClipboardText = function(text) got = text end
				local ok, err = pcall(function()
					R().OpenCard()
					R().CopyPrompt()
				end)
				SetClipboardText = real
				if not ok then error(err, 0) end
				T.eq(got, R().Prompt)
				local card = R().Card()
				T.eq(IsValid(card) and card.CopyButton:GetText(), "Copied")
			end)
		end)
	end,

	["the awake card names the app and hides the prompt until asked"] = function(T)
		withDir(function()
			withShown(function()
				put("20.json", { v = 1, app = "Claude Code", client = "claude-code", at = R().NowMs() })
				R().OpenCard()
				local card = R().Card()
				T.ok(IsValid(card), "the card is open")
				if not IsValid(card) then return end
				T.eq(card.Title:GetText(), "Connected · Claude Code")
				T.eq(card.Toggle:GetText(), "Set up another AI app")
				T.eq(card.PromptBox:IsVisible(), false, "prompt hidden at first")
				card.Toggle:DoClick()
				T.eq(card.PromptBox:IsVisible(), true, "prompt shown after the toggle")
			end)
		end)
	end,

	["the card closes with the editors"] = function(T)
		withDir(function()
			withShown(function()
				R().OpenCard()
				R().ShouldShow = function() return false end
				R().Panel():Think()
				local card = R().Card()
				T.ok(not IsValid(card) or not card:IsVisible(), "card gone")
				T.eq(R().Panel():IsVisible(), false, "robot hidden")
			end)
		end)
	end,
	["a click outside the card closes it, a click inside doesn't"] = function(T)
		withDir(function()
			withShown(function()
				R().OpenCard()
				local card = R().Card()
				T.ok(IsValid(card), "the card is open")
				if not IsValid(card) then return end
				hook.Run("VGUIMousePressed", card.CopyButton, MOUSE_LEFT)
				T.ok(R().Card() ~= nil, "still open after a click on its own button")
				hook.Run("VGUIMousePressed", R().Panel(), MOUSE_LEFT)
				T.ok(R().Card() ~= nil, "a click on the robot is left to the robot")
				hook.Run("VGUIMousePressed", vgui.GetWorldPanel(), MOUSE_LEFT)
				T.eq(R().Card(), nil, "closed by a click elsewhere")
			end)
		end)
	end,

	-- New text fields only take focus a frame later, so a stand-in records the focus requests.
	["only the robot's own click gives typing back to the editor"] = function(T)
		withDir(function()
			withShown(function()
				local spy = vgui.Create("DPanel")
				local asked = 0
				spy.RequestFocus = function() asked = asked + 1 end
				local ok, err = pcall(function()
					R().OpenCard()
					R().focusBefore = spy
					R().Panel():OnMousePressed(MOUSE_LEFT)
					T.eq(R().Card(), nil, "the robot closed its card")
					T.eq(asked, 1, "typing goes back to the editor after the robot closes the card")

					R().OpenCard()
					R().focusBefore = spy
					hook.Run("VGUIMousePressed", vgui.GetWorldPanel(), MOUSE_LEFT)
					T.eq(R().Card(), nil, "closed by a click elsewhere")
					T.eq(asked, 1, "a click elsewhere keeps the focus it gave")

					R().OpenCard()
					R().focusBefore = spy
					R().ShouldShow = function() return false end
					R().Panel():Think()
					T.eq(R().Card(), nil, "closed with the editors")
					T.eq(asked, 1, "closing with the editors doesn't reach into a hidden editor")
				end)
				spy:Remove()
				if not ok then error(err, 0) end
			end)
		end)
	end,
}
