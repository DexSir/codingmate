-- Adapter for Wiremod's Expression 2 editor (frame: global wire_expression2_editor,
-- one Expression2Editor text panel per tab).
CodingMate = CodingMate or {}
CodingMate.Editors = CodingMate.Editors or {}

local E2 = {}
CodingMate.Editors.e2 = E2

local function frame()
	local f = wire_expression2_editor
	if f and IsValid(f) then return f end
	return nil
end

local function items()
	local f = frame()
	return f and f.C and f.C.TabHolder and f.C.TabHolder.Items or {}
end

local function itemFor(panel)
	for _, it in ipairs(items()) do
		if it.Panel == panel then return it end
	end
	return nil
end

-- The E2 editor always keeps an empty last row; it isn't part of the code.
local function logicalText(panel)
	local rows = panel.Rows
	local n = #rows
	if n > 1 and rows[n] == "" then n = n - 1 end
	return (string.gsub(table.concat(rows, "\n", 1, n), "\r", ""))
end

function E2.IsAvailable()
	return E2Lib ~= nil and isfunction(openE2Editor)
end

function E2.IsOpen()
	local f = frame()
	return f ~= nil and f:IsVisible()
end

function E2.TabCount()
	local f = frame()
	return f and f:GetNumTabs() or 0
end

function E2.Open()
	if not E2.IsOpen() then openE2Editor() end
end

function E2.NewTab(name)
	E2.Open()
	local f = frame()
	f:NewTab()
	local panel = f:GetCurrentEditor()
	panel:SetText("") -- NewTab fills in the E2 template; Claude types into an empty tab
	if name and name ~= "" then f:GetActiveTab():SetText(name) end
	return panel
end

function E2.ListTabs()
	local out = {}
	local f = frame()
	local active = f and f:GetActiveTab()
	for _, it in ipairs(items()) do
		out[#out + 1] = { panel = it.Panel, title = it.Tab:GetText(), active = it.Tab == active }
	end
	return out
end

function E2.ActiveTab()
	local f = frame()
	if not f or not f:GetActiveTab() then return nil end
	return f:GetCurrentEditor()
end

function E2.Activate(panel)
	E2.Open()
	local it = itemFor(panel)
	if it then frame():SetActiveTab(it.Tab) end
end

--- The file the tab was opened from or saved to ("" or nil for a new tab).
function E2.FilePath(panel)
	return panel.chosenfile
end

function E2.Title(panel)
	local it = itemFor(panel)
	return it and it.Tab:GetText() or ""
end

function E2.GetCode(panel)
	return logicalText(panel)
end

--- After Claude wrote into a tab: refresh its title (@name) and the editor's own validator bar.
function E2.AfterWrite(panel)
	local f = frame()
	if f and f:GetCurrentEditor() == panel then
		f:UpdateActiveTabTitle()
		f:Validate()
	end
end

-- On a server, Wiremod asks for its function list only when the editor first opens, and
-- until it arrives every compile check fails with "Loading extensions...". Wait for it,
-- within the 10 s the MCP server allows a command beyond its typing time.
local READY_WAIT_S = 8

--- Calls cb(true) once the editor can compile-check, or cb(false) if the function list
--- hasn't arrived in time (Validate then says it's still loading).
function E2.WhenReady(cb, schedule, clock)
	CodingMate.WaitFor(function() return e2_function_data_received == true end, cb, READY_WAIT_S, schedule, clock)
end

function E2.Validate(code)
	local errors = E2Lib.Validate(code)
	if not errors then return { ok = true, errors = {} } end
	local out = {}
	for _, e in ipairs(errors) do
		local trace = istable(e) and e.trace or nil
		out[#out + 1] = {
			message = tostring(istable(e) and e.message or e),
			line = trace and trace.start_line or nil,
			col = trace and trace.start_col or nil,
		}
	end
	return { ok = false, errors = out }
end

function E2.MakeCtrl(panel)
	local ctrl = { CanType = true }
	function ctrl:IsValid() return IsValid(panel) and itemFor(panel) ~= nil end
	function ctrl:IsUsable()
		local f = frame()
		return f ~= nil and f:IsVisible() and IsValid(panel) and f:GetCurrentEditor() == panel
	end
	function ctrl:GetText() return logicalText(panel) end
	function ctrl:SetText(s) panel:SetText(s) end
	function ctrl:InsertAt(line, col, text)
		-- An empty tab is a single row with no padding row under it. Add one first, or text
		-- ending in "\n" pasted in at once would lose its last line break (see logicalText).
		if #panel.Rows == 1 and panel.Rows[1] == "" then
			panel.Rows[2] = ""
			panel.PaintRows = {}
		end
		panel:SetCaret({ line, col }, false)
		panel:SetSelection(text)
	end
	function ctrl:RemoveRange(l1, c1, l2, c2)
		panel:SetCaret({ l1, c1 }, false)
		panel:SetCaret({ l2, c2 }, true)
		panel:SetSelection("")
	end
	function ctrl:UndoMark()
		return { count = #panel.Undo, text = panel:GetValue(), caret = panel:CopyPosition(panel.Caret) }
	end
	-- Replace every undo step since the mark with one step that restores the whole tab.
	function ctrl:UndoCollapse(mark)
		if #panel.Undo <= mark.count then return end
		for i = #panel.Undo, mark.count + 1, -1 do panel.Undo[i] = nil end
		local rows = panel.Rows
		panel.Undo[#panel.Undo + 1] = {
			{ { 1, 1 }, { #rows, #rows[#rows] + 1 } },
			mark.text,
			mark.caret,
			panel:CopyPosition(panel.Caret),
		}
		panel.Redo = {}
	end
	function ctrl:GetFrame() return frame() end
	return ctrl
end
