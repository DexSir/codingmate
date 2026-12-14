-- On-screen note: "CodingMate: N new errors — tell your AI", bottom-right, while there are
-- unread errors in the log. Turn it off with codingmate_hud 0.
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

hook.Add("HUDPaint", "CodingMate_Hud", function()
	if not cvHud:GetBool() then return end
	local n = unreadErrors()
	if n <= 0 then return end
	local st = CodingMate.HudStyle
	draw.WordBox(st.pad, ScrW() - 24, ScrH() - 140, CodingMate.HudText(n), st.font, st.bg, st.fg, TEXT_ALIGN_RIGHT, TEXT_ALIGN_TOP)
end)
