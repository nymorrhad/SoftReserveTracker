--[[--------------------------------------------------------------------------
    Soft Reserve Tracker -- soft reserve list storage

    Owns the reserve list: import parsing, lookup by item ID or item name, and
    the "(x2)" duplicate formatting.

    Ported from the WeakAura's FormatSR (main/init + main/trigger) and from the
    Save/Clear handlers of the import sub-panel (visual_buttons/List/actions).

    The list lives in SoftReserveTrackerDB now, so it survives /reload and
    relog. In the WeakAura it was _G.WA_Global_SR_LIST and was lost every time.
----------------------------------------------------------------------------]]

local SRT = SoftReserveTracker
local Data = {}
SRT.Data = Data

--- The stored list. Declared before its first use: a local declared further
--- down the file would be invisible to the functions above it.
local function list()
	return SRT.db and SRT.db.list
end

-- ---------------------------------------------------------------------------
-- Class colours
-- ---------------------------------------------------------------------------

local classMisses = {}   -- names the roster could not resolve, so it is only tried once

--- "Death Knight" -> "DEATHKNIGHT", the token RAID_CLASS_COLORS is keyed by.
local function ClassToken(class)
	if not class or class == "" then return nil end
	return string.upper((string.gsub(class, "[^%a]", "")))
end
Data.ClassToken = ClassToken

--- Look a name up in the current group, so the simple import format and any
--- name the sheet did not carry a class for still colour correctly.
local function ClassFromGroup(name)
	local lower = string.lower(name)

	local function check(unit)
		local unitName = UnitName(unit)
		if unitName and string.lower(unitName) == lower then
			return select(2, UnitClass(unit))
		end
	end

	local found = check("player")
	if found then return found end

	local raidCount = GetNumRaidMembers and GetNumRaidMembers() or 0
	if raidCount > 0 then
		for i = 1, raidCount do
			found = check("raid" .. i)
			if found then return found end
		end
		return nil
	end

	local partyCount = GetNumPartyMembers and GetNumPartyMembers() or 0
	for i = 1, partyCount do
		found = check("party" .. i)
		if found then return found end
	end

	return nil
end

--- The stored class for a player, resolving from the group and remembering it
--- when the imported sheet did not supply one.
function Data:GetClass(name)
	if not name or name == "" then return nil end

	local l = list()
	if not l then return nil end

	local class = l.classes[name]
	if class then return class end
	if classMisses[name] then return nil end

	class = ClassToken(ClassFromGroup(name))
	if class then
		l.classes[name] = class
		return class
	end

	classMisses[name] = true
	return nil
end

--- Wrap a player name in its class colour. Uncoloured names come back
--- unchanged, so this is safe to call on anything.
function Data:ColorName(name)
	local class = self:GetClass(name)
	local colour = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
	if not colour then return name end

	-- Floored explicitly: %x on a float truncates silently in Lua 5.1, but
	-- there is no reason to depend on that.
	return string.format("|cff%02x%02x%02x%s|r",
		math.floor(colour.r * 255),
		math.floor(colour.g * 255),
		math.floor(colour.b * 255),
		name)
end

-- A name that could not be resolved before may be resolvable once the roster
-- changes, so the miss cache is dropped whenever the group does.
SRT:OnLoad(function()
	local function clear() wipe(classMisses) end
	SRT:RegisterEvent("RAID_ROSTER_UPDATE", clear)
	SRT:RegisterEvent("PARTY_MEMBERS_CHANGED", clear)
end)

-- ---------------------------------------------------------------------------
-- Formatting
-- ---------------------------------------------------------------------------

--- "Alpha, Beta (x2)" -- a player listed twice reserved the item twice.
--- Insertion order is preserved; this is the WeakAura's FormatSR verbatim.
---
--- `coloured` adds class colours, and is for the UI only: chat announcements
--- stay plain so the text is readable for everyone, addon or not.
function Data:Format(players, coloured)
	if not players then return "" end

	local count, order = {}, {}
	for _, name in ipairs(players) do
		if not count[name] then
			table.insert(order, name)
			count[name] = 0
		end
		count[name] = count[name] + 1
	end

	local formatted = {}
	for _, name in ipairs(order) do
		local shown = coloured and self:ColorName(name) or name
		if count[name] > 1 then
			table.insert(formatted, shown .. " (x" .. count[name] .. ")")
		else
			table.insert(formatted, shown)
		end
	end

	return table.concat(formatted, ", ")
end

-- ---------------------------------------------------------------------------
-- Lookup
-- ---------------------------------------------------------------------------

--- Players who reserved this item, by ID first and name second.
function Data:GetPlayers(itemID, itemName)
	local l = list()
	if not l then return nil end

	if itemID and l.byID[itemID] then
		return l.byID[itemID], itemID
	end

	if itemName then
		local id = l.nameID[string.lower(itemName)]
		if id and l.byID[id] then
			return l.byID[id], id
		end
	end

	return nil
end

