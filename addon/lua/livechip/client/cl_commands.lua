-- Command registry plus the `status` command.
LiveChip = LiveChip or {}
LiveChip.Commands = LiveChip.Commands or {}
LiveChip.Editors = LiveChip.Editors or {}

--- Register a command handler. fn(args, reply); reply(ok, resultOrError) may be called later.
function LiveChip.RegisterCommand(name, fn)
	LiveChip.Commands[name] = fn
end

local function sfMode()
	local cv = GetConVar("sf_editor_tab_editor")
	return cv and cv:GetString() or nil
end

--- What the heartbeat and `status` report about this game.
function LiveChip.EnvInfo()
	local ply = LocalPlayer()
	local hasSF = SF ~= nil and SF.Editor ~= nil
	return {
		v = 1,
		player = IsValid(ply) and ply:Nick() or "",
		map = game.GetMap(),
		e2 = E2Lib ~= nil and isfunction(openE2Editor),
		starfall = hasSF,
		sfMode = hasSF and sfMode() or nil,
		unread = LiveChip.Log and LiveChip.Log.UnreadCount() or 0,
	}
end

LiveChip.RegisterCommand("status", function(_, reply)
	local info = LiveChip.EnvInfo()
	info.v = nil
	info.editors = {}
	for _, lang in ipairs({ "e2", "starfall" }) do
		local ed = LiveChip.Editors[lang]
		local usable = ed and ed.IsAvailable()
		info.editors[lang] = {
			open = usable and ed.IsOpen() or false,
			tabs = usable and ed.TabCount() or 0,
		}
	end
	reply(true, info)
end)
