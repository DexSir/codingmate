-- LiveChip: lets Claude type Expression 2 / Starfall code live in the in-game editors.
-- Client realm: editors, typing, chips, log and the shared-folder bridge.
-- Server realm: only captures chip errors/prints and sends them to the chip's owner.
LiveChip = LiveChip or {}
LiveChip.Version = "0.1.0"

-- Load order matters: later files use what earlier ones define.
local CLIENT_FILES = {
	"livechip/client/cl_selftest.lua",
	"livechip/client/cl_commands.lua",
	"livechip/client/cl_bridge.lua",
	"livechip/client/cl_typer.lua",
	"livechip/client/cl_tabs.lua",
	"livechip/client/cl_editor_e2.lua",
	"livechip/client/cl_editor_sf.lua",
	"livechip/client/cl_editor_cmds.lua",
	"livechip/client/cl_chips.lua",
	"livechip/client/cl_log.lua",
	"livechip/client/cl_hud.lua",
	"livechip/client/cl_robot.lua",
}
local SERVER_FILES = {
	"livechip/server/sv_capture.lua",
}

if SERVER then
	util.AddNetworkString("livechip_log")
	for _, f in ipairs(CLIENT_FILES) do AddCSLuaFile(f) end
	-- Self-tests are a developer tool: only singleplayer gets them, not every client on a server.
	if game.SinglePlayer() then
		for _, f in ipairs(file.Find("livechip/tests/*.lua", "LUA")) do AddCSLuaFile("livechip/tests/" .. f) end
	end
	for _, f in ipairs(SERVER_FILES) do include(f) end
else
	for _, f in ipairs(CLIENT_FILES) do include(f) end
end
