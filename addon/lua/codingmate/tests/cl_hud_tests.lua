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

	["the note goes away a few seconds after a new error"] = function(T)
		local note = CodingMate.NewHudNote()
		T.eq(note.Alpha(1, 100), 1, "shown at once")
		T.eq(note.Alpha(1, 105.9), 1, "still there after almost 6 seconds")
		local fading = note.Alpha(1, 106.25)
		T.ok(fading > 0 and fading < 1, "fading out, got " .. fading)
		T.eq(note.Alpha(1, 106.6), 0, "gone")
		T.eq(note.Alpha(1, 900), 0, "stays gone while the error is still unread")
	end,

	["another new error shows the note again"] = function(T)
		local note = CodingMate.NewHudNote()
		note.Alpha(1, 100)
		T.eq(note.Alpha(1, 200), 0, "gone before the second error")
		T.eq(note.Alpha(2, 201), 1, "back for the second error")
		T.eq(note.Alpha(2, 210), 0, "and gone again")
	end,

	["the note goes away at once when the AI reads the log"] = function(T)
		local note = CodingMate.NewHudNote()
		T.eq(note.Alpha(0, 99), 0, "nothing to show yet")
		note.Alpha(3, 100)
		T.eq(note.Alpha(0, 101), 0, "read")
		T.eq(note.Alpha(1, 102), 1, "the first error after that shows it again")
	end,

	["the same error over and over doesn't keep the note up"] = function(T)
		local log, note = CodingMate.LogClass.New(), CodingMate.NewHudNote()
		local last
		for i = 0, 100 do
			log.Add({ kind = "e2", source = "runtime", chip = 5, message = "Perpetual error" })
			last = note.Alpha(log.UnreadErrors(), 100 + i * 0.1)
		end
		T.eq(last, 0, "gone after 10 seconds of the same error")
	end,
}
