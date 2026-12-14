-- Searching the Expression 2 and Starfall APIs installed in this game: the `lookup` command
-- behind the AI's search_api tool. It reads only what Wiremod and Starfall already keep on the
-- client (E2's function list and descriptions, Starfall's docs), so the answers match the
-- versions and extensions on this server, and it changes nothing.
CodingMate = CodingMate or {}
local R = {}
CodingMate.Reference = R

R.MAX_DESC = 300
local MAX_QUERY = 100
local MAX_LIMIT = 60

local function cutDesc(s)
	s = string.Trim(tostring(s or ""))
	if #s > R.MAX_DESC then s = string.Trim(string.sub(s, 1, R.MAX_DESC)) .. "..." end
	return s ~= "" and s or nil
end

-- Lowercase words of a query; anything but letters, digits, _ . : @ splits words.
local function queryWords(query)
	local words = {}
	for w in string.gmatch(string.lower(string.sub(tostring(query or ""), 1, MAX_QUERY)), "[%w_%.:@]+") do
		words[#words + 1] = w
	end
	return words
end

-- Score of a candidate for these words, or nil when a word matches neither its names nor
-- its description. `names` are lowercase; the first is the main name.
local function score(words, names, desc)
	if #words == 0 then return nil end
	local total = 0
	for _, w in ipairs(words) do
		local best = 0
		for _, n in ipairs(names) do
			if n == w then best = math.max(best, 100)
			elseif string.StartWith(n, w) then best = math.max(best, 60)
			elseif string.find(n, w, 1, true) then best = math.max(best, 40) end
		end
		if best == 0 and desc and string.find(desc, w, 1, true) then best = 10 end
		if best == 0 then return nil end
		total = total + best
	end
	return total / #words
end

-- Best first: score, then current before deprecated, then shorter, then alphabetical.
local function finish(found, limit)
	table.sort(found, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		if (a.result.deprecated or false) ~= (b.result.deprecated or false) then return not a.result.deprecated end
		if #a.result.signature ~= #b.result.signature then return #a.result.signature < #b.result.signature end
		return a.result.signature < b.result.signature
	end)
	limit = math.Clamp(math.floor(tonumber(limit) or 25), 1, MAX_LIMIT)
	local results = {}
	for i = 1, math.min(limit, #found) do results[i] = found[i].result end
	return { results = results, more = math.max(0, #found - limit) }
end

-- Expression 2 -----------------------------------------------------------------

local function e2Signature(src, sig, f)
	local ok, s = pcall(src.signature, sig, f[2], f.argnames)
	if not ok or not isstring(s) then s = sig end
	local ret, rest = string.match(s, "^([%w_]+)=(.+)$")
	if ret then s = rest .. " -> " .. ret end
	return (string.gsub(s, ",%s*", ", "))
end

local function e2TypeName(src, id)
	local ok, name = pcall(src.typeName, id)
	return ok and isstring(name) and name or tostring(id)
end

-- When "Type:name" or "lib.name" finds nothing (often the method lives on a parent type,
-- like Entity for holograms), search again for just the names after the separators.
local function withFallback(search)
	return function(query, limit, source)
		local res = search(query, limit, source)
		if #res.results > 0 or not string.find(tostring(query or ""), "[:%.]") then return res end
		local short = string.gsub(string.lower(tostring(query)), "[%w_]+[:%.]", "")
		if short == string.lower(tostring(query)) then return res end
		res = search(short, limit, source)
		res.note = "Nothing matched \"" .. tostring(query) .. "\" exactly; these match \"" .. string.Trim(short) .. "\"."
		return res
	end
end

--- Search E2's functions, events and constants. `src` holds Wiremod's tables (see E2Source).
local function searchE2(query, limit, src)
	local words, found = queryWords(query), {}
	if #words == 0 then return { results = {}, more = 0 } end
	for sig, f in pairs(src.funcs or {}) do
		local name, this = string.match(sig, "^([^(]+)%(([^:)]*):")
		name = name or string.match(sig, "^([^(]+)%(")
		if name then
			local desc = src.descriptions and src.descriptions[sig]
			local names = { string.lower(name) }
			if this and this ~= "" then names[2] = string.lower(e2TypeName(src, this) .. ":" .. name) end
			local s = score(words, names, desc and string.lower(desc) .. " " .. string.lower(f.extension or ""))
			if s then
				local attr = f.attributes or {}
				found[#found + 1] = { score = s, result = {
					kind = "function",
					signature = e2Signature(src, sig, f),
					description = cutDesc(desc),
					extension = f.extension,
					deprecated = attr.deprecated and true or nil,
				} }
			end
		end
	end
	for name, ev in pairs(src.events or {}) do
		local s = score(words, { string.lower(name), "event" }, nil)
		if s then
			local args = {}
			for i, a in ipairs(ev.args or {}) do args[i] = tostring(a.placeholder) .. ":" .. e2TypeName(src, a.type) end
			found[#found + 1] = { score = s, result = { kind = "event", signature = "event " .. name .. "(" .. table.concat(args, ", ") .. ")" } }
		end
	end
	for name, c in pairs(src.constants or {}) do
		local s = score(words, { string.lower(name) }, nil)
		if s then
			found[#found + 1] = { score = s, result = { kind = "constant", signature = name, value = istable(c) and c.value or c } }
		end
	end
	return finish(found, limit)
end
R.SearchE2 = withFallback(searchE2)

--- Wiremod's own tables, as the client holds them.
function R.E2Source()
	return {
		funcs = wire_expression2_funcs,
		descriptions = E2Helper and E2Helper.Descriptions,
		events = E2Lib and E2Lib.Env and E2Lib.Env.Events,
		constants = wire_expression2_constants,
		signature = E2Lib and E2Lib.generate_signature,
		typeName = E2Lib and E2Lib.typeName,
	}
end

-- Starfall ---------------------------------------------------------------------

local function sfParams(f)
	local p = {}
	for i, a in ipairs(f.params or {}) do p[i] = tostring(a.name) .. ": " .. tostring(a.type) end
	return table.concat(p, ", ")
end

local function sfReturns(f)
	local r = {}
	for i, a in ipairs(f.returns or {}) do r[i] = tostring(a.type) end
	return #r > 0 and (" -> " .. table.concat(r, ", ")) or ""
end

--- Search Starfall's library functions, type methods, hooks, directives and enums (SF.Docs).
local function searchSF(query, limit, docs)
	local words, found = queryWords(query), {}
	if #words == 0 then return { results = {}, more = 0 } end
	local function add(s, result)
		if s then found[#found + 1] = { score = s, result = result } end
	end
	local function lower(s) return string.lower(tostring(s or "")) end

	for libName, lib in pairs(docs.Libraries or {}) do
		local prefix = libName == "builtins" and "" or (libName .. ".")
		for name, f in pairs(lib.methods or {}) do
			add(score(words, { lower(name), lower(prefix .. name) }, lower(f.description)), {
				kind = "function", realm = f.realm, description = cutDesc(f.description),
				signature = prefix .. name .. "(" .. sfParams(f) .. ")" .. sfReturns(f),
			})
		end
		for name, t in pairs(lib.tables or {}) do
			local keys = {}
			for i, field in ipairs(t.fields or {}) do
				if i > 40 then keys[#keys + 1] = "..." break end
				keys[#keys + 1] = name .. "." .. tostring(field.name)
			end
			add(score(words, { lower(name), lower(prefix .. name) }, lower(t.description)), {
				kind = "enum", realm = t.realm, description = cutDesc(t.description),
				signature = table.concat(keys, ", "),
			})
		end
	end
	for typeName, t in pairs(docs.Types or {}) do
		for name, f in pairs(t.methods or {}) do
			add(score(words, { lower(name), lower(typeName .. ":" .. name) }, lower(f.description)), {
				kind = "method", realm = f.realm, description = cutDesc(f.description),
				signature = typeName .. ":" .. name .. "(" .. sfParams(f) .. ")" .. sfReturns(f),
			})
		end
	end
	for name, h in pairs(docs.Hooks or {}) do
		local p = {}
		for i, a in ipairs(h.params or {}) do p[i] = tostring(a.name) end
		add(score(words, { lower(name), "hook" }, lower(h.description)), {
			kind = "hook", realm = h.realm, description = cutDesc(h.description),
			signature = 'hook.add("' .. lower(name) .. '", "name", function(' .. table.concat(p, ", ") .. ") end)",
		})
	end
	for name, d in pairs(docs.Directives or {}) do
		local p = {}
		for i, a in ipairs(d.params or {}) do p[i] = tostring(a.name) end
		add(score(words, { lower(name), "--@" .. lower(name), "directive" }, lower(d.description)), {
			kind = "directive", realm = d.realm, description = cutDesc(d.description),
			signature = "--@" .. name .. (#p > 0 and (" " .. table.concat(p, " ")) or ""),
		})
	end
	return finish(found, limit)
end
R.SearchSF = withFallback(searchSF)

-- The command --------------------------------------------------------------------

local READY_WAIT_S = 8
local lastE2Request = -math.huge

-- Wiremod sends its function list when the E2 editor first opens; ask for it now if it
-- hasn't come. Wiremod ignores a repeat within 60 s, so ask at most once a minute.
local function e2Ready(cb)
	if e2_function_data_received ~= true and RealTime() - lastE2Request > 60 then
		lastE2Request = RealTime()
		RunConsoleCommand("wire_expression2_sendfunctions")
	end
	CodingMate.WaitFor(function() return e2_function_data_received == true end, cb, READY_WAIT_S)
end

-- Starfall sends its docs when its editor first opens; ask for them now if they haven't come.
local function sfReady(cb)
	if not SF.Docs and SF.Editor and isfunction(SF.Editor.requestDocs) and not R.sfDocsRequested then
		R.sfDocsRequested = true
		pcall(SF.Editor.requestDocs)
	end
	CodingMate.WaitFor(function() return istable(SF.Docs) end, cb, READY_WAIT_S)
end

CodingMate.RegisterCommand("lookup", function(args, reply)
	local lang, query, limit = args.lang, args.query, args.limit
	if not isstring(query) or string.Trim(query) == "" then return reply(false, "Give a query: a function, event, hook or library name, or words from its description.") end
	local function answer(search, source, what)
		local ok, res = pcall(search, query, limit, source)
		if not ok then return reply(false, "CodingMate hit an error searching the " .. what .. ": " .. tostring(res)) end
		if #res.results == 0 then res.note = "Nothing matched. Try fewer or shorter words, or a related name." end
		if lang == "starfall" then res.realms = "Realm: server, client or shared (both). Code runs shared unless the file says --@server or --@client." end
		reply(true, res)
	end
	if lang == "e2" then
		if not (wire_expression2_funcs and E2Lib) then return reply(false, "Expression 2 (Wiremod) isn't installed here.") end
		e2Ready(function(ready)
			if not ready then return reply(false, "Wiremod hasn't sent its function list yet. Try again in a few seconds.") end
			answer(R.SearchE2, R.E2Source(), "E2 functions")
		end)
	elseif lang == "starfall" then
		if not SF then return reply(false, "StarfallEx isn't installed here.") end
		sfReady(function(ready)
			if not ready then
				R.sfDocsRequested = nil
				return reply(false, "Starfall hasn't sent its documentation yet. Try again in a few seconds.")
			end
			answer(R.SearchSF, SF.Docs, "Starfall docs")
		end)
	else
		reply(false, 'Unknown language: ' .. tostring(lang) .. ' (use "e2" or "starfall").')
	end
end)
