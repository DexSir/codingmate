-- Stable ids ("t1", "t2", ...) for editor tabs, tied to each tab's text panel.
CodingMate = CodingMate or {}
CodingMate.Tabs = CodingMate.Tabs or {}
local Tabs = CodingMate.Tabs

Tabs.byPanel = Tabs.byPanel or setmetatable({}, { __mode = "k" }) -- panel -> { id, ours }
Tabs.byId = Tabs.byId or setmetatable({}, { __mode = "v" })       -- id -> panel
Tabs.counterPath = Tabs.counterPath or "codingmate/tab_counter.txt"

--- Continue numbering from the last id handed out, which is saved in DATA: a map change
--- or restart starts the Lua state over, and an old id must never point at another tab.
function Tabs.Init(path)
	Tabs.counterPath = path or Tabs.counterPath
	file.CreateDir(string.GetPathFromFilename(Tabs.counterPath))
	Tabs.nextId = (tonumber(file.Read(Tabs.counterPath, "DATA") or "") or 0) + 1
end
if not Tabs.nextId then Tabs.Init() end

--- The id for a tab's panel; `ours` marks tabs Claude created (it sticks once set).
function Tabs.IdFor(panel, ours)
	local entry = Tabs.byPanel[panel]
	if not entry then
		entry = { id = "t" .. Tabs.nextId, ours = ours and true or false }
		file.Write(Tabs.counterPath, tostring(Tabs.nextId))
		Tabs.nextId = Tabs.nextId + 1
		Tabs.byPanel[panel] = entry
		Tabs.byId[entry.id] = panel
	elseif ours then
		entry.ours = true
	end
	return entry.id
end

--- The panel for an id, or nil if it's unknown or the tab is gone.
function Tabs.Panel(id)
	local panel = Tabs.byId[id]
	if panel and IsValid(panel) then return panel end
	return nil
end

function Tabs.IsOurs(id)
	local panel = Tabs.byId[id]
	local entry = panel and Tabs.byPanel[panel]
	return entry ~= nil and entry.ours
end
