-- Self-tests for searching the installed E2 and Starfall APIs. Run: CodingMate.SelfTest("reference")
-- Small made-up API tables stand in for Wiremod's function list and Starfall's docs; E2's own
-- signature and type-name functions do the formatting, as they do in the real search.
local R = CodingMate.Reference

local function e2src(extra)
	local src = {
		funcs = {
			["holoCreate(n)"] = { "holoCreate(n)", "e", false, 10, argnames = { "index" }, extension = "holo" },
			["holoCreate(nv)"] = { "holoCreate(nv)", "e", false, 10, argnames = { "index", "position" }, extension = "holo" },
			["holoAlpha(nn)"] = { "holoAlpha(nn)", "", false, 5, argnames = { "index", "alpha" }, extension = "holo" },
			["pos(e:)"] = { "pos(e:)", "v", false, 5, extension = "entity" },
			["timer(snf)"] = { "timer(snf)", "", false, 5, argnames = { "name", "delay", "callback" }, extension = "timer" },
			["timer(sn)"] = { "timer(sn)", "", false, 5, extension = "timer", attributes = { deprecated = true } },
		},
		descriptions = {
			["holoCreate(n)"] = "Creates a new hologram entity",
			["pos(e:)"] = "Gets the position of the entity",
			["timer(snf)"] = "Creates a callback timer with the name S, delay of N seconds",
			["timer(sn)"] = "DEPRECATED. Sets a one-time timer with entered name and delay in milliseconds",
			["holoAlpha(nn)"] = string.rep("very long ", 100),
		},
		events = {
			chat = { name = "chat", args = { { placeholder = "Player", type = "e" }, { placeholder = "Message", type = "s" } } },
		},
		constants = { _HUD_PRINTCENTER = { type = "n", value = 4, extension = "debug" } },
		signature = E2Lib.generate_signature,
		typeName = E2Lib.typeName,
	}
	for k, v in pairs(extra or {}) do src[k] = v end
	return src
end

local function sfdocs()
	return {
		Libraries = {
			hologram = { name = "hologram", realm = "shared", description = "Library for creating holograms", tables = {}, methods = {
				create = { name = "create", realm = "shared", description = " Creates a hologram.",
					params = { { name = "pos", type = "Vector" }, { name = "ang", type = "Angle" }, { name = "model", type = "string" }, { name = "scale", type = "Vector?" } },
					returns = { { type = "Hologram?" } } },
			} },
			builtins = { name = "builtins", realm = "shared", methods = {
				chip = { name = "chip", realm = "shared", description = " Returns the entity of the processor this script runs on.", params = {}, returns = { { type = "Entity" } } },
			}, tables = {
				IN_KEY = { name = "IN_KEY", realm = "shared", description = "ENUMs of in_keys", fields = { { name = "ALT1" }, { name = "USE" } } },
			} },
		},
		Types = {
			Entity = { name = "Entity", methods = {
				getPos = { name = "getPos", realm = "shared", description = " Returns the position of the entity", params = {}, returns = { { type = "Vector" } } },
			} },
		},
		Hooks = {
			Think = { name = "Think", realm = "shared", description = " Called each frame on the client and each game tick on the server." },
			PlayerSay = { name = "PlayerSay", realm = "server", description = " Called when a player says something",
				params = { { name = "ply", type = "Player" }, { name = "text", type = "string" }, { name = "teamChat", type = "boolean" } } },
		},
		Directives = {
			include = { name = "include", realm = "shared", description = " Mark a file to be included in the upload.", params = { { name = "Path", type = "path" } } },
		},
	}
end

local function sigs(found)
	local out = {}
	for i, r in ipairs(found.results) do out[i] = r.signature end
	return out
end