--- Resolve an item link straight to its reservers.
--- Returns players, itemID, itemName.
function Data:GetPlayersForLink(link)
	if not link then return nil end
	local itemID = tonumber(string.match(link, "item:(%d+)"))
	local itemName = GetItemInfo(link)
	local players, id = self:GetPlayers(itemID, itemName)
	return players, id or itemID, itemName
end

function Data:GetName(itemID)
	local l = list()
	local name = l and l.names[itemID]
	if name then return name end
	return (GetItemInfo(itemID))
end

function Data:CountItems()
	local l = list()
	if not l then return 0 end
	local n = 0
	for _ in pairs(l.byID) do n = n + 1 end
	return n
end

function Data:IsEmpty()
	return self:CountItems() == 0
end

function Data:GetList()
	local l = list()
	return l and l.byID
end

-- ---------------------------------------------------------------------------
-- Import / export
-- ---------------------------------------------------------------------------

local function trim(s)
	return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

--- Split one CSV line into trimmed fields, honouring "quoted, fields" and the
--- doubled "" escape. Column positions have to survive a comma inside a note.
local function ParseCSVLine(line)
	local fields, pos, len = {}, 1, #line

	while pos <= len + 1 do
		local field

		if string.sub(line, pos, pos) == '"' then
			local buf = {}
			pos = pos + 1
			while pos <= len do
				local c = string.sub(line, pos, pos)
				if c == '"' then
					if string.sub(line, pos + 1, pos + 1) == '"' then
						table.insert(buf, '"')
						pos = pos + 2
					else
						pos = pos + 1
						break
					end
				else
					table.insert(buf, c)
					pos = pos + 1
				end
			end
			field = table.concat(buf)
			local nextComma = string.find(line, ",", pos, true)
			pos = nextComma and (nextComma + 1) or (len + 2)
		else
			local nextComma = string.find(line, ",", pos, true)
			if nextComma then
				field = string.sub(line, pos, nextComma - 1)
				pos = nextComma + 1
			else
				field = string.sub(line, pos)
				pos = len + 2
			end
		end

		table.insert(fields, trim(field))
	end

	return fields
end

--- "Item Name" -> "itemname", so header spelling and punctuation do not matter.
local function NormalizeKey(s)
	return string.lower((string.gsub(s, "[^%a%d]", "")))
end

-- Header labels accepted for the three columns that matter, best match first.
-- Everything else in the sheet -- From, Class, Spec, Note, Extra Reserves,
-- Date -- is deliberately ignored.
local COLUMN_ALIASES = {
	itemID      = { "itemid", "id" },
	itemName    = { "itemname", "item" },
	raider      = { "raidername", "raider", "playername", "player", "character" },
	raiderClass = { "raiderclass", "class" },
}

--- Map a header row to column indices, or nil if this is not a header.
--- Matching by name rather than position means the export can gain columns or
--- reorder them without breaking the import.
local function MapColumns(fields)
	local seen = {}
	for i, f in ipairs(fields) do
		local key = NormalizeKey(f)
		if key ~= "" and not seen[key] then seen[key] = i end
	end

	local map = {}
	for field, aliases in pairs(COLUMN_ALIASES) do
		for _, alias in ipairs(aliases) do
			if seen[alias] then
				map[field] = seen[alias]
				break
			end
		end
	end

	-- An item ID and a raider are the minimum needed to build a reserve.
	if map.itemID and map.raider then return map end
	return nil
end

--- A CSV whose header row was trimmed off looks enough like the simple format
--- to be parsed into nonsense, so it is worth recognising and refusing.
local function LooksLikeHeaderlessCSV(fields)
	if #fields < 8 then return false end
	for _, f in ipairs(fields) do
		if string.find(f, "^%d%d%d%d%-%d%d%-%d%d") then return true end
	end
	return false
end

--- One reserve per row. The same raider on several rows for one item is how
--- the sheet expresses a double reserve, and lands as "Name (x2)".
local function ParseCSV(lines, startIndex, map)
	local byID, nameID, names, classes = {}, {}, {}, {}
	local reserves, badLines = 0, 0

	for i = startIndex, #lines do
		if trim(lines[i]) ~= "" then
			local fields   = ParseCSVLine(lines[i])
			local id       = tonumber(fields[map.itemID] or "")
			local raider   = fields[map.raider]
			local itemName = map.itemName and fields[map.itemName]
			local class    = map.raiderClass and fields[map.raiderClass]

			if id and raider and raider ~= "" then
				if not byID[id] then byID[id] = {} end

				if itemName and itemName ~= "" then
					if not names[id] then names[id] = itemName end
					nameID[string.lower(itemName)] = id
				end

				if class and class ~= "" and not classes[raider] then
					classes[raider] = ClassToken(class)
				end

				table.insert(byID[id], raider)
				reserves = reserves + 1
			else
				badLines = badLines + 1
			end
		end
	end

	return byID, nameID, names, reserves, badLines, classes
end

