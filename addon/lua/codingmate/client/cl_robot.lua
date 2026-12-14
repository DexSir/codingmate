-- The little robot that peeks up from the bottom-right corner while the E2 or Starfall
-- editor is open. Asleep: no AI app is connected; click it for the setup prompt.
-- Awake (green antenna): an AI app runs CodingMate's MCP server. Typing: the AI is writing.
-- An AI app is "connected" while its server keeps data/codingmate/ai/<pid>.json fresh.
-- Turn it off with codingmate_icon 0.
CodingMate = CodingMate or {}
CodingMate.Robot = CodingMate.Robot or {}
local Robot = CodingMate.Robot

local cvIcon = CreateClientConVar("codingmate_icon", "1", true, false, "CodingMate: show the robot in the editor's corner")

Robot.Prompt = "Set up CodingMate so you can write code for me in the Expression 2 and Starfall editors inside Garry's Mod. Follow the steps at https://raw.githubusercontent.com/DexSir/codingmate/main/SETUP.md and do them all yourself."
Robot.dir = Robot.dir or "codingmate/ai"

-- The server rewrites its file every 2 s; three missed writes means it's gone.
local FRESH_MS = 6000
-- os.time() has whole seconds, so a real file can look up to 1 s "from the future". Anything
-- further ahead (a clock set back, or a file someone else wrote) would never go stale: ignore it.
local AHEAD_MS = 2000
-- Size and placement, in pixels.
Robot.SIZE, Robot.PEEK, Robot.MARGIN = 32, 22, 12

--- Wall-clock milliseconds, comparable with the server's Date.now() on the same PC.
function Robot.NowMs()
	return os.time() * 1000
end

--- The presence files written within the last 6 s, as { app, client, at } tables.
function Robot.Fresh(nowMs)
	local out = {}
	for _, name in ipairs(file.Find(Robot.dir .. "/*.json", "DATA") or {}) do
		local body = file.Read(Robot.dir .. "/" .. name, "DATA")
		local t = body and util.JSONToTable(body)
		if istable(t) and isnumber(t.at) and nowMs - t.at < FRESH_MS and t.at - nowMs < AHEAD_MS then
			out[#out + 1] = {
				app = isstring(t.app) and t.app ~= "" and t.app or "an AI app",
				client = isstring(t.client) and t.client or "",
				at = t.at,
			}
		end
	end
	return out
end

