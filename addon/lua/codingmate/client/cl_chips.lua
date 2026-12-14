-- The player's own placed chips: list them, and load an editor tab's code onto one.
-- CodingMate never spawns chips; the server still checks every upload with prop protection.
CodingMate = CodingMate or {}
CodingMate.Chips = CodingMate.Chips or {}
local Chips = CodingMate.Chips
local Tabs = CodingMate.Tabs

local KIND_BY_CLASS = { gmod_wire_expression2 = "e2", starfall_processor = "starfall" }
local LABEL = { e2 = "E2", starfall = "Starfall" }

function Chips.Kind(ent)
	return IsValid(ent) and KIND_BY_CLASS[ent:GetClass()] or nil
end

function Chips.IsMine(ent)
	local me = LocalPlayer()
	if ent.CPPIGetOwner then return ent:CPPIGetOwner() == me end -- prop protection is the authority when present
	local kind = Chips.Kind(ent)
	if kind == "e2" then return ent.GetInstancePlayer ~= nil and ent:GetInstancePlayer() == me end
	if kind == "starfall" then return ent.owner == me end
	return false
end

function Chips.Name(ent)
	if Chips.Kind(ent) == "e2" then
		local n = ent.GetInstanceName and ent:GetInstanceName() or ""
		return n ~= "" and n or "(no name)"
	end
	return ent.name or (ent.sfdata and ent.sfdata.mainfile) or "(no name)"
end

-- Best effort from what the client sees: E2 turns its chip red on an error, Starfall marks
-- client-side errors on the entity. The log (get_logs) has the details.
function Chips.IsErroring(ent)
	if Chips.Kind(ent) == "e2" then
		local c = ent:GetColor()
		return c.r == 255 and c.g == 0 and c.b == 0
	end
	return ent.error ~= nil
end

local function aimedEnt()
	local tr = LocalPlayer():GetEyeTrace()
	return tr and tr.Entity or NULL
end

function Chips.List()
	local aimed = aimedEnt()
	local out = {}
	for class, kind in pairs(KIND_BY_CLASS) do
		for _, ent in ipairs(ents.FindByClass(class)) do
			if Chips.IsMine(ent) then
				out[#out + 1] = { id = ent:EntIndex(), kind = kind, name = Chips.Name(ent), erroring = Chips.IsErroring(ent), aimed = ent == aimed }
			end
		end
	end
	table.sort(out, function(a, b) return a.id < b.id end)
	return out
end

-- Which editor a tab belongs to.
local function langOfPanel(panel)
	for lang, ed in pairs(CodingMate.Editors) do
		if ed.IsAvailable() then
			for _, t in ipairs(ed.ListTabs()) do
				if t.panel == panel then return lang, ed end
			end
		end
	end
	return nil
end

local function resolveChip(chip)
	if chip == nil or chip == "aim" then
		local ent = aimedEnt()
		if not Chips.Kind(ent) then return nil, "No chip under your crosshair." end
		if not Chips.IsMine(ent) then return nil, "Chip " .. ent:EntIndex() .. " isn't yours." end
		return ent
	end
	local id = tonumber(chip)
	local ent = id and Entity(id) or NULL
	if not Chips.Kind(ent) then return nil, "Chip " .. tostring(chip) .. " doesn't exist." end
	if not Chips.IsMine(ent) then return nil, "Chip " .. id .. " isn't yours." end
	return ent
end

local function resolveTab(tab, kind, id)
	if tab == nil then
		local ed = CodingMate.Editors[kind]
		local panel = ed and ed.IsAvailable() and ed.IsOpen() and ed.ActiveTab() or nil
		if not panel then return nil, "No " .. LABEL[kind] .. " tab is open to load from." end
		return panel, ed
	end
	local panel = Tabs.Panel(tab)
	local lang, ed = nil, nil
	if panel then lang, ed = langOfPanel(panel) end
	if not lang then return nil, "No tab with id " .. tostring(tab) .. " (it may have been closed). Use list_tabs." end
	if lang ~= kind then
		return nil, "Tab " .. tab .. " is " .. LABEL[lang] .. " code but chip " .. id .. " is " .. LABEL[kind] .. "."
	end
	return panel, ed
end

-- E2's upload records the editor's *active* tab's file on the chip. It can't be given the
-- uploaded tab's path directly (Wiremod would then re-read the code from that file), so the
-- editor reports that path for the length of the call.
local function e2Upload(id, code, tabPath)
	local f = wire_expression2_editor
	if not (IsValid(f) and tabPath) then return WireLib.Expression2Upload(id, code) end
	local own = rawget(f:GetTable(), "GetChosenFile")
	f.GetChosenFile = function() return tabPath end
	local ok, err = pcall(WireLib.Expression2Upload, id, code)
	f.GetChosenFile = own
	if not ok then error(err, 0) end
end

--- Loads code onto a chip. Returns true, or false and why not.
function Chips.Upload(ent, kind, code, tabPath)
	if kind == "e2" then
		e2Upload(ent:EntIndex(), code, tabPath)
		return true
	end
	local sfdata = ent.sfdata
	if not (sfdata and sfdata.mainfile and sfdata.files) then
		return false, "Chip " .. ent:EntIndex() .. " has no code on your side yet. Upload to it once with the Starfall tool, then try again."
	end
	-- Starfall's server silently ignores code pushed by anyone but the chip's last uploader.
	local owner = sfdata.owner
	if owner ~= nil and owner ~= LocalPlayer() then
		local who = (IsValid(owner) and owner:IsPlayer()) and owner:Nick() or "someone else"
		return false, "Chip " .. ent:EntIndex() .. "'s code was last uploaded by " .. who
			.. ", so Starfall only takes new code from them. Upload to it once yourself with the Starfall tool, then try again."
	end
	local files = table.Copy(sfdata.files) -- keep the chip's included files, swap in the main one
	files[sfdata.mainfile] = code
	SF.PushStarfall(ent, { files = files, mainfile = sfdata.mainfile })
	return true
end

CodingMate.RegisterCommand("list_chips", function(args, reply)
	reply(true, { chips = Chips.List() })
end)

CodingMate.RegisterCommand("update_chip", function(args, reply)
	local ent, err = resolveChip(args.chip)
	if not ent then return reply(false, err) end
	local kind, id = Chips.Kind(ent), ent:EntIndex()
	local panel, ed = resolveTab(args.tab, kind, id)
	if not panel then return reply(false, ed) end

	local code = ed.GetCode(panel)
	local tabId = Tabs.IdFor(panel, false)
	local compile = ed.Validate(code)
	if not compile.ok then
		local e = compile.errors[1] or {}
		return reply(false, "Tab " .. tabId .. " doesn't compile, so chip " .. id .. " wasn't updated: "
			.. (e.line and ("line " .. e.line .. ": ") or "") .. tostring(e.message))
	end
	local ok, uerr = Chips.Upload(ent, kind, code, ed.FilePath and ed.FilePath(panel) or nil)
	if not ok then return reply(false, uerr) end
	reply(true, { chip = id, kind = kind, name = Chips.Name(ent), uploaded = true })
end)
