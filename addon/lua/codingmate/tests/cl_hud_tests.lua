-- Self-tests for the on-screen note. Run: CodingMate.SelfTest("hud")
return {
	["the note is one small line"] = function(T)
		-- Spec 2.8: "a small, unobtrusive in-game line".
		local w, h = CodingMate.HudBoxSize(12)
		T.ok(h <= 26, "at most 26 px tall, got " .. h)
		T.ok(w <= 300, "at most 300 px wide, got " .. w)
	end,

	["the note text"] = function(T)
		T.eq(CodingMate.HudText(1), "CodingMate: 1 new error — tell your AI")
		T.eq(CodingMate.HudText(3), "CodingMate: 3 new errors — tell your AI")
	end,
}
