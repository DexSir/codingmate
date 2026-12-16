-- Self-tests for the typing engine. Run: CodingMate.SelfTest("typer")
local Typer = CodingMate.Typer

-- In-memory stand-in for an editor tab (byte columns, like the real adapters give).
local function fakeCtrl(text)
	local c = { CanType = true, text = text or "", valid = true, usable = true, inserts = 0, sets = 0, collapses = {}, utf8ok = true }
	local function index(self, line, col)
		local i, l = 1, 1
		while l < line do
			local nl = string.find(self.text, "\n", i, true)
			if not nl then return #self.text + 1 end
			i, l = nl + 1, l + 1
		end
		return i + col - 1
	end
	function c:IsValid() return self.valid end
	function c:IsUsable() return self.usable end
	function c:GetText() return self.text end
	function c:SetText(s) self.text = s self.sets = self.sets + 1 end
	function c:InsertAt(line, col, s)
		local i = index(self, line, col)
		self.text = string.sub(self.text, 1, i - 1) .. s .. string.sub(self.text, i)
		self.inserts = self.inserts + 1
		if utf8.len(self.text) == nil then self.utf8ok = false end
	end
	function c:RemoveRange(l1, c1, l2, c2)
		local a, b = index(self, l1, c1), index(self, l2, c2)
		self.text = string.sub(self.text, 1, a - 1) .. string.sub(self.text, b)
	end
	function c:UndoMark() return "mark-1" end
	function c:UndoCollapse(m) self.collapses[#self.collapses + 1] = m end
	function c:GetFrame() return nil end
	return c
end

local now = 0
local function useFakeClock(t) now = t Typer.Clock = function() return now end end
local function restoreClock() Typer.Clock = SysTime end

local function linesOf(code) return string.Explode("\n", code) end
local function writeOps(code) return { { at = 1, del = 1, ins = linesOf(code) } } end

-- Runs Start and drives Step with the fake clock until done (or a step limit).
local function typeAll(ctrl, ops, durationMs, stepS)
	local info, err, done = nil, nil, false
	Typer.Start(ctrl, ops, durationMs, function(i, e) info, err, done = i, e, true end)
	local guard = 0
	while not done and guard < 10000 do
		now = now + (stepS or 0.016)
		Typer.Step()
		guard = guard + 1
	end
	return info, err, done
end

return {
	["instant: append, delete, replace"] = function(T)
		local c = fakeCtrl("a\nb")
		Typer.ApplyInstant(c, { { at = 3, del = 0, ins = { "c" } } })
		T.eq(c.text, "a\nb\nc", "append")
		c = fakeCtrl("a\nb\nc")
		Typer.ApplyInstant(c, { { at = 2, del = 1, ins = {} } })
		T.eq(c.text, "a\nc", "delete middle")
		c = fakeCtrl("a\nb\nc")
		Typer.ApplyInstant(c, { { at = 3, del = 1, ins = {} } })
		T.eq(c.text, "a\nb", "delete last line takes the line break before it")
		c = fakeCtrl("a\nb\nc")
		Typer.ApplyInstant(c, { { at = 2, del = 1, ins = { "B" } } })
		T.eq(c.text, "a\nB\nc", "replace")
		c = fakeCtrl("")
		Typer.ApplyInstant(c, { { at = 1, del = 1, ins = { "x", "y" } } })
		T.eq(c.text, "x\ny", "fill an empty tab")
		c = fakeCtrl("a\nb\nc")
		Typer.ApplyInstant(c, { { at = 1, del = 3, ins = { "" } } })
		T.eq(c.text, "", "delete everything")
	end,

	["an empty tab is one empty line, as the diff counts it"] = function(T)
		-- edit_code on an empty tab: "" -> "A\n" and "" -> "\nA" keep their blank line.
		for _, case in ipairs({
			{ ops = { { at = 1, del = 0, ins = { "A" } } }, want = "A\n" },
			{ ops = { { at = 2, del = 0, ins = { "A" } } }, want = "\nA" },
			{ ops = { { at = 1, del = 1, ins = {} } }, want = "" },
		}) do
			T.eq(Typer.ApplyToText("", case.ops), case.want, "reference")
			local c = fakeCtrl("")
			Typer.ApplyInstant(c, case.ops)
			T.eq(c.text, case.want, "instant")
			useFakeClock(100)
			c = fakeCtrl("")
			typeAll(c, case.ops, 300)
			restoreClock()
			T.eq(c.text, case.want, "typed")
		end
	end,

	["instant: three ops track the line offset"] = function(T)
		local c = fakeCtrl("a\nb\nc\nd\ne")
		Typer.ApplyInstant(c, {
			{ at = 2, del = 1, ins = { "B" } },
			{ at = 4, del = 1, ins = {} },
			{ at = 6, del = 0, ins = { "f" } },
		})
		T.eq(c.text, "a\nB\nc\ne\nf")
	end,

	["typing keeps UTF-8 whole at every step and ends exact"] = function(T)
		useFakeClock(100)
		local code = "@name test\n\tprint(\"héllo ✓\")\n\n\tend\n"
		local c = fakeCtrl("")
		local info, err = typeAll(c, writeOps(code), 1500)
		restoreClock()
		T.eq(err, nil)
		T.ok(info ~= nil, "finished")
		T.ok(c.utf8ok, "never split a character")
		T.eq(c.text, code)
		T.ok(c.inserts > 5, "typed in many steps, got " .. c.inserts)
	end,

	["pacing: done by the duration, not much earlier"] = function(T)
		useFakeClock(100)
		local code = string.rep("x = 1\n", 60)
		local c = fakeCtrl("")
		local finished = false
		Typer.Start(c, writeOps(code), 1500, function() finished = true end)
		now = 101.2
		Typer.Step()
		local partial = #c.text
		T.ok(not finished, "not finished at 1.2 s")
		T.ok(partial < 0.9 * #code, "less than 90% at 1.2 s, got " .. partial .. "/" .. #code)
		now = 101.5
		Typer.Step()
		restoreClock()
		T.ok(finished, "finished at 1.5 s")
		T.eq(c.text, code)
	end,

	["skip finishes at once"] = function(T)
		useFakeClock(100)
		local code = string.rep("y = 2\n", 40)
		local c = fakeCtrl("")
		local info
		Typer.Start(c, writeOps(code), 4000, function(i) info = i end)
		now = 100.5
		Typer.Step()
		Typer.Skip()
		restoreClock()
		T.ok(info ~= nil, "done after skip")
		T.eq(info and info.finishedEarly, true)
		T.eq(c.text, code)
		T.ok(not Typer.IsRunning(), "not running")
	end,

	["editor closed or tab switched: rest goes in instantly with a note"] = function(T)
		useFakeClock(100)
		local code = string.rep("z = 3\n", 40)
		local c = fakeCtrl("")
		local info
		Typer.Start(c, writeOps(code), 4000, function(i) info = i end)
		now = 100.5
		Typer.Step()
		c.usable = false
		now = 100.6
		Typer.Step()
		restoreClock()
		T.eq(c.text, code)
		T.ok(info and table.concat(info.notes, " "):find("finished instantly", 1, true), "note present")
	end,

	["tab closed while typing is an error"] = function(T)
		useFakeClock(100)
		local c = fakeCtrl("")
		local info, err
		Typer.Start(c, writeOps(string.rep("w = 4\n", 40)), 4000, function(i, e) info, err = i, e end)
		now = 100.5
		Typer.Step()
		c.valid = false
		now = 100.6
		Typer.Step()
		restoreClock()
		T.eq(info, nil)
		T.eq(err, "The tab was closed while typing.")
		T.ok(not Typer.IsRunning(), "not running")
	end,

	["undo is collapsed into one step"] = function(T)
		useFakeClock(100)
		local c = fakeCtrl("")
		typeAll(c, writeOps("a = 1\nb = 2\nc = 3"), 1500)
		restoreClock()
		T.eq(c.collapses, { "mark-1" })
	end,

	["an editor that can't be typed into gets the code pasted"] = function(T)
		local c = fakeCtrl("old")
		c.CanType = false
		local info
		Typer.Start(c, writeOps("new code\nline 2"), 1500, function(i) info = i end)
		T.eq(c.sets, 1)
		T.eq(c.text, "new code\nline 2")
		T.ok(info and table.concat(info.notes, " "):find("pasted", 1, true), "paste note")
	end,

	["codingmate_typing 0 is instant with no Think hook left"] = function(T)
		local cv = GetConVar("codingmate_typing")
		local before = cv:GetString()
		cv:SetString("0")
		local c = fakeCtrl("")
		local info
		Typer.Start(c, writeOps("q = 1\nr = 2"), 3000, function(i) info = i end)
		cv:SetString(before)
		T.eq(c.text, "q = 1\nr = 2")
		T.ok(info ~= nil, "done at once")
		T.eq(hook.GetTable().Think and hook.GetTable().Think.CodingMate_Typer, nil)
	end,

	["a second start while typing is refused"] = function(T)
		useFakeClock(100)
		local c1, c2 = fakeCtrl(""), fakeCtrl("")
		Typer.Start(c1, writeOps(string.rep("a\n", 50)), 4000, function() end)
		local err2
		Typer.Start(c2, writeOps("b"), 1000, function(_, e) err2 = e end)
		Typer.Skip()
		restoreClock()
		T.eq(err2, "Already typing.")
	end,

	["the skip button stays in the window's corner when the window is resized"] = function(T)
		useFakeClock(100)
		local frame = vgui.Create("DPanel")
		frame:SetSize(800, 500)
		local c = fakeCtrl("")
		function c:GetFrame() return frame end
		Typer.Start(c, writeOps(string.rep("a\n", 50)), 4000, function() end)
		local button = frame:GetChildren()[1]
		local function fromCorner()
			local x, y = button:GetPos()
			return { frame:GetWide() - x, frame:GetTall() - y }
		end
		local before = fromCorner()
		frame:SetSize(1200, 900)
		Typer.Step()
		local bigger = fromCorner()
		frame:SetSize(400, 300)
		Typer.Step()
		local smaller = fromCorner()
		Typer.Skip()
		restoreClock()
		frame:Remove()
		T.eq(bigger, before, "after making the window bigger")
		T.eq(smaller, before, "after making the window smaller")
	end,

	["a skip button that can't be made doesn't stop the typing"] = function(T)
		useFakeClock(100)
		local c = fakeCtrl("")
		function c:GetFrame() error("frame in a bad state") end
		local info
		local ok, err = pcall(Typer.Start, c, writeOps("abc"), 1000, function(i) info = i end)
		local running = Typer.IsRunning()
		if running then Typer.Skip() end
		restoreClock()
		T.ok(ok, "Start didn't fail: " .. tostring(err))
		T.eq(running, true, "typing went on")
		T.eq(c.text, "abc")
		T.ok(info ~= nil, "finished")
		T.eq(Typer.IsRunning(), false, "free for the next command")
	end,
}
