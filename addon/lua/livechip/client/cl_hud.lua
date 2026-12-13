-- On-screen note: "LiveChip: N new errors — tell your AI", bottom-right, while there are
-- unread errors in the log. Turn it off with livechip_hud 0.
LiveChip = LiveChip or {}

local cvHud = CreateClientConVar("livechip_hud", "1", true, false, "LiveChip: show the 'new errors' note on screen")

local cached, cachedAt = 0, 0

local function unreadErrors()
	local now = RealTime()
	if now - cachedAt > 0.25 then
		cached = LiveChip.Log and LiveChip.Log.UnreadErrors() or 0
		cachedAt = now
	end
	return cached
end

function LiveChip.HudText(n)
	return "LiveChip: " .. n .. (n == 1 and " new error" or " new errors") .. " — tell your AI"
end

LiveChip.HudStyle = { font = "DermaDefaultBold", pad = 5, bg = Color(0, 0, 0, 170), fg = Color(255, 135, 135) }

--- The note's box size in pixels for n errors (what draw.WordBox draws).
function LiveChip.HudBoxSize(n)
	local st = LiveChip.HudStyle
	surface.SetFont(st.font)
	local w, h = surface.GetTextSize(LiveChip.HudText(n))
	return w + st.pad * 2, h + st.pad * 2
end

hook.Add("HUDPaint", "LiveChip_Hud", function()
	if not cvHud:GetBool() then return end
	local n = unreadErrors()
	if n <= 0 then return end
	local st = LiveChip.HudStyle
	draw.WordBox(st.pad, ScrW() - 24, ScrH() - 140, LiveChip.HudText(n), st.font, st.bg, st.fg, TEXT_ALIGN_RIGHT, TEXT_ALIGN_TOP)
end)
