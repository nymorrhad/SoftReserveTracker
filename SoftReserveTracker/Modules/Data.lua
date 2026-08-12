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

-- ---------------------------------------------------------------------------
-- Formatting
-- ---------------------------------------------------------------------------

--- "Alpha, Beta (x2)" -- a player listed twice reserved the item twice.
--- Insertion order is preserved; this is the WeakAura's FormatSR verbatim.
function Data:Format(list)
	if not list then return "" end

	local count, order = {}, {}
	for _, name in ipairs(list) do
		if not count[name] then
			table.insert(order, name)
			count[name] = 0
		end
		count[name] = count[name] + 1
	end

	local formatted = {}
	for _, name in ipairs(order) do
		if count[name] > 1 then
			table.insert(formatted, name .. " (x" .. count[name] .. ")")
		else
			table.insert(formatted, name)
		end
	end

	return table.concat(formatted, ", ")
end

-- ---------------------------------------------------------------------------
-- Lookup
-- ---------------------------------------------------------------------------

local function list()
	return SRT.db and SRT.db.list
end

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

--- Parse the import format: "ItemName, ItemID, Player1, Player2, ..."
--- Repeating an item ID on a later line appends to that item's reservers, and
--- repeating a player on one line is how a double reserve is expressed.
--- Returns itemCount, reserveCount, badLineCount.
function Data:Import(text)
	local l = list()
	if not text or not l then return 0, 0, 0 end

	local byID, nameID, names = {}, {}, {}
	local reserves, badLines = 0, 0

	for line in string.gmatch(text, "[^\r\n]+") do
		if trim(line) ~= "" then
			local nameStr, idStr, playersStr =
				string.match(line, "^%s*([^,]+)%s*,%s*(%d+)%s*[,:]?%s*(.+)")

			if nameStr and idStr and playersStr then
				local id = tonumber(idStr)
				local cleanName = string.lower(trim(nameStr))

				if not byID[id] then
					byID[id]        = {}
					names[id]       = trim(nameStr)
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

	l.byID, l.nameID, l.names = byID, nameID, names

	local itemCount = 0
	for _ in pairs(byID) do itemCount = itemCount + 1 end

	SRT:SendMessage("SR_LIST_CHANGED")
	return itemCount, reserves, badLines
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

function Data:Clear()
	local l = list()
	if not l then return end
	wipe(l.byID)
	wipe(l.nameID)
	wipe(l.names)
	SRT:SendMessage("SR_LIST_CHANGED")
end
