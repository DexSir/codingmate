-- In-game self-test runner (client). CodingMate.SelfTest(filter) runs the test files
-- codingmate/tests/cl_*.lua whose file name contains `filter`. Each test file returns
-- { ["name"] = function(T) ... end }. (It works in the server realm too, should a server part
-- with tests sv_*.lua come back; CodingMate has none now.)
CodingMate = CodingMate or {}

local function deepEq(a, b)
	if a == b then return true end
	if type(a) ~= "table" or type(b) ~= "table" then return false end
	for k, v in pairs(a) do if not deepEq(v, b[k]) then return false end end
	for k in pairs(b) do if a[k] == nil then return false end end
	return true
end

local function show(v)
	if type(v) == "table" then return util.TableToJSON(v) or tostring(v) end
	if type(v) == "string" then return string.format("%q", v) end
	return tostring(v)
end

function CodingMate.SelfTest(filter)
	local res = { passed = 0, failed = 0, failures = {} }
	-- "LUA" only lists files known when the map loaded; "lsv" also lists newer ones in singleplayer.
	local seen, files = {}, {}
	local pattern = SERVER and "codingmate/tests/sv_*.lua" or "codingmate/tests/cl_*.lua"
	for _, where in ipairs(SERVER and { "LUA" } or { "LUA", "lsv" }) do
		for _, f in ipairs(file.Find(pattern, where)) do
			if not seen[f] then seen[f] = true files[#files + 1] = f end
		end
	end
	table.sort(files)
	for _, f in ipairs(files) do
		if not filter or string.find(f, filter, 1, true) then
			local loaded, tests = pcall(include, "codingmate/tests/" .. f)
			if not loaded or type(tests) ~= "table" then
				res.failed = res.failed + 1
				res.failures[#res.failures + 1] = f .. ": failed to load: " .. tostring(tests)
			else
				for name, fn in SortedPairs(tests) do
					local problems = {}
					local T = {
						eq = function(actual, expected, msg)
							if not deepEq(actual, expected) then
								problems[#problems + 1] = (msg and msg .. ": " or "") .. "expected " .. show(expected) .. ", got " .. show(actual)
							end
						end,
						ok = function(cond, msg)
							if not cond then problems[#problems + 1] = msg or "assertion failed" end
						end,
					}
					local ran, err = xpcall(fn, debug.traceback, T)
					if not ran then problems[#problems + 1] = "error: " .. tostring(err) end
					if #problems == 0 then
						res.passed = res.passed + 1
					else
						res.failed = res.failed + 1
						res.failures[#res.failures + 1] = f .. " :: " .. name .. " :: " .. table.concat(problems, " | ")
					end
				end
			end
		end
	end
	return res
end
