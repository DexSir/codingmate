-- Editor commands, the same for every language adapter in CodingMate.Editors:
-- open_editor, write_code, list_tabs, read_code, apply_edit.
CodingMate = CodingMate or {}
local Tabs, Typer = CodingMate.Tabs, CodingMate.Typer

local MISSING = {
	e2 = "Expression 2 (Wiremod) isn't installed here.",
	starfall = "StarfallEx isn't installed here.",
}

local function editorFor(lang)
	local ed = CodingMate.Editors[lang]
	if not ed then return nil, "Unknown language: " .. tostring(lang) .. ' (use "e2" or "starfall").' end
	if not ed.IsAvailable() then return nil, MISSING[lang] end
	return ed
end

local function belongsTo(ed, panel)
	for _, t in ipairs(ed.ListTabs()) do
		if t.panel == panel then return true end
	end
	return false
end

--- The panel for `tab` (an id) in this editor, or its active tab when tab is nil.
local function panelFor(ed, tab)
	if tab == nil then
		local p = ed.IsOpen() and ed.ActiveTab() or nil
		if not p then return nil, "The editor isn't open, so there's no active tab. Give a tab id from list_tabs." end
		return p
	end
	local p = Tabs.Panel(tab)
	if not p or not belongsTo(ed, p) then
		return nil, "No tab with id " .. tostring(tab) .. " (it may have been closed). Use list_tabs."
	end
	return p
end

CodingMate.Editing = CodingMate.Editing or {}
CodingMate.Editing.editorFor = editorFor
CodingMate.Editing.panelFor = panelFor

-- After typing: refresh the editor, compile-check, tell the log, reply.
-- It runs from the typer's callback, where an error would be swallowed and the command
-- never answered, so any error becomes the reply.
-- `expected` is the text the tab should hold now; keys pressed in the tab while typing
-- make it differ, and the reply says so.
local function finishWrite(lang, ed, panel, info, reply, expected)
	local ran, err = pcall(function()
		if ed.AfterWrite then pcall(ed.AfterWrite, panel) end
		local code = ed.GetCode(panel)
		local compile = ed.Validate(code)
		local title = ed.Title(panel)
		hook.Run("CodingMate_Compiled", lang, title, compile)
		local notes = info.notes or {}
		if expected and code ~= expected then
			notes[#notes + 1] = "The tab's text changed while typing (were keys pressed in it?), so it isn't exactly the code that was sent. read_code shows what's there now."
		end
		reply(true, {
			tab = Tabs.IdFor(panel, false),
			title = title,
			compile = compile,
			finishedEarly = info.finishedEarly,
			notes = notes,
		})
	end)
	if not ran then reply(false, "The code is in the tab, but CodingMate hit an error after typing: " .. tostring(err)) end
end
CodingMate.Editing.finishWrite = finishWrite

local function lines(code)
	return string.Explode("\n", code)
end

CodingMate.RegisterCommand("open_editor", function(args, reply)
	local ed, err = editorFor(args.lang)
	if not ed then return reply(false, err) end
	ed.Open()
	reply(true, { lang = args.lang, opened = true })
end)

CodingMate.RegisterCommand("write_code", function(args, reply)
	local ed, err = editorFor(args.lang)
	if not ed then return reply(false, err) end
	if not isstring(args.code) then return reply(false, "write_code needs code.") end
	local panel = ed.NewTab(args.name)
	Tabs.IdFor(panel, true)
	Typer.Start(ed.MakeCtrl(panel), { { at = 1, del = 1, ins = lines(args.code) } }, tonumber(args.durationMs) or 0,
		function(info, typeErr)
			if not info then return reply(false, typeErr) end
			finishWrite(args.lang, ed, panel, info, reply, args.code)
		end)
end)

CodingMate.RegisterCommand("list_tabs", function(args, reply)
	local ed, err = editorFor(args.lang)
	if not ed then return reply(false, err) end
	local out = {}
	for _, t in ipairs(ed.ListTabs()) do
		local id = Tabs.IdFor(t.panel, false)
		out[#out + 1] = { tab = id, title = t.title, active = t.active, ours = Tabs.IsOurs(id) }
	end
	reply(true, { tabs = out })
end)

CodingMate.RegisterCommand("read_code", function(args, reply)
	local ed, err = editorFor(args.lang)
	if not ed then return reply(false, err) end
	local panel, perr = panelFor(ed, args.tab)
	if not panel then return reply(false, perr) end
	reply(true, { tab = Tabs.IdFor(panel, false), title = ed.Title(panel), code = ed.GetCode(panel) })
end)

CodingMate.RegisterCommand("apply_edit", function(args, reply)
	local ed, err = editorFor(args.lang)
	if not ed then return reply(false, err) end
	if args.tab == nil then return reply(false, "apply_edit needs a tab id.") end
	local panel, perr = panelFor(ed, args.tab)
	if not panel then return reply(false, perr) end
	local current = ed.GetCode(panel)
	if current ~= args.base then return reply(true, { conflict = true, code = current }) end
	ed.Activate(panel)
	local ops = istable(args.ops) and args.ops or {}
	local expected = Typer.ApplyToText(current, ops)
	Typer.Start(ed.MakeCtrl(panel), ops, tonumber(args.durationMs) or 0,
		function(info, typeErr)
			if not info then return reply(false, typeErr) end
			finishWrite(args.lang, ed, panel, info, reply, expected)
		end)
end)