--- Unique app names, in first-seen order.
function Robot.Apps(entries)
	local seen, names = {}, {}
	for _, e in ipairs(entries) do
		if not seen[e.app] then
			seen[e.app] = true
			names[#names + 1] = e.app
		end
	end
	return names
end

function Robot.State(apps, typing)
	if #apps == 0 then return "asleep" end
	return typing and "typing" or "awake"
end

function Robot.Tooltip(apps)
	if #apps == 0 then return "No AI connected · click to set one up" end
	return "Connected · " .. table.concat(apps, ", ")
end

function Robot.ShouldShow()
	if not cvIcon:GetBool() then return false end
	local eds = CodingMate.Editors or {}
	local function open(ed) return ed ~= nil and isfunction(ed.IsOpen) and ed.IsOpen() end
	return open(eds.e2) or open(eds.starfall)
end

--- Top-left corner of the robot's 32 px square: it peeks 22 px over the bottom edge,
--- 12 px from the right, and rises by `lift` px on hover.
function Robot.Position(scrW, scrH, lift)
	return scrW - Robot.MARGIN - Robot.SIZE, scrH - Robot.PEEK - (lift or 0)
end

--- Is the AI writing into an editor right now?
function Robot.IsTyping()
	local typer = CodingMate.Typer
	if typer and isfunction(typer.IsRunning) and typer.IsRunning() then return true end
	return CodingMate.Live ~= nil and CodingMate.Live.busy == true
end

----------------------------------------------------------------------------------------
-- Panels. The robot and its card are tiny popups that can't take the keyboard: they stay
-- clickable on top of a focused (even full-screen) editor while typing still goes to it.
----------------------------------------------------------------------------------------

-- Reloading this file replaces the panels with ones that use the new code.
if IsValid(Robot.panel) then Robot.panel:Remove() end
if IsValid(Robot.card) then Robot.card:Remove() end
Robot.panel, Robot.card = nil, nil

local CARD_W, CARD_PAD, CARD_GAP = 280, 12, 7
local REFRESH_S = 0.5

local C = {
	ink = Color(27, 27, 29), face = Color(242, 242, 244),
	sleepInk = Color(58, 58, 62), sleepFace = Color(154, 154, 160), sleepStick = Color(107, 107, 112), ledOff = Color(85, 86, 91),
	green = Color(52, 199, 89), blue = Color(10, 132, 255), z = Color(142, 142, 147),
	cardBg = Color(35, 36, 40), cardEdge = Color(58, 59, 64), text = Color(230, 230, 234), dim = Color(169, 169, 174),
	faint = Color(142, 142, 147), codeBg = Color(22, 23, 26), codeEdge = Color(48, 49, 54), code = Color(215, 215, 219),
}

surface.CreateFont("CodingMateCardTitle", { font = "Roboto", size = 15, weight = 700, extended = true })
surface.CreateFont("CodingMateCardText", { font = "Roboto", size = 13, weight = 500, extended = true })
surface.CreateFont("CodingMateCardSmall", { font = "Roboto", size = 12, weight = 500, extended = true })
surface.CreateFont("CodingMateCardCode", { font = "Consolas", size = 13, weight = 500, extended = true })
surface.CreateFont("CodingMateRobotZ", { font = "Roboto", size = 11, weight = 800 })

--- Splits text into lines no wider than `width` px; words longer than a line (the URL) are cut.
local function wrapLines(text, font, width)
	surface.SetFont(font)
	local lines, line = {}, ""
	local function fits(s) return (surface.GetTextSize(s)) <= width end
	for word in string.gmatch(text, "%S+") do
		local try = line == "" and word or line .. " " .. word
		if fits(try) then
			line = try
		else
			if line ~= "" then lines[#lines + 1] = line end
			line = ""
			for _, ch in utf8.codes(word) do
				local c = utf8.char(ch)
				if line ~= "" and not fits(line .. c) then
					lines[#lines + 1] = line
					line = ""
				end
				line = line .. c
			end
		end
	end
	if line ~= "" then lines[#lines + 1] = line end
	return lines
end

-- A block of wrapped text, optionally in a dark code box or after a status dot.
local TEXT = {}
function TEXT:Init()
	self.text, self.font, self.color = "", "CodingMateCardText", C.text
	self.pad, self.indent, self.lines, self.lineH = 0, 0, {}, 15
	self:SetMouseInputEnabled(false)
end
function TEXT:Setup(font, color, opts)
	self.font, self.color = font, color
	opts = opts or {}
	self.box, self.dot = opts.box, opts.dot
	self.pad = opts.box and 7 or 0
	self.indent = opts.dot and 13 or 0
	return self
end
function TEXT:SetText(text) self.text = text or "" self:Fit() end
function TEXT:GetText() return self.text end
function TEXT:Fit()
	self.lines = wrapLines(self.text, self.font, math.max(self:GetWide() - self.pad * 2 - self.indent, 40))
	surface.SetFont(self.font)
	local _, h = surface.GetTextSize("Ag")
	self.lineH = h
	self:SetTall(math.max(#self.lines, 1) * h + self.pad * 2)
end
function TEXT:Paint(w, h)
	if self.box then
		draw.RoundedBox(6, 0, 0, w, h, C.codeEdge)
		draw.RoundedBox(5, 1, 1, w - 2, h - 2, C.codeBg)
	end
	if self.dot then draw.RoundedBox(3, 0, math.floor(self.lineH / 2) - 3, 7, 7, self.dot) end
	for i, line in ipairs(self.lines) do
		draw.SimpleText(line, self.font, self.pad + self.indent, self.pad + (i - 1) * self.lineH, self.color)
	end
end
vgui.Register("CodingMateText", TEXT, "Panel")

local function makeButton(parent, text, primary)
	local b = vgui.Create("DButton", parent)
	b:SetFont("CodingMateCardSmall")
	b:SetText(text)
	b:SetTextColor(primary and color_white or C.blue)
	b.primary = primary
	b.Paint = function(s, w, h)
		if s.primary then draw.RoundedBox(5, 0, 0, w, h, s:IsHovered() and Color(64, 156, 255) or C.blue) end
	end
	b.FitText = function(s)
		surface.SetFont("CodingMateCardSmall")
		local tw = surface.GetTextSize(s:GetText())
		s:SetSize(tw + (s.primary and 24 or 2), 22)
		if not s.primary then s:SetContentAlignment(4) end
	end
	b:FitText()
	return b
end

-- A row: wrapped small text on the left, a Copy button on the right.
local ROW = {}
function ROW:Init()
	self.note = vgui.Create("CodingMateText", self):Setup("CodingMateCardSmall", C.faint)
	self.button = makeButton(self, "Copy", true)
	self.button.DoClick = function() Robot.CopyPrompt() end
end
function ROW:Fit()
	local bw = self.button:GetWide()
	self.note:SetWide(self:GetWide() - bw - 8)
	self.note:Fit()
	local h = math.max(self.note:GetTall(), self.button:GetTall())
	self:SetTall(h)
	self.note:SetPos(0, math.floor((h - self.note:GetTall()) / 2))
	self.button:SetPos(self:GetWide() - bw, math.floor((h - self.button:GetTall()) / 2))
end
vgui.Register("CodingMateCopyRow", ROW, "Panel")

--- Keeps keyboard focus where it was (the editor) after a popup appears.
local function popupWithoutKeyboard(panel)
	local prev = vgui.GetKeyboardFocus()
	panel:MakePopup()
	panel:SetKeyboardInputEnabled(false)
	if IsValid(prev) and prev ~= panel then prev:RequestFocus() end
end

local function placeCard(card)
	local x = ScrW() - Robot.MARGIN - CARD_W
	local y = ScrH() - Robot.PEEK - 8 - 6 - card:GetTall()
	card:SetPos(x, y)
end

local function layoutCard(card)
	local inner = CARD_W - CARD_PAD * 2
	local y = 11
	for _, child in ipairs(card.order) do
		if child:IsVisible() then
			child:SetPos(CARD_PAD, y)
			if child.Fit then
				child:SetWide(inner)
				child:Fit()
			end
			y = y + child:GetTall() + CARD_GAP
		end
	end
	card:SetTall(y - CARD_GAP + 10)
	placeCard(card)
end

local function buildCard(kind, apps)
	local card = vgui.Create("Panel")
	card:SetSize(CARD_W, 100)
	card.kind = kind
	card.Paint = function(s, w, h)
		draw.RoundedBox(8, 0, 0, w, h, C.cardEdge)
		draw.RoundedBox(7, 1, 1, w - 2, h - 2, C.cardBg)
	end

	local asleep = kind == "asleep"
	card.Title = vgui.Create("CodingMateText", card):Setup("CodingMateCardTitle", C.text, { dot = asleep and C.faint or C.green })
	card.Title:SetText(asleep and "No AI connected" or Robot.Tooltip(apps))
	card.Line = vgui.Create("CodingMateText", card):Setup("CodingMateCardText", C.dim)
	card.Line:SetText(asleep and "Paste this into your AI app (one that can run commands, like Claude Code or Cursor) and send it."
		or "Ask it for a chip, like: write an E2 that…")
	card.PromptBox = vgui.Create("CodingMateText", card):Setup("CodingMateCardCode", C.code, { box = true })
	card.PromptBox:SetText(Robot.Prompt)
	card.Row = vgui.Create("CodingMateCopyRow", card)
	card.Row.note:SetText(asleep and "The robot wakes up once it's connected." or "")
	card.CopyButton = card.Row.button

	if asleep then
		card.order = { card.Title, card.Line, card.PromptBox, card.Row }
	else
		card.Toggle = makeButton(card, "Set up another AI app", false)
		card.Toggle.DoClick = function()
			local show = not card.PromptBox:IsVisible()
			card.PromptBox:SetVisible(show)
			card.Row:SetVisible(show)
			layoutCard(card)
		end
		card.PromptBox:SetVisible(false)
		card.Row:SetVisible(false)
		card.order = { card.Title, card.Line, card.Toggle, card.PromptBox, card.Row }
	end
	layoutCard(card)
	popupWithoutKeyboard(card)
	return card
end

--- Re-reads who is connected (files) and whether the AI is typing; updates the tooltip and
--- swaps the card when the robot wakes up or falls asleep while it's open.
function Robot.Refresh()
	Robot.apps = Robot.Apps(Robot.Fresh(Robot.NowMs()))
	Robot.state = Robot.State(Robot.apps, Robot.IsTyping())
	Robot.refreshedAt = RealTime()
	Robot.UpdateTooltip()
	local card = Robot.Card()
	if card then
		local kind = Robot.state == "asleep" and "asleep" or "awake"
		local title = kind == "asleep" and "No AI connected" or Robot.Tooltip(Robot.apps)
		if card.kind ~= kind then
			Robot.CloseCard()
			Robot.OpenCard()
		elseif card.Title:GetText() ~= title then
			card.Title:SetText(title)
			layoutCard(card)
		end
	end
	return Robot.state
end

--- The robot's hover text; none while the card is open, so it can't cover the card.
function Robot.UpdateTooltip()
	local p = Robot.panel
	if not IsValid(p) then return end
	local tip = Robot.Card() and "" or Robot.Tooltip(Robot.apps or {})
	if tip == p.tip then return end
	p.tip = tip
	if tip == "" then
		p:SetTooltip(false)
		if isfunction(RemoveTooltip) then RemoveTooltip(true) end
	else
		p:SetTooltip(tip)
	end
end

function Robot.CurrentState()
	if not Robot.state or RealTime() - (Robot.refreshedAt or 0) >= REFRESH_S then return Robot.Refresh() end
	return Robot.state
end

function Robot.Card()
	return IsValid(Robot.card) and Robot.card or nil
end

function Robot.OpenCard()
	Robot.CloseCard()
	if not IsValid(Robot.panel) then Robot.Panel() end
	Robot.focusBefore = vgui.GetKeyboardFocus()
	Robot.apps = Robot.Apps(Robot.Fresh(Robot.NowMs()))
	Robot.state = Robot.State(Robot.apps, Robot.IsTyping())
	Robot.refreshedAt = RealTime()
	Robot.card = buildCard(Robot.state == "asleep" and "asleep" or "awake", Robot.apps)
	Robot.UpdateTooltip()
	return Robot.card
end

--- Closes the card. Only a click on the robot passes giveFocusBack: a click elsewhere already
--- put focus where the player wanted it, and editors that just closed can't take typing.
function Robot.CloseCard(giveFocusBack)
	if IsValid(Robot.card) then Robot.card:Remove() end
	Robot.card = nil
	timer.Remove("CodingMateCopied")
	Robot.UpdateTooltip()
	local prev = Robot.focusBefore
	Robot.focusBefore = nil
	if giveFocusBack and IsValid(prev) and prev:IsVisible() then prev:RequestFocus() end
end

function Robot.ToggleCard()
	if Robot.Card() then Robot.CloseCard(true) else Robot.OpenCard() end
end

function Robot.CopyPrompt()
	SetClipboardText(Robot.Prompt) -- looked up at call time, so tests can stub it
	local card = Robot.Card()
	if not card then return end
	card.CopyButton:SetText("Copied")
	timer.Create("CodingMateCopied", 2, 1, function()
		local c = Robot.Card()
		if c then c.CopyButton:SetText("Copy") end
	end)
end

-- The robot itself: mockup A, drawn in code.
local ROBOT = {}
function ROBOT:Init()
	self:SetSize(Robot.SIZE, 40)
	self:SetCursor("hand")
	self.lift = 0
end

function ROBOT:Think()
	if not Robot.ShouldShow() then
		self:SetVisible(false)
		Robot.CloseCard()
		return
	end
	local target = self:IsHovered() and 8 or 0
	self.lift = Lerp(math.min(FrameTime() * 14, 1), self.lift, target)
	if math.abs(self.lift - target) < 0.3 then self.lift = target end
	self:SetPos(Robot.Position(ScrW(), ScrH(), math.Round(self.lift)))

	if RealTime() - (Robot.refreshedAt or 0) >= REFRESH_S then
		Robot.Refresh()
	elseif Robot.state ~= "asleep" then
		Robot.state = Robot.State(Robot.apps or {}, Robot.IsTyping())
	end

	-- Clicking into the editor brings it forward; come back on top (keyboard stays there).
	self:MoveToFront()
	local card = Robot.Card()
	if card then
		card:MoveToFront()
		placeCard(card)
		if input.IsKeyDown(KEY_ESCAPE) or gui.IsGameUIVisible() then Robot.CloseCard() end
	end
end

-- A click anywhere but the card closes it (a click on the robot toggles it there instead).
-- These run on every press, even one too quick for a per-frame check to see.
local function isOurs(pnl)
	if not IsValid(pnl) then return false end
	if pnl == Robot.panel then return true end
	local card = Robot.Card()
	return card ~= nil and (pnl == card or card:IsOurChild(pnl))
end
hook.Add("VGUIMousePressed", "CodingMateRobotCard", function(pnl)
	if Robot.Card() and not isOurs(pnl) then Robot.CloseCard() end
end)
hook.Add("GUIMousePressed", "CodingMateRobotCard", function()
	if Robot.Card() then Robot.CloseCard() end
end)

function ROBOT:OnMousePressed(code)
	if code == MOUSE_LEFT then Robot.ToggleCard() end
end

local function eyes(color, dx, closed)
	for _, cx in ipairs({ 12, 21 }) do
		if closed then
			surface.SetDrawColor(color)
			surface.DrawRect(cx - 2 + dx, 17, 4, 1)
		else
			draw.RoundedBox(2, cx - 2 + dx, 14, 4, 6, color)
		end
	end
end

function ROBOT:Paint(w, h)
	local st = Robot.state or "asleep"
	local t = RealTime()
	if st == "asleep" then
		surface.SetDrawColor(C.sleepStick)
		surface.DrawRect(15, 3, 2, 6)
		draw.RoundedBox(2, 14, 1, 5, 5, C.ledOff)
		draw.RoundedBox(7, 4, 8, 24, 22, C.sleepInk)
		draw.RoundedBox(6, 6, 10, 20, 18, C.sleepFace)
		surface.SetDrawColor(C.sleepInk)
		for _, x in ipairs({ 9, 18 }) do
			surface.DrawLine(x, 17, x + 2, 19)
			surface.DrawLine(x + 2, 19, x + 4, 19)
			surface.DrawLine(x + 4, 19, x + 6, 17)
		end
		draw.SimpleText("z", "CodingMateRobotZ", 24, math.Round(math.sin(t * 2) * 1), C.z)
		return
	end
	local typing = st == "typing"
	local led = typing and C.blue or C.green
	local glow = typing and (70 + 90 * math.abs(math.sin(t * 6))) or 80
	draw.RoundedBox(4, 12, 0, 9, 8, ColorAlpha(led, glow))
	surface.SetDrawColor(C.ink)
	surface.DrawRect(15, 3, 2, 6)
	draw.RoundedBox(2, 14, 1, 5, 5, led)
	draw.RoundedBox(7, 4, 8, 24, 22, C.ink)
	draw.RoundedBox(6, 6, 10, 20, 18, C.face)
	local dx = typing and math.Round(math.sin(t * 5) * 1.3) or 0
	eyes(C.ink, dx, (t % 4) < 0.15)
end
vgui.Register("CodingMateRobot", ROBOT, "Panel")

--- The robot's panel, made on first use.
function Robot.Panel()
	if IsValid(Robot.panel) then return Robot.panel end
	local p = vgui.Create("CodingMateRobot")
	popupWithoutKeyboard(p)
	Robot.panel = p
	Robot.Refresh()
	return p
end

-- Show the robot when an editor opens; its own Think hides it again when they close.
timer.Create("CodingMateRobot", 0.1, 0, function()
	if not Robot.ShouldShow() then return end
	local p = Robot.Panel()
	if not p:IsVisible() then
		p:SetVisible(true)
		p:MoveToFront()
	end
end)

-- For the live end-to-end check: who the robot thinks is connected, read fresh from the files.
-- Typing counts only the typing animation here: this query itself keeps the bridge busy.
CodingMate.RegisterCommand("robot_state", function(_, reply)
	local apps = Robot.Apps(Robot.Fresh(Robot.NowMs()))
	local typer = CodingMate.Typer
	local typing = typer ~= nil and isfunction(typer.IsRunning) and typer.IsRunning() or false
	local p = Robot.panel
	reply(true, { state = Robot.State(apps, typing), tooltip = Robot.Tooltip(apps), visible = IsValid(p) and p:IsVisible() or false })
end)
