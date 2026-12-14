-- CodingMate: lets Claude type Expression 2 / Starfall code live in the in-game editors.
-- Client realm: editors, typing, chips, log and the shared-folder bridge.
-- Server realm: only captures chip errors/prints and sends them to the chip's owner.
CodingMate = CodingMate or {}
CodingMate.Version = "0.1.0"

-- Load order matters: later files use what earlier ones define.
local CLIENT_FILES = {
	"codingmate/client/cl_selftest.lua",
	"codingmate/client/cl_commands.lua",
	"codingmate/client/cl_bridge.lua",
	"codingmate/client/cl_typer.lua",
	"codingmate/client/cl_tabs.lua",
	"codingmate/client/cl_editor_e2.lua",
	"codingmate/client/cl_editor_sf.lua",
	"codingmate/client/cl_editor_cmds.lua",
	"codingmate/client/cl_chips.lua",
	"codingmate/client/cl_log.lua",
	"codingmate/client/cl_hud.lua",
	"codingmate/client/cl_robot.lua",
}
local SERVER_FILES = {
	"codingmate/server/sv_capture.lua",
}

if SERVER then
	util.AddNetworkString("codingmate_log")
	for _, f in ipairs(CLIENT_FILES) do AddCSLuaFile(f) end
	-- Self-tests are a developer tool: only singleplayer gets them, not every client on a server.
	if game.SinglePlayer() then
		for _, f in ipairs(file.Find("codingmate/tests/*.lua", "LUA")) do AddCSLuaFile("codingmate/tests/" .. f) end
	end
	for _, f in ipairs(SERVER_FILES) do include(f) end
else
	for _, f in ipairs(CLIENT_FILES) do include(f) end
end
