-- The typing animation. Works on a TextCtrl (built by the editor adapters):
--   CanType, IsValid(), IsUsable(), GetText(), SetText(s),
--   InsertAt(line, col, text), RemoveRange(l1, c1, l2, c2)  -- end position exclusive
--   UndoMark(), UndoCollapse(mark), GetFrame()
-- Lines and columns are 1-based; columns count bytes.
-- Ops: { at = line in the base code, del = lines to remove, ins = { new lines } }, ascending.
CodingMate = CodingMate or {}
CodingMate.Typer = CodingMate.Typer or {}
local Typer = CodingMate.Typer
Typer.Clock = Typer.Clock or SysTime

local cvTyping = CreateClientConVar("codingmate_typing", "1", true, false,
	"CodingMate: animate Claude's typing (0 = put the code in instantly)")

local INSTANT_NOTE = "The editor was closed or another tab was shown, so the rest was finished instantly."
local PASTE_NOTE = "This editor can't be typed into, so the code was pasted in at once."

--- Pure version of the ops, on a string (same rules as the MCP server's diff).
function Typer.ApplyToText(text, ops)
	local lines = string.Explode("\n", text)
	local offset = 0
	for _, op in ipairs(ops) do
		local s = op.at + offset
		for _ = 1, op.del or 0 do table.remove(lines, s) end
		for i, l in ipairs(op.ins or {}) do table.insert(lines, s + i - 1, l) end
		offset = offset + #(op.ins or {}) - (op.del or 0)
	end
	return table.concat(lines, "\n")
end

-- A job walks the ops: removals happen at once, inserted text is typed bit by bit.
local Job = {}
Job.__index = Job

local function newJob(ctrl, ops)
	local total = 0
	for _, op in ipairs(ops) do
		total = total + (utf8.len(table.concat(op.ins or {}, "\n")) or 0)
	end
	return setmetatable({ ctrl = ctrl, ops = ops, opIndex = 1, offset = 0, state = nil, total = total, emitted = 0 }, Job)
end

-- Does the op's removal, opens a line for its text, and returns where to type.
function Job:beginOp(op)
	local ctrl = self.ctrl
	local text = ctrl:GetText()
	local lines = string.Explode("\n", text)
	local n = #lines -- "" is one empty line, as the diff and ApplyToText count it
	local s = op.at + self.offset
	local d = op.del or 0
	local ins = op.ins or {}

	if d > 0 and n > 0 then
		local last = math.min(s + d - 1, n)
		if last < n then
			ctrl:RemoveRange(s, 1, last + 1, 1)
			n = n - (last - s + 1)
		elseif s > 1 then
			-- removing the last lines also removes the line break before them
			ctrl:RemoveRange(s - 1, #lines[s - 1] + 1, n, #lines[n] + 1)
			n = s - 1
		else
			if not (n == 1 and lines[1] == "") then ctrl:RemoveRange(1, 1, n, #lines[n] + 1) end
			n = 0
		end
	end
	if #ins == 0 then return nil end

	local body = table.concat(ins, "\n")
	if n == 0 then
		return { line = 1, col = 1, text = body, pos = 1 }
	elseif s <= n then
		ctrl:InsertAt(s, 1, "\n")
		return { line = s, col = 1, text = body, pos = 1 }
	end
	local cur = string.Explode("\n", ctrl:GetText())
	ctrl:InsertAt(n, #cur[n] + 1, "\n")
	return { line = n + 1, col = 1, text = body, pos = 1 }
end

function Job:finishOp()
	local op = self.ops[self.opIndex]
	self.offset = self.offset + #(op.ins or {}) - (op.del or 0)
	self.opIndex = self.opIndex + 1
	self.state = nil
end

-- Types up to `count` characters (whole UTF-8 characters) at the caret.
function Job:typeChars(count)
	local st = self.state
	local t = st.text
	if st.pos > #t then return 0 end
	local stop = (count == math.huge) and (#t + 1) or (utf8.offset(t, count + 1, st.pos) or (#t + 1))
	local chunk = string.sub(t, st.pos, stop - 1)
	self.ctrl:InsertAt(st.line, st.col, chunk)
	local breaks = select(2, string.gsub(chunk, "\n", ""))
	if breaks > 0 then
		st.line = st.line + breaks
		st.col = #string.match(chunk, "[^\n]*$") + 1
	else
		st.col = st.col + #chunk
	end
	st.pos = stop
	local typed = utf8.len(chunk) or #chunk
	self.emitted = self.emitted + typed
	return typed
end

--- Advances by up to n characters (math.huge = to the end). Returns true when all ops are done.
function Job:advance(n)
	while self.opIndex <= #self.ops do
		if not self.state then
			self.state = self:beginOp(self.ops[self.opIndex])
			if not self.state then
				self:finishOp()
				continue
			end
		end
		if n <= 0 then break end
		n = n - self:typeChars(n)
		if self.state.pos > #self.state.text then self:finishOp() end
	end
	return self.opIndex > #self.ops
end

function Typer.ApplyInstant(ctrl, ops)
	if ctrl.CanType == false then
		ctrl:SetText(Typer.ApplyToText(ctrl:GetText(), ops))
		return
	end
	newJob(ctrl, ops):advance(math.huge)
end

local run -- the animation in progress, if any

function Typer.IsRunning()
	return run ~= nil
end

local function finish(info, err)
	local r = run
	run = nil
	hook.Remove("Think", "CodingMate_Typer")
	if IsValid(r.button) then r.button:Remove() end
	if not err then pcall(r.ctrl.UndoCollapse, r.ctrl, r.mark) end
	r.onDone(info, err)
end

local function completeNow()
	run.job:advance(math.huge)
	finish({ finishedEarly = true, notes = run.notes })
end

function Typer.Skip()
	if run then completeNow() end
end

-- The skip button sits in the window's bottom-right corner. Placed again on every step, so it
-- follows when the player resizes the window while the code is being typed.
local function placeSkipButton(b)
	local frame = b:GetParent()
	b:SetPos(frame:GetWide() - 140, frame:GetTall() - 32)
end

local function step()
	local r = run
	if IsValid(r.button) then placeSkipButton(r.button) end
	if not r.ctrl:IsValid() then return finish(nil, "The tab was closed while typing.") end
	if not r.ctrl:IsUsable() then
		r.notes[#r.notes + 1] = INSTANT_NOTE
		return completeNow()
	end
	local frac = math.min(1, (Typer.Clock() - r.start) / r.duration)
	local target = math.floor(frac * r.job.total)
	local doneAll = r.job:advance(target - r.job.emitted)
	if frac >= 1 then doneAll = r.job:advance(math.huge) end
	if doneAll then finish({ finishedEarly = false, notes = r.notes }) end
end

--- One animation tick (the Think hook calls this; tests call it with a fake clock).
function Typer.Step()
	if not run then return end
	local ok, err = pcall(step)
	if not ok and run then finish(nil, "Typing failed: " .. tostring(err)) end
end

local function addSkipButton(ctrl)
	local frame = ctrl:GetFrame()
	if not IsValid(frame) then return nil end
	local b = vgui.Create("DButton", frame)
	b:SetText("Skip typing ▶▶")
	b:SetSize(130, 24)
	placeSkipButton(b)
	b.DoClick = function() Typer.Skip() end
	b:MoveToFront()
	return b
end

--- onDone(info) with info = { finishedEarly, notes }, or onDone(nil, err).
function Typer.Start(ctrl, ops, durationMs, onDone)
	if run then return onDone(nil, "Already typing.") end
	if ctrl.CanType == false then
		ctrl:SetText(Typer.ApplyToText(ctrl:GetText(), ops))
		return onDone({ finishedEarly = false, notes = { PASTE_NOTE } })
	end
	local mark = ctrl:UndoMark()
	if (durationMs or 0) <= 0 or not cvTyping:GetBool() then
		Typer.ApplyInstant(ctrl, ops)
		pcall(ctrl.UndoCollapse, ctrl, mark)
		return onDone({ finishedEarly = false, notes = {} })
	end
	local job = {
		ctrl = ctrl,
		job = newJob(ctrl, ops),
		onDone = onDone,
		mark = mark,
		notes = {},
		start = Typer.Clock(),
		duration = durationMs / 1000,
	}
	-- The skip button is a nicety: typing goes on without it. `run` is set last, so a failure
	-- before this point can't leave every later command answered with "Already typing."
	local made, button = pcall(addSkipButton, ctrl)
	job.button = made and button or nil
	run = job
	hook.Add("Think", "CodingMate_Typer", Typer.Step)
end
