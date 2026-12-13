-- On-screen note: "LiveChip: N new errors — tell Claude", bottom-right, while there are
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
	return "LiveChip: " .. n .. (n == 1 and " new error" or " new errors") .. " — tell Claude"
end

hook.Add("HUDPaint", "LiveChip_Hud", function()
	if not cvHud:GetBool() then return end
	local n = unreadErrors()
	if n <= 0 then return end
	draw.WordBox(8, ScrW() - 24, ScrH() - 140, LiveChip.HudText(n), "DermaLarge", Color(110, 0, 20, 220), color_white, TEXT_ALIGN_RIGHT, TEXT_ALIGN_TOP)
end)
