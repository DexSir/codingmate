-- On-screen note: "CodingMate: N new errors — tell your AI", bottom-right, for a few seconds
-- after a new error. Turn it off with codingmate_hud 0.
CodingMate = CodingMate or {}

local cvHud = CreateClientConVar("codingmate_hud", "1", true, false, "CodingMate: show the 'new errors' note on screen")

local cached, cachedAt = 0, 0

local function unreadErrors()
	local now = RealTime()
	if now - cachedAt > 0.25 then
		cached = CodingMate.Log and CodingMate.Log.UnreadErrors() or 0
		cachedAt = now
	end
	return cached
end

function CodingMate.HudText(n)
	return "CodingMate: " .. n .. (n == 1 and " new error" or " new errors") .. " — tell your AI"
end

CodingMate.HudStyle = { font = "DermaDefaultBold", pad = 5, bg = Color(0, 0, 0, 170), fg = Color(255, 135, 135) }

--- The note's box size in pixels for n errors (what draw.WordBox draws).
function CodingMate.HudBoxSize(n)
	local st = CodingMate.HudStyle
	surface.SetFont(st.font)
	local w, h = surface.GetTextSize(CodingMate.HudText(n))
	return w + st.pad * 2, h + st.pad * 2
end

local SHOW_SECONDS, FADE_SECONDS = 6, 0.5

--- Decides when the note is visible: from each new error, for SHOW_SECONDS and a short fade.
function CodingMate.NewHudNote()
	local lastCount, shownAt = 0, 0
	local self = {}

	--- How visible the note is, 0 to 1, with n unread errors at time `now` (seconds).
	function self.Alpha(n, now)
		if n > lastCount then shownAt = now end
		lastCount = n
		if n <= 0 then return 0 end
		return math.Clamp((shownAt + SHOW_SECONDS + FADE_SECONDS - now) / FADE_SECONDS, 0, 1)
	end

	return self
end

local note = CodingMate.NewHudNote()

hook.Add("HUDPaint", "CodingMate_Hud", function()
	if not cvHud:GetBool() then return end
	local n = unreadErrors()
	local alpha = note.Alpha(n, RealTime())
	if alpha <= 0 then return end
	local st = CodingMate.HudStyle
	draw.WordBox(st.pad, ScrW() - 24, ScrH() - 140, CodingMate.HudText(n), st.font,
		ColorAlpha(st.bg, st.bg.a * alpha), ColorAlpha(st.fg, st.fg.a * alpha), TEXT_ALIGN_RIGHT, TEXT_ALIGN_TOP)
end)