return {
	["E2: an exact name comes first, shortest overload first, in readable form"] = function(T)
		local found = R.SearchE2("holocreate", 10, e2src())
		T.eq(sigs(found), { "holoCreate(number index) -> entity", "holoCreate(number index, vector position) -> entity" })
		T.eq(found.results[1].kind, "function")
		T.eq(found.results[1].description, "Creates a new hologram entity")
		T.eq(found.results[1].extension, "holo")
	end,

	["E2: a method is shown on its type"] = function(T)
		T.eq(sigs(R.SearchE2("pos", 10, e2src())), { "entity:pos() -> vector" })
	end,

	["E2: deprecated overloads say so and come after the current ones"] = function(T)
		local found = R.SearchE2("timer", 10, e2src())
		T.eq(sigs(found), { "timer(string name, number delay, function callback)", "timer(string, number)" })
		T.eq(found.results[1].deprecated, nil)
		T.eq(found.results[2].deprecated, true)
	end,

	["E2: events are written the way code declares them"] = function(T)
		local found = R.SearchE2("chat", 10, e2src())
		T.eq(found.results[1].kind, "event")
		T.eq(found.results[1].signature, "event chat(Player:entity, Message:string)")
	end,

	["E2: constants give their value"] = function(T)
		local found = R.SearchE2("_hud_printcenter", 10, e2src())
		T.eq(found.results[1].kind, "constant")
		T.eq(found.results[1].signature, "_HUD_PRINTCENTER")
		T.eq(found.results[1].value, 4)
	end,

	["every word must match, in the name or the description"] = function(T)
		T.eq(sigs(R.SearchE2("hologram create", 10, e2src())), { "holoCreate(number index) -> entity" })
		T.eq(#R.SearchE2("hologram zebra", 10, e2src()).results, 0)
	end,

	["results stop at the limit and say how many more there are"] = function(T)
		local found = R.SearchE2("holo", 1, e2src())
		T.eq(#found.results, 1)
		T.eq(found.more, 2)
	end,

	["long descriptions are cut"] = function(T)
		local d = R.SearchE2("holoalpha", 10, e2src()).results[1].description
		T.ok(#d <= R.MAX_DESC + 3, "cut to about MAX_DESC: " .. #d)
		T.ok(string.EndsWith(d, "..."), "marked as cut")
	end,

	["an empty or symbol-only query finds nothing instead of everything"] = function(T)
		T.eq(#R.SearchE2("", 10, e2src()).results, 0)
		T.eq(#R.SearchE2("()", 10, e2src()).results, 0)
	end,

	["Starfall: library functions with parameters, returns and realm"] = function(T)
		local r = R.SearchSF("hologram.create", 10, sfdocs()).results[1]
		T.eq(r.signature, "hologram.create(pos: Vector, ang: Angle, model: string, scale: Vector?) -> Hologram?")
		T.eq(r.realm, "shared")
		T.eq(r.kind, "function")
	end,

	["Starfall: built-in functions have no library prefix"] = function(T)
		T.eq(sigs(R.SearchSF("chip", 10, sfdocs())), { "chip() -> Entity" })
	end,

	["Starfall: type methods use a colon"] = function(T)
		local r = R.SearchSF("getpos", 10, sfdocs()).results[1]
		T.eq(r.signature, "Entity:getPos() -> Vector")
		T.eq(r.kind, "method")
	end,

	["Starfall: hooks show how to add them"] = function(T)
		T.eq(R.SearchSF("think", 10, sfdocs()).results[1].signature, 'hook.add("think", "name", function() end)')
		local say = R.SearchSF("playersay", 10, sfdocs()).results[1]
		T.eq(say.signature, 'hook.add("playersay", "name", function(ply, text, teamChat) end)')
		T.eq(say.realm, "server")
		T.eq(say.kind, "hook")
	end,

	["the words hook, event and directive pick that kind"] = function(T)
		T.eq(R.SearchSF("hook think", 10, sfdocs()).results[1].kind, "hook")
		T.eq(R.SearchSF("directive include", 10, sfdocs()).results[1].kind, "directive")
		T.eq(R.SearchE2("event chat", 10, e2src()).results[1].kind, "event")
	end,

	["a method asked for on the wrong type is found on the type that has it"] = function(T)
		T.eq(sigs(R.SearchSF("Hologram:getPos", 10, sfdocs())), { "Entity:getPos() -> Vector" })
	end,

	["Starfall: directives and enums"] = function(T)
		T.eq(R.SearchSF("include", 10, sfdocs()).results[1].signature, "--@include Path")
		local enum = R.SearchSF("in_key", 10, sfdocs()).results[1]
		T.eq(enum.kind, "enum")
		T.eq(enum.signature, "IN_KEY.ALT1, IN_KEY.USE")
	end,
}
