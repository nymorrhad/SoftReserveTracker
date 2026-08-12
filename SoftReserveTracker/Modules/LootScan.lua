--[[--------------------------------------------------------------------------
    Soft Reserve Tracker -- loot detection

    Watches loot windows, group-loot rolls and (on demand) the player's bags
    for items that somebody has reserved, and hands the matches to the pop-up.

    Ported from the LOOT_OPENED / LOOT_CLOSED / START_LOOT_ROLL / WA_SR_TEST
    branches of the WeakAura's main trigger, plus the WA_SR_RollTimerFrame
    OnUpdate batcher from main/init.

    3.3.5a notes:
      * START_LOOT_ROLL passes (rollID, rollTime) -- no lootHandle third arg.
      * Several rolls start in the same frame when a boss drops more than one
        BoP item, so they are batched for 0.3s into a single pop-up. The
        WeakAura used a dedicated OnUpdate frame for this; here it is one
        debounced timer.
      * GetContainerNumSlots / GetContainerItemLink are still globals on this
        client (they moved into C_Container much later).
----------------------------------------------------------------------------]]

local SRT = SoftReserveTracker
local Data, Popup, Announce = SRT.Data, SRT.Popup, SRT.Announce

local LootScan = {}
SRT.LootScan = LootScan

local ROLL_BATCH_DELAY = 0.3

LootScan.matchedItems = nil   -- last loot-window matches
LootScan.rollMatches  = nil   -- group-loot matches accumulating this batch

-- ---------------------------------------------------------------------------
-- Matching
-- ---------------------------------------------------------------------------

--- Append a { link, sr } entry for `link` if it is reserved and not already in
--- `matches`. `seen` dedupes by item ID within one scan.
local function AddIfReserved(matches, seen, link)
	if not link then return end

	local players, itemID = Data:GetPlayersForLink(link)
	if not players then return end

	-- itemID can be nil for a link this client cannot parse; fall back to the
	-- link itself as the dedupe key rather than indexing a table with nil.
	local key = itemID or link
	if seen[key] then return end
	seen[key] = true

	-- Two renderings: the pop-up shows class colours, the chat report stays
	-- plain so it reads the same for everyone in the raid.
	table.insert(matches, {
		link      = link,
		sr        = Data:Format(players),
		srColored = Data:Format(players, true),
		itemID    = itemID,
	})
end

-- ---------------------------------------------------------------------------
-- Loot window
-- ---------------------------------------------------------------------------

function LootScan:ScanLootWindow()
	local matches, seen = {}, {}

	for i = 1, GetNumLootItems() do
		AddIfReserved(matches, seen, GetLootSlotLink(i))
	end

	return matches
end

local function OnLootOpened()
	if Data:IsEmpty() then return end

	local matches = LootScan:ScanLootWindow()
	if #matches == 0 then return end

	LootScan.matchedItems = matches

	if SRT.db.options.popupOnLoot then
		Popup:Show(matches)
	end

	if SRT.db.options.autoReport then
		Announce:ReportDrops(matches)
	end
end

local function OnLootClosed()
	LootScan.matchedItems = nil
	LootScan.rollMatches  = nil
	SRT:CancelDebounce("rollBatch")
end

-- ---------------------------------------------------------------------------
-- Group loot rolls
-- ---------------------------------------------------------------------------

local function FlushRollBatch()
	local matches = LootScan.rollMatches
	if matches and #matches > 0 then
		Popup:Show(matches)
	end
end

local function OnStartLootRoll(_, rollID)
	if not rollID then return end
	if Data:IsEmpty() then return end
	if not SRT.db.options.popupOnRoll then return end

	local link = GetLootRollItemLink and GetLootRollItemLink(rollID)
	if not link then return end

	local players = Data:GetPlayersForLink(link)
	if not players then return end

	if not LootScan.rollMatches then LootScan.rollMatches = {} end

	for _, m in ipairs(LootScan.rollMatches) do
		if m.link == link then return end
	end

	table.insert(LootScan.rollMatches, {
		link      = link,
		sr        = Data:Format(players),
		srColored = Data:Format(players, true),
	})

	-- Wait a moment in case more rolls are still starting this frame.
	SRT:Debounce("rollBatch", ROLL_BATCH_DELAY, FlushRollBatch)
end

-- ---------------------------------------------------------------------------
-- Bag scan (the WeakAura's WA_SR_TEST)
-- ---------------------------------------------------------------------------

--- Scan bags 0-4 for reserved items. Used to sanity-check an import without
--- waiting for a boss to die.
function LootScan:ScanBags(verbose)
	local matches, seen = {}, {}
	local checked = 0

	for bag = 0, NUM_BAG_SLOTS or 4 do
		for slot = 1, GetContainerNumSlots(bag) do
			local link = GetContainerItemLink(bag, slot)
			if link then
				checked = checked + 1
				AddIfReserved(matches, seen, link)
			end
		end
	end

	if verbose then
		SRT:Print("Scanned " .. checked .. " item(s) in your bags.")
	end

	if #matches > 0 then
		self.matchedItems = matches
		Popup:Show(matches)
	elseif verbose then
		SRT:Print("|cff888888No reserved items found in your inventory.|r")
	end

	return matches
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

SRT:OnLoad(function()
	SRT:RegisterEvent("LOOT_OPENED",     OnLootOpened)
	SRT:RegisterEvent("LOOT_CLOSED",     OnLootClosed)
	SRT:RegisterEvent("START_LOOT_ROLL", OnStartLootRoll)
end)
