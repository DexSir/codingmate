-- Adapter for StarfallEx's editor (frame: SF.Editor.editor, one content panel per tab).
-- Tabs made with the "wire" text editor can be typed into; "monaco" tabs (a web page)
-- get the code pasted in at once.
CodingMate = CodingMate or {}
CodingMate.Editors = CodingMate.Editors or {}

local SFA = {}
CodingMate.Editors.starfall = SFA

local WIRE_CONTROL = "TabHandler_wire"

local function frame()
	if not (SF and SF.Editor and SF.Editor.initialized) then return nil end
	local f = SF.Editor.editor
	if f and IsValid(f) then return f end
	return nil
end

local function isEditorPanel(panel)
	if not IsValid(panel) or not panel.GetTabHandler then return false end
	local th = panel:GetTabHandler()
	return th ~= nil and th.IsEditor == true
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

-- The active tab's panel, without the frame's habit of creating a tab when there is none.
local function activePanel()
	local f = frame()
	if not f then return nil end
	local tab = f.C.TabHolder:GetActiveTab()
	return tab and tab:GetPanel() or nil
end

function SFA.IsAvailable()
	return SF ~= nil and SF.Editor ~= nil and isfunction(SF.Editor.open) and isfunction(SF.CompileString)
end

function SFA.IsOpen()
	local f = frame()
	return f ~= nil and f:IsVisible()
end

function SFA.TabCount()
	local n = 0
	for _, it in ipairs(items()) do
		if isEditorPanel(it.Panel) then n = n + 1 end
	end
	return n
end

function SFA.Open()
	if not SFA.IsOpen() then SF.Editor.open() end -- open() toggles, so only call it when closed
end

function SFA.NewTab(name)
	SFA.Open()
	local f = frame()
	f:OpenCode(nil, "", nil, true)
	local panel = activePanel()
	if name and name ~= "" then
		panel.CodingMateName = name
		f:UpdateTabText(itemFor(panel).Tab, name)
	end
	return panel
end

function SFA.ListTabs()
	local out = {}
	local active = activePanel()
	for _, it in ipairs(items()) do
		if isEditorPanel(it.Panel) then
			out[#out + 1] = { panel = it.Panel, title = SFA.Title(it.Panel), active = it.Panel == active }
		end
	end
	return out
end

function SFA.ActiveTab()
	local p = activePanel()
	if p and isEditorPanel(p) then return p end
	return nil
end

function SFA.Activate(panel)
	SFA.Open()
	local it = itemFor(panel)
	if it then frame():SetActiveTab(it.Tab) end
end

function SFA.Title(panel)
	local it = itemFor(panel)
	if not it then return "" end
	return (string.gsub(it.Tab:GetText(), " %*$", "")) -- drop the "unsaved" star
end

function SFA.GetCode(panel)
	return panel:GetCode() or ""
end

--- After Claude wrote into a tab: refresh its title (--@name) and the validator bar.
function SFA.AfterWrite(panel)
	local f = frame()
	local it = itemFor(panel)
	if not f or not it then return end
	f:UpdateTabText(it.Tab)
	local t = SFA.Title(panel)
	if panel.CodingMateName and (t == "Generic" or t == "") then f:UpdateTabText(it.Tab, panel.CodingMateName) end
	if activePanel() == panel then f:Validate() end
end

function SFA.Validate(code)
	local ok, err = pcall(function() SF.PreprocessData("Validation", code):Preprocess() end)
	if ok then err = SF.CompileString(code, "Validation", false) end
	if not isstring(err) then
		if ok then return { ok = true, errors = {} } end
		err = tostring(err)
	end
	local line, message = string.match(err, ":(%d+)[,:] (.+)$")
	return { ok = false, errors = { { message = message or err, line = tonumber(line) } } }
end

function SFA.MakeCtrl(panel)
	local ctrl = { CanType = panel:GetTabHandler().ControlName == WIRE_CONTROL }
	function ctrl:IsValid() return IsValid(panel) and itemFor(panel) ~= nil end
	function ctrl:IsUsable()
		local f = frame()
		return f ~= nil and f:IsVisible() and IsValid(panel) and activePanel() == panel
	end
	function ctrl:GetText() return panel:GetCode() or "" end
	function ctrl:SetText(s) panel:SetCode(s) end
	function ctrl:InsertAt(line, col, text)
		panel:SetCaret({ line, col }, false)
		panel:SetSelection(text)
	end
	function ctrl:RemoveRange(l1, c1, l2, c2)
		panel:SetCaret({ l1, c1 }, false)
		panel:SetCaret({ l2, c2 }, true)
		panel:SetSelection("")
	end
	function ctrl:UndoMark()
		return { count = #panel.Undo, text = panel:GetCode(), caret = panel:CopyPosition(panel.Caret) }
	end
	-- Replace every undo step since the mark with one step that restores the whole tab.
	function ctrl:UndoCollapse(mark)
		if #panel.Undo <= mark.count then return end
		for i = #panel.Undo, mark.count + 1, -1 do panel.Undo[i] = nil end
		local last = #panel.Rows
		panel.Undo[#panel.Undo + 1] = {
			{ { 1, 1 }, { last, #panel:GetRowText(last) + 1 } },
			mark.text,
			mark.caret,
			panel:CopyPosition(panel.Caret),
		}
		panel.Redo = {}
	end
	function ctrl:GetFrame() return frame() end
	return ctrl
end
