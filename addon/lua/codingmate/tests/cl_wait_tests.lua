-- Self-tests for waiting until an editor can compile-check. Run: CodingMate.SelfTest("wait")
-- A hand-driven clock and timer queue stand in for real time.
local function fakeTime()
	local t = { now = 0, queue = {} }
	t.clock = function() return t.now end
	t.schedule = function(delay, fn) t.queue[#t.queue + 1] = { at = t.now + delay, fn = fn } end
	t.step = function() -- run the next queued poll at its time
		local job = table.remove(t.queue, 1)
		if not job then return false end
		t.now = job.at
		job.fn()
		return true
	end
	return t
end

-- Runs fn with Wiremod's "function list received" flag set to `value`, then restores it.
local function withE2Data(value, fn)
	local saved = e2_function_data_received
	e2_function_data_received = value
	local ok, err = pcall(fn)
	e2_function_data_received = saved
	if not ok then error(err, 0) end
end

return {
	["WaitFor calls back at once when the check already passes"] = function(T)
		local time, got = fakeTime(), nil
		CodingMate.WaitFor(function() return true end, function(ready) got = ready end, 8, time.schedule, time.clock)
		T.eq(got, true)
		T.eq(#time.queue, 0, "no polling")
	end,

	["WaitFor calls back when the check passes, not before"] = function(T)
		local time, ready, calls, got = fakeTime(), false, 0, nil
		CodingMate.WaitFor(function() return ready end, function(r) calls = calls + 1 got = r end, 8, time.schedule, time.clock)
		T.eq(calls, 0, "not before")
		time.step()
		T.eq(calls, 0, "still waiting")
		ready = true
		time.step()
		T.eq(calls, 1)
		T.eq(got, true)
		T.eq(#time.queue, 0, "stops polling")
	end,

	["WaitFor gives up after the timeout and says so"] = function(T)
		local time, calls, got = fakeTime(), 0, nil
		CodingMate.WaitFor(function() return false end, function(r) calls = calls + 1 got = r end, 2, time.schedule, time.clock)
		for _ = 1, 100 do if not time.step() then break end end
		T.eq(calls, 1, "called back once")
		T.eq(got, false, "not ready")
		T.ok(time.now >= 2 and time.now < 3, "about at the timeout: " .. time.now)
	end,

	["E2 waits for the server's function list before compile-checking"] = function(T)
		local time, got = fakeTime(), nil
		withE2Data(nil, function()
			CodingMate.Editors.e2.WhenReady(function(ready) got = ready end, time.schedule, time.clock)
			T.eq(got, nil, "not while the list is still loading")
			e2_function_data_received = true
			time.step()
		end)
		T.eq(got, true)
	end,

	["E2 compile-checks at once when the function list is there"] = function(T)
		local time, got = fakeTime(), nil
		withE2Data(true, function()
			CodingMate.Editors.e2.WhenReady(function(ready) got = ready end, time.schedule, time.clock)
		end)
		T.eq(got, true)
	end,

	["After runs a job once its time has come, by the real clock"] = function(T)
		local runs = 0
		local t0 = SysTime()
		CodingMate.After(5, function() runs = runs + 1 end)
		CodingMate.RunDue(t0 + 1)
		T.eq(runs, 0, "not early")
		CodingMate.RunDue(t0 + 6)
		T.eq(runs, 1)
		CodingMate.RunDue(t0 + 7)
		T.eq(runs, 1, "only once")
	end,

	["a write E2 can't check yet says so instead of reporting a compile error"] = function(T)
		local fired = false
		hook.Add("CodingMate_Compiled", "CodingMate_TestPending", function() fired = true end)
		local ed = {
			GetCode = function() return "x" end,
			Validate = function() error("must not compile-check") end,
			Title = function() return "T" end,
			WhenReady = function(cb) cb(false) end,
		}
		local got
		local ok, err = pcall(CodingMate.Editing.finishWrite, "e2", ed, {}, { notes = {} }, function(okR, res) got = { ok = okR, res = res } end, "x")
		hook.Remove("CodingMate_Compiled", "CodingMate_TestPending")
		T.ok(ok, tostring(err))
		T.eq(got and got.ok, true, "the write itself worked")
		local compile = got and got.res and got.res.compile or {}
		T.eq(compile.pending, true, "compile check pending: " .. util.TableToJSON(compile))
		T.ok(string.find(tostring(compile.message), "function list", 1, true) ~= nil, tostring(compile.message))
		T.eq(fired, false, "nothing logged as a compile error")
	end,
}