--- The original format: "ItemName, ItemID, Player1, Player2, ..."
--- Repeating an item ID on a later line appends to that item's reservers, and
--- repeating a player on one line is how a double reserve is expressed.
local function ParseSimple(lines, startIndex)
	local byID, nameID, names = {}, {}, {}
	local reserves, badLines = 0, 0

	for i = startIndex, #lines do
		local line = lines[i]
		if trim(line) ~= "" then
			local nameStr, idStr, playersStr =
				string.match(line, "^%s*([^,]+)%s*,%s*(%d+)%s*[,:]?%s*(.+)")

			if nameStr and idStr and playersStr then
				local id = tonumber(idStr)
				local cleanName = string.lower(trim(nameStr))

				if not byID[id] then
					byID[id]  = {}
					names[id] = trim(nameStr)
				end
				nameID[cleanName] = id

				for player in string.gmatch(playersStr, "[^,%s]+") do
					table.insert(byID[id], player)
					reserves = reserves + 1
				end
			else
				badLines = badLines + 1
			end
		end
	end

	return byID, nameID, names, reserves, badLines
end

--- Import a reserve sheet in either supported format. The format is chosen by
--- looking at the first non-blank line: a recognisable CSV header selects the
--- CSV parser, anything else falls back to the simple format.
--- Returns itemCount, reserveCount, badLineCount, format.
--- format is "csv", "simple", "headerless" (refused) or nil (nothing to read).
function Data:Import(text)
	local l = list()
	if not text or not l then return 0, 0, 0, nil end

	local lines = {}
	for line in string.gmatch(text, "[^\r\n]+") do
		table.insert(lines, line)
	end

	local first
	for i = 1, #lines do
		if trim(lines[i]) ~= "" then first = i; break end
	end
	if not first then return 0, 0, 0, nil end

	local firstFields = ParseCSVLine(lines[first])
	local map = MapColumns(firstFields)

	local byID, nameID, names, reserves, badLines, classes, format

	if map then
		byID, nameID, names, reserves, badLines, classes = ParseCSV(lines, first + 1, map)
		format = "csv"
	elseif LooksLikeHeaderlessCSV(firstFields) then
		return 0, 0, #lines - first + 1, "headerless"
	else
		byID, nameID, names, reserves, badLines = ParseSimple(lines, first)
		format = "simple"
	end

	local itemCount = 0
	for _ in pairs(byID) do itemCount = itemCount + 1 end

	-- A paste that yielded nothing leaves the existing list alone; wiping a
	-- good list because of a bad paste is what the Clear button is for.
	if itemCount == 0 then
		return 0, 0, badLines, format
	end

	l.byID, l.nameID, l.names = byID, nameID, names

	-- Classes accumulate rather than reset: a sheet without a class column
	-- should not throw away colours an earlier import or the roster supplied.
	if classes then
		for name, class in pairs(classes) do
			if class then l.classes[name] = class end
		end
	end
	wipe(classMisses)

	SRT:SendMessage("SR_LIST_CHANGED")
	return itemCount, reserves, badLines, format
end

--- Render the current list back into the import format, so it can be copied
--- out and re-imported elsewhere. (New: the WeakAura had no way out.)
function Data:Export()
	local l = list()
	if not l then return "" end

	local ids = {}
	for id in pairs(l.byID) do table.insert(ids, id) end
	table.sort(ids)

	local lines = {}
	for _, id in ipairs(ids) do
		local name = l.names[id] or GetItemInfo(id) or ("Item " .. id)
		table.insert(lines, name .. ", " .. id .. ", " .. table.concat(l.byID[id], ", "))
	end

	return table.concat(lines, "\n")
end

--- Drop a player from an item's reserves entirely, after they have won it.
---
--- Winning takes them out of that item for good, however many reserves they
--- held: three reserves buy three rolls at one drop, not three drops. If the
--- same item comes off another boss it is contested by whoever has not won it
--- yet.
---
--- Returns the number of reserves removed.
function Data:ConsumeReserve(itemID, playerName)
	local l = list()
	if not l or not itemID or not playerName then return 0 end

	local players = l.byID[itemID]
	if not players then return 0 end

	local lower = string.lower(playerName)
	local removed = 0

	-- Backwards, so removing does not skip the element after each match.
	for i = #players, 1, -1 do
		if string.lower(players[i]) == lower then
			table.remove(players, i)
			removed = removed + 1
		end
	end

	if removed == 0 then return 0 end

	-- An item nobody has left on it is no longer a reserved item at all, so it
	-- stops being announced and drops out of the list.
	if #players == 0 then
		l.byID[itemID] = nil
		l.names[itemID] = nil
		for name, id in pairs(l.nameID) do
			if id == itemID then l.nameID[name] = nil end
		end
	end

	SRT:SendMessage("SR_LIST_CHANGED")
	return removed
end

function Data:Clear()
	local l = list()
	if not l then return end
	wipe(l.byID)
	wipe(l.nameID)
	wipe(l.names)
	wipe(l.classes)
	wipe(classMisses)
	SRT:SendMessage("SR_LIST_CHANGED")
end
