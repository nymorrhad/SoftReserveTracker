--[[--------------------------------------------------------------------------
    Soft Reserve Tracker -- trade assistance

    Handing out what people won: a list of what is still owed, the item dropped
    into the trade window for you when you open a trade with the winner, and the
    log marked delivered when the trade goes through.

    New in the addon.

    What this deliberately does NOT do, because it cannot:

      * Press Accept. Completing a trade is protected; only you can do that.
      * Work during combat. Moving items is blocked by combat lockdown, so
        auto-fill stands down and says so. The owed list is only data and keeps
        working regardless.
      * Assume it may open a trade or change your target. Both are feature
        detected and wrapped in pcall, so a client that refuses them degrades to
        "open the trade yourself" instead of erroring.

    3.3.5a notes:
      * Trade slots are GetTradePlayerItemLink / ClickTradeButton; there is no
        C_TradeInfo.
      * The trade partner is the "NPC" unit token, with the recipient font
        string as a fallback.
      * UI_INFO_MESSAGE carries the message as the first argument here, where
        later clients pass a type first. Both shapes are handled.
----------------------------------------------------------------------------]]

local SRT = SoftReserveTracker
local UI, Data = SRT.UI, SRT.Data

local Trade = {}
SRT.Trade = Trade

local PANEL_WIDTH  = 300
local ROW_HEIGHT   = 24
local ICON_SIZE    = 22
local NAME_WIDTH   = 96   -- room for the name between the icon and the winner
local MAX_ROWS     = 12
local MAX_REFRESH  = 20    -- give the server ~10s to answer item queries

-- CheckInteractDistance index 2 is the trade range, about 11 yards.
local TRADE_RANGE  = 2
local RANGE_CHECK  = 0.5   -- seconds between range sweeps

local COLOUR_IN_RANGE  = { 0.0, 1.0, 1.0 }    -- the cyan the titles use
local COLOUR_OUT_RANGE = { 1.0, 0.25, 0.25 }

-- Bag highlight: dashes chasing each other around the inside of the slot.
local GLOW_DOTS   = 10
local GLOW_LONG   = 8        -- along the edge it is travelling
local GLOW_SHORT  = 2        -- across it
local GLOW_SPEED  = 0.35     -- laps per second
local GLOW_INSET  = 2        -- pixels inside the slot border
local GLOW_COLOUR = { 1.0, 0.82, 0.0 }   -- gold
local HEADER_SPACE = 34
local FOOTER_SPACE = 30

local panel

-- Everything the addon needs but might not be allowed to use.
local canUse      = type(UseContainerItem) == "function"
local canPickup   = type(PickupContainerItem) == "function"
local canClick    = type(ClickTradeButton) == "function"
local canInitiate = type(InitiateTrade) == "function"

local TRADE_SLOTS   = 6   -- slots that actually change hands
local NOTRADE_SLOT  = 7   -- the "will not be traded" slot, for showing an item

-- Per-trade state
local partner, bothAccepted, tradeCompleted
local offered = {}      -- itemID -> true, frozen when both sides accept

-- ---------------------------------------------------------------------------
-- Reading the trade window
-- ---------------------------------------------------------------------------

local function PartnerName()
	if UnitExists and UnitExists("NPC") then
		local name = UnitName("NPC")
		if name and name ~= "" then return name end
	end

	-- Fallback for clients where the NPC token is not populated for trades.
	if TradeFrameRecipientNameText then
		local name = TradeFrameRecipientNameText:GetText()
		if name and name ~= "" then return name end
	end

	-- Last resort: whoever is targeted when a trade opens is almost always the
	-- other side of it.
	local target = UnitName("target")
	if target and target ~= "" then return target end

	return nil
end

local function ItemIDFromLink(link)
	return link and tonumber(string.match(link, "item:(%d+)")) or nil
end

local function AlreadyOffered(itemID)
	for i = 1, TRADE_SLOTS do
		if ItemIDFromLink(GetTradePlayerItemLink(i)) == itemID then return true end
	end
	return false
end

--- An item the client parked in the "will not be traded" slot: it is being
--- shown, not given, which is what it does with anything it considers bound.
local function InNoTradeSlot(itemID)
	return ItemIDFromLink(GetTradePlayerItemLink(NOTRADE_SLOT)) == itemID
end

local function FreeTradeSlot()
	for i = 1, TRADE_SLOTS do
		if not GetTradePlayerItemLink(i) then return i end
	end
	return nil
end

--- Put a bag item into the trade window.
---
--- Using a container item while a trade is open is exactly what right-clicking
--- it in your bag does: it goes into the first free trade slot. That is far
--- more reliable than driving the cursor by hand, but it MUST NOT run unless
--- the trade window is genuinely open, or the item would just be used --
--- eaten, drunk, or opened.
local function PlaceInTrade(bag, slot)
	if not (TradeFrame and TradeFrame:IsShown()) then
		SRT:Debug("PlaceInTrade: trade window is not open, refusing to use the item")
		return false
	end

	-- Naming the slot explicitly, because it is the only way to insist on a
	-- tradeable one. UseContainerItem takes no slot and lets the client decide,
	-- and the client drops anything it considers untradeable into the "will not
	-- be traded" slot instead of refusing.
	local free = FreeTradeSlot()
	if canPickup and canClick and free then
		PickupContainerItem(bag, slot)

		-- A locked or otherwise unmovable item leaves the cursor empty, and
		-- clicking a trade slot then would do something unintended.
		if GetCursorInfo() then
			ClickTradeButton(free)
			-- If the slot refused it, the item is still on the cursor and would
			-- be swapped away by the next pickup.
			if GetCursorInfo() then ClearCursor() end
			return true
		end

		SRT:Debug("PlaceInTrade: could not pick up bag " .. bag .. " slot " .. slot)
		return false
	end

	-- Only for a client without the cursor functions at all.
	if canUse then
		SRT:Debug("PlaceInTrade: falling back to UseContainerItem, slot not guaranteed")
		UseContainerItem(bag, slot)
		return true
	end

	return false
end

--- Is the item in this bag slot bound to you? Read off its tooltip, because
--- nothing in the item link distinguishes a copy you have bound from an
--- identical one you have not.
local function IsSoulbound(bag, slot)
	local tip = SRT.scanTooltip
	if not tip then return false end

	tip:SetOwner(UIParent, "ANCHOR_NONE")
	tip:ClearLines()

	if not pcall(tip.SetBagItem, tip, bag, slot) then return false end

	local name = tip:GetName()
	for i = 2, tip:NumLines() do
		local line = _G[name .. "TextLeft" .. i]
		local text = line and line:GetText()
		if text and ITEM_SOULBOUND and text == ITEM_SOULBOUND then
			return true
		end
	end

	return false
end

--- Find a copy of the item, preferring one that can actually be handed over.
---
--- Two copies of an item look identical by ID, so taking the first match would
--- happily pick the one already bound to you -- it goes into the "will not be
--- traded" slot while the tradeable copy sits in the bag untouched. A bound
--- copy is only used if there is no other.
local function FindInBags(itemID)
	local boundBag, boundSlot

	for bag = 0, NUM_BAG_SLOTS or 4 do
		for slot = 1, GetContainerNumSlots(bag) do
			if ItemIDFromLink(GetContainerItemLink(bag, slot)) == itemID then
				if not IsSoulbound(bag, slot) then
					return bag, slot
				elseif not boundBag then
					boundBag, boundSlot = bag, slot
				end
			end
		end
	end

	return boundBag, boundSlot
end

-- ---------------------------------------------------------------------------
-- Who is owed what
-- ---------------------------------------------------------------------------

--- Outstanding items won by `name`, oldest first.
function Trade:GetOwedFor(name)
	local out = {}
	if not name then return out end

	local lower = string.lower(name)
	for _, entry in ipairs(SRT.RollTracker:GetOwed()) do
		if string.lower(entry.winner or "") == lower then
			table.insert(out, entry)
		end
	end

	return out
end

-- ---------------------------------------------------------------------------
-- Filling the trade
-- ---------------------------------------------------------------------------

--- Put everything `partner` is owed into the trade window, as far as the
--- client allows. Never touches the Accept button.
function Trade:AutoFill(manual)
	local name = PartnerName()
	if not name then
		if manual then SRT:Print("No trade window open.") end
		SRT:Debug("AutoFill: could not identify the trade partner")
		return
	end

	local owed = self:GetOwedFor(name)
	SRT:Debug("AutoFill: partner " .. name .. ", owed " .. #owed
		.. " | tradeFrame=" .. tostring(TradeFrame and TradeFrame:IsShown())
		.. " use=" .. tostring(canUse)
		.. " pickup=" .. tostring(canPickup)
		.. " click=" .. tostring(canClick))

	if #owed == 0 then
		if manual then
			SRT:Print(Data:ColorName(name) .. " is not owed anything.")
		end
		return
	end

	SRT:Print(Data:ColorName(name) .. " is owed " .. #owed .. " item(s).")
	for _, entry in ipairs(owed) do
		DEFAULT_CHAT_FRAME:AddMessage("  " .. (entry.link or "?"))
	end

	if not SRT.db.options.autoFillTrade and not manual then
		SRT:Print("|cff888888Auto-fill is off -- /sr fill to place them.|r")
		return
	end

	-- No combat check here. Combat lockdown protects secure frames and secure
	-- attributes; moving bag items and filling trade slots are ordinary calls
	-- and work mid-fight. Refusing pre-emptively only made the addon useless
	-- exactly when loot is being handed out.
	if not (canUse or (canPickup and canClick)) then
		SRT:Print("|cff888888This client will not let an addon place trade items.|r")
		return
	end

	-- Picking an item up while the cursor is already holding one would swap
	-- them and put the wrong thing somewhere unexpected.
	if GetCursorInfo() then
		SRT:Print("|cff888888Your cursor is holding something -- reopen the trade to auto-fill.|r")
		return
	end

	local attempted, missing = {}, 0

	for _, entry in ipairs(owed) do
		local itemID = entry.itemID

		if not itemID then
			SRT:Debug("AutoFill: no item id recorded for " .. tostring(entry.link))
		elseif AlreadyOffered(itemID) then
			SRT:Debug("AutoFill: " .. itemID .. " already in the trade")
		else
			local bag, slot = FindInBags(itemID)

			if not bag then
				missing = missing + 1
				SRT:Debug("AutoFill: " .. itemID .. " not found in bags")
			elseif PlaceInTrade(bag, slot) then
				table.insert(attempted, itemID)
			end
		end
	end

	-- Never leave the cursor holding loot because a step failed part way.
	if GetCursorInfo() then ClearCursor() end

	-- Slots update through TRADE_PLAYER_ITEM_CHANGED, so checking immediately
	-- would report a failure that has simply not arrived yet.
	if #attempted > 0 then
		SRT:After(0.4, function()
			local placed, bound = 0, 0

			for _, itemID in ipairs(attempted) do
				if AlreadyOffered(itemID) then
					placed = placed + 1
				elseif InNoTradeSlot(itemID) then
					bound = bound + 1
				end
			end

			if placed > 0 then
				SRT:Print("Placed " .. placed .. " item(s) in the trade. Accept when ready.")
			end

			if bound > 0 then
				SRT:Print("|cffff8800" .. bound
					.. " item(s) went to the 'will not be traded' slot.|r")
				SRT:Print("|cff888888The client will not hand them over: a soulbound item is only "
					.. "tradeable for two hours after it drops, and only to people who were there "
					.. "when it did.|r")
			end

			local refused = #attempted - placed - bound
			if refused > 0 then
				SRT:Print("|cffff8800" .. refused
					.. " item(s) would not go in -- place them yourself.|r")
			end
		end)
	end
	if missing > 0 then
		SRT:Print("|cffff8800" .. missing .. " owed item(s) are not in your bags.|r")
	end
end

--- Mark everything we handed over as delivered.
function Trade:MarkDelivered(name, ids)
	if not name then return end

	local marked = 0
	for _, entry in ipairs(self:GetOwedFor(name)) do
		if entry.itemID and ids[entry.itemID] then
			SRT.RollTracker:SetDelivered(entry, true)
			marked = marked + 1
		end
	end

	if marked > 0 then
		SRT:Print("Marked " .. marked .. " item(s) delivered to " .. Data:ColorName(name) .. ".")
	end
end

--- A unit token for `name`, so a trade can be opened without changing target.
--- Group members already have one; TargetUnit is protected and a secure button
--- would make this whole window unopenable in combat, so the roster is the way
--- in. Falls back to the current target for someone outside the group.
local function UnitTokenFor(name)
	if not name then return nil end
	local lower = string.lower(name)

	local function matches(unit)
		local unitName = UnitName(unit)
		return unitName and string.lower(unitName) == lower
	end

	if UnitExists("target") and matches("target") then return "target" end

	local raid = (GetNumRaidMembers and GetNumRaidMembers()) or 0
	if raid > 0 then
		for i = 1, raid do
			if matches("raid" .. i) then return "raid" .. i end
		end
		return nil
	end

	local party = (GetNumPartyMembers and GetNumPartyMembers()) or 0
	for i = 1, party do
		if matches("party" .. i) then return "party" .. i end
	end

	return nil
end

--- Open a trade with whoever won the item.
function Trade:OpenWith(name)
	if not name then return false end

	local unit = UnitTokenFor(name)
	if not unit then
		SRT:Print(name .. " is not in your group -- target them and press Trade again.")
		return false
	end

	if not canInitiate then
		SRT:Print("|cff888888This client will not let an addon open a trade -- open it yourself.|r")
		return false
	end

	-- Attempted in combat too: InitiateTrade is not protected, and if the
	-- server refuses mid-fight it says so itself. Guessing on its behalf only
	-- blocked the cases that would have worked.
	local ok = pcall(InitiateTrade, unit)
	if not ok then
		SRT:Print("The client refused to open the trade with " .. name .. " -- open it yourself.")
		return false
	end

	return true
end

-- ---------------------------------------------------------------------------
-- Bag highlighting
--
-- Marks the bag slots holding something somebody is owed, so the item you are
-- looking for is obvious without opening a window.
--
-- Hooks the stock ContainerFrame_Update, so this covers the default bags. A
-- replacement bag addon draws its own frames and will not light up.
-- ---------------------------------------------------------------------------

local function OwedItemIDs()
	local ids = {}
	if not (SRT.db and SRT.db.options.glowOwed) then return ids end

	for _, entry in ipairs(SRT.RollTracker:GetOwed()) do
		if entry.itemID then ids[entry.itemID] = true end
	end
	return ids
end

--- Where a point sits on the outline of a w by h rectangle, given how far
--- around it is as a fraction of the perimeter. Offsets are from the centre,
--- so they can be handed straight to SetPoint.
---
--- The third return says whether that edge runs horizontally, which is what
--- lets each dash lie along the edge it is travelling rather than across it.
local function PerimeterPoint(w, h, fraction)
	local along = (fraction % 1) * (2 * (w + h))
	local halfW, halfH = w / 2, h / 2

	if along <= w then                     -- top edge, left to right
		return -halfW + along, halfH, true
	end
	along = along - w

	if along <= h then                     -- right edge, top to bottom
		return halfW, halfH - along, false
	end
	along = along - h

	if along <= w then                     -- bottom edge, right to left
		return halfW - along, -halfH, true
	end
	along = along - w

	return -halfW, -halfH + along, false   -- left edge, bottom to top
end

--- A ring of small squares chasing each other around the slot. Positions are
--- recomputed from the button's live size each frame, so one implementation
--- fits stock bag slots and a replacement UI's slots alike.
local function CreateGlow(button)
	local glow = CreateFrame("Frame", nil, button)
	glow:SetAllPoints(button)

	local level = button:GetFrameLevel() or 0
	glow:SetFrameLevel(level + 5)

	glow.dots = {}
	for i = 1, GLOW_DOTS do
		local dot = glow:CreateTexture(nil, "OVERLAY")
		dot:SetTexture("Interface\\Buttons\\WHITE8X8")
		dot:SetVertexColor(GLOW_COLOUR[1], GLOW_COLOUR[2], GLOW_COLOUR[3])
		glow.dots[i] = dot
	end

	glow:SetScript("OnUpdate", function(self, elapsed)
		self.travelled = ((self.travelled or 0) + elapsed * GLOW_SPEED) % 1

		local w = button:GetWidth()
		local h = button:GetHeight()
		if not w or w <= 0 then w = 37 end
		if not h or h <= 0 then h = 37 end

		-- Inside the slot border, so the dashes sit on the icon's edge rather
		-- than floating around the outside of it.
		w, h = w - GLOW_INSET * 2, h - GLOW_INSET * 2

		for i = 1, GLOW_DOTS do
			local dot = self.dots[i]
			local x, y, horizontal =
				PerimeterPoint(w, h, self.travelled + (i - 1) / GLOW_DOTS)

			-- Only resized when it turns a corner, not every frame.
			if dot.horizontal ~= horizontal then
				dot.horizontal = horizontal
				dot:SetWidth(horizontal and GLOW_LONG or GLOW_SHORT)
				dot:SetHeight(horizontal and GLOW_SHORT or GLOW_LONG)
			end

			dot:ClearAllPoints()
			dot:SetPoint("CENTER", button, "CENTER", x, y)
		end
	end)

	return glow
end

local function SetGlow(button, on)
	if not button then return end

	if not button.srtGlow then
		if not on then return end   -- never built for a slot that stays plain
		button.srtGlow = CreateGlow(button)
	end

	-- Hiding also stops the OnUpdate, so an idle slot costs nothing.
	if on then button.srtGlow:Show() else button.srtGlow:Hide() end
end

--- The stock bags. Returns how many slots were considered.
local function GlowContainerFrame(frame, ids)
	if not frame or not frame:IsShown() then return 0 end

	local bag  = frame:GetID()
	local size = frame.size or GetContainerNumSlots(bag) or 0
	local name = frame:GetName()
	if not name then return 0 end

	local seen = 0
	for i = 1, size do
		local button = _G[name .. "Item" .. i]
		if button then
			-- The button knows its own slot. Item buttons run backwards
			-- relative to slot numbers, and asking beats assuming.
			local slot = button:GetID()
			local itemID = ItemIDFromLink(GetContainerItemLink(bag, slot))
			SetGlow(button, (itemID and ids[itemID]) or false)
			seen = seen + 1
		end
	end

	return seen
end

--- ElvUI replaces the stock bags outright: ContainerFrame_Update never runs and
--- the ContainerFrameNItemM globals are not what is on screen. Its slots have
--- to be reached through its own module, defensively -- this is another addon's
--- internals, so every step is guarded and a miss simply means no highlight.
local function ElvUIBagModule()
	if not _G.ElvUI then return nil end

	local ok, E = pcall(function() return unpack(_G.ElvUI) end)
	if not ok or type(E) ~= "table" or type(E.GetModule) ~= "function" then
		return nil
	end

	local found, B = pcall(E.GetModule, E, "Bags")
	if not found or type(B) ~= "table" then return nil end

	return B
end

local function GlowElvUIBags(ids)
	local B = ElvUIBagModule()
	if not B then return 0 end

	local frames = {}
	if B.BagFrame then table.insert(frames, B.BagFrame) end
	if B.BankFrame then table.insert(frames, B.BankFrame) end

	local seen = 0

	for _, frame in ipairs(frames) do
		if frame.Bags and frame.IsShown and frame:IsShown() then
			for bag, slots in pairs(frame.Bags) do
				if type(bag) == "number" and type(slots) == "table" then
					for slot, button in pairs(slots) do
						if type(slot) == "number" and type(button) == "table"
							and type(button.CreateTexture) == "function" then
							local itemID = ItemIDFromLink(GetContainerItemLink(bag, slot))
							SetGlow(button, (itemID and ids[itemID]) or false)
							seen = seen + 1
						end
					end
				end
			end
		end
	end

	return seen
end

--- Refresh every open bag, whichever UI is drawing them.
--- Returns how many slots were considered, for the /sr glow report.
function Trade:UpdateBagGlow()
	local ids = OwedItemIDs()

	local seen = GlowElvUIBags(ids)
	for i = 1, NUM_CONTAINER_FRAMES or 12 do
		seen = seen + GlowContainerFrame(_G["ContainerFrame" .. i], ids)
	end

	return seen
end

-- ---------------------------------------------------------------------------
-- Deliveries panel
-- ---------------------------------------------------------------------------

local function CreateRow(parent, index)
	local row = CreateFrame("Frame", nil, parent)
	UI:SetSize(row, PANEL_WIDTH - 20, ROW_HEIGHT)
	row:SetPoint("TOP", 0, -(HEADER_SPACE + (index - 1) * ROW_HEIGHT))

	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetWidth(ICON_SIZE)
	row.icon:SetHeight(ICON_SIZE)
	row.icon:SetPoint("LEFT", 2, 0)
	row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

	row.item = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.item:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
	row.item:SetJustifyH("LEFT")

	-- The whole row is the hover target, not just the icon: a 16px square is a
	-- small thing to ask anyone to hit mid-raid.
	row:EnableMouse(true)
	row:SetScript("OnEnter", function(self)
		if not self.itemLink then return end
		GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
		GameTooltip:SetHyperlink(self.itemLink)
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)

	-- Write it off without claiming it was handed over: it went to somebody
	-- else, the winner passed, or it was rolled on by mistake. Anchored first
	-- so the rest of the row hangs off it.
	row.dismiss = UI:CreateFlatButton(row, "x", 18, 18)
	row.dismiss:SetPoint("RIGHT", -2, 0)
	row.dismiss:SetScript("OnClick", function(self)
		if self.entry and SRT.RollTracker:Dismiss(self.entry) then
			SRT:Print("Dropped " .. (self.entry.link or "that item")
				.. " from deliveries. It is still in the roll history.")
		end
	end)

	row.who = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.who:SetJustifyH("RIGHT")
	row.who:SetWidth(74)

	-- Deliberately a plain button. It was a SecureActionButton running
	-- "/target <name>", which worked, but a protected frame cannot have its
	-- visibility changed in combat -- and that made this whole window
	-- unopenable mid-fight, which is exactly when it is wanted. Trading by unit
	-- token needs no targeting and no secure template.
	row.button = UI:CreateFlatButton(row, "Trade", 48, 18)
	row.button:SetPoint("RIGHT", row.dismiss, "LEFT", -4, 0)
	row.who:SetPoint("RIGHT", row.button, "LEFT", -6, 0)
	row.button:SetScript("OnClick", function(self)
		if self.winner then Trade:OpenWith(self.winner) end
	end)

	return row
end

--- Colour each Trade button by whether that player is close enough to trade,
--- so the window answers "can I hand this over right now" at a glance instead
--- of after a failed click. Someone not in the group has no unit to measure
--- against and reads as out of range.
local function UpdateRangeColours()
	if not panel or not panel:IsShown() then return end

	for i = 1, MAX_ROWS do
		local row = panel.rows[i]

		if row and row:IsShown() and row.button.winner then
			local unit = UnitTokenFor(row.button.winner)
			local inRange = unit and CheckInteractDistance
				and CheckInteractDistance(unit, TRADE_RANGE)

			local colour = inRange and COLOUR_IN_RANGE or COLOUR_OUT_RANGE
			row.button.text:SetTextColor(colour[1], colour[2], colour[3])
		end
	end
end

local pendingRefreshes

local function UpdateList()
	if not panel then return end

	local owed = SRT.RollTracker:GetOwed()
	local uncached = false

	for i = 1, MAX_ROWS do
		local entry = owed[i]
		local row = panel.rows[i]

		if entry and row then
			local name = string.match(entry.link or "", "%[(.-)%]") or "?"
			local colour = string.match(entry.link or "", "|c(%x%x%x%x%x%x%x%x)")
			local fitted = UI:FitText(row.item, name, NAME_WIDTH)

			row.item:SetText((colour and ("|c" .. colour) or "") .. fitted
				.. (colour and "|r" or ""))
			row.who:SetText(Data:ColorName(entry.winner or "?"))
			row.button.winner = entry.winner
			row.dismiss.entry = entry
			row.itemLink = entry.link

			local _, _, _, _, _, _, _, _, _, texture = GetItemInfo(entry.itemID or 0)
			if not texture and entry.itemID then
				-- Not cached yet; ask for it and come back when it lands.
				SRT:RequestItemInfo(entry.itemID)
				uncached = true
			end
			row.icon:SetTexture(texture or "Interface\\Icons\\INV_Misc_QuestionMark")

			row:Show()
		elseif row then
			row:Hide()
		end
	end

	local shown = math.min(#owed, MAX_ROWS)

	if #owed == 0 then
		panel.emptyText:Show()
		panel.countText:SetText("")
	else
		panel.emptyText:Hide()
		panel.countText:SetText(#owed > MAX_ROWS
			and ("showing " .. MAX_ROWS .. " of " .. #owed)
			or (#owed .. " outstanding"))
	end

	panel:SetHeight(HEADER_SPACE + math.max(shown, 1) * ROW_HEIGHT + FOOTER_SPACE)
	UpdateRangeColours()

	-- Icons arrive asynchronously for anything the client has not seen yet.
	-- Capped, so an item that never resolves cannot leave this refreshing.
	if uncached and (pendingRefreshes or MAX_REFRESH) > 0 then
		SRT:Debounce("deliveriesRefresh", 0.5, function()
			if panel and panel:IsShown() then
				pendingRefreshes = (pendingRefreshes or MAX_REFRESH) - 1
				UpdateList()
			end
		end)
	end
end

local function CreatePanel()
	if panel then return panel end

	local f = UI:CreatePanel("SoftReserveTrackerDeliveries", PANEL_WIDTH, 200,
		"deliveries", "CENTER", 260, 0)
	f.title:SetFontObject(GameFontHighlight)
	f.title:ClearAllPoints()
	f.title:SetPoint("TOP", 0, -10)
	f.title:SetText("|cff00ffffDeliveries|r")
	UI:MakeEscapable(f)

	f.countText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	f.countText:SetPoint("TOPRIGHT", -10, -12)

	f.emptyText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.emptyText:SetPoint("TOP", 0, -HEADER_SPACE)
	f.emptyText:SetText("|cff888888Nothing owed.|r")
	f.emptyText:Hide()

	local btnClose = UI:CreateFlatButton(f, "Close", 70, 18)
	btnClose:SetPoint("BOTTOMRIGHT", -8, 7)
	btnClose:SetScript("OnClick", function() f:Hide() end)

	-- People move, so the range colouring has to be swept rather than set once.
	f:SetScript("OnUpdate", function(self, elapsed)
		self.sinceRangeCheck = (self.sinceRangeCheck or 0) + elapsed
		if self.sinceRangeCheck < RANGE_CHECK then return end
		self.sinceRangeCheck = 0
		UpdateRangeColours()
	end)

	f.rows = {}
	for i = 1, MAX_ROWS do
		f.rows[i] = CreateRow(f, i)
		f.rows[i]:Hide()
	end

	panel = f
	return f
end

function Trade:ShowPanel()
	CreatePanel():Show()
	pendingRefreshes = MAX_REFRESH
	UpdateList()
end

function Trade:HidePanel()
	if panel then panel:Hide() end
end

function Trade:TogglePanel()
	if panel and panel:IsShown() then
		panel:Hide()
	else
		self:ShowPanel()
	end
end

SRT:RegisterMessage("SR_HISTORY_CHANGED", function()
	if panel and panel:IsShown() then UpdateList() end
	Trade:UpdateBagGlow()
end)

SRT:OnLoad(function()
	-- Redrawing a bag rebuilds its buttons, so the highlight has to be
	-- reapplied every time rather than set once.
	if type(ContainerFrame_Update) == "function" then
		hooksecurefunc("ContainerFrame_Update", function(frame)
			GlowContainerFrame(frame, OwedItemIDs())
		end)
	end

	SRT:RegisterEvent("BAG_UPDATE", function() Trade:UpdateBagGlow() end)
end)

-- ElvUI loads after this file, so its module is only reachable once everything
-- is up. Hooking its layout pass keeps the highlight through its own redraws.
SRT:OnLogin(function()
	local B = ElvUIBagModule()
	if B and type(B.Layout) == "function" then
		pcall(hooksecurefunc, B, "Layout", function()
			Trade:UpdateBagGlow()
		end)
	end
end)

-- Nothing in this window is protected any more, so it needs no combat
-- scaffolding: it is built on demand and works mid-fight like any other frame.

-- ---------------------------------------------------------------------------
-- Trade events
-- ---------------------------------------------------------------------------

SRT:OnLoad(function()
	SRT:RegisterEvent("TRADE_SHOW", function()
		bothAccepted   = false
		tradeCompleted = false
		wipe(offered)

		-- A beat after the event: the trade frame is not necessarily populated
		-- the instant TRADE_SHOW arrives, and reading the partner or the slots
		-- too early gets nothing and silently fills nothing.
		SRT:After(0.2, function()
			partner = PartnerName()
			Trade:AutoFill()
		end)
	end)

	-- Once both sides have accepted, the contents are final -- freeze what we
	-- are giving away, because the slots are empty again by TRADE_CLOSED.
	SRT:RegisterEvent("TRADE_ACCEPT_UPDATE", function(_, playerAccepted, targetAccepted)
		if playerAccepted == 1 and targetAccepted == 1 then
			bothAccepted = true
			wipe(offered)
			for i = 1, TRADE_SLOTS do
				local id = ItemIDFromLink(GetTradePlayerItemLink(i))
				if id then offered[id] = true end
			end
		end
	end)

	-- The clearest completion signal when the client sends it. Argument order
	-- differs across clients, so take whichever value is the string.
	SRT:RegisterEvent("UI_INFO_MESSAGE", function(_, a, b)
		local msg = (type(a) == "string" and a) or (type(b) == "string" and b) or nil
		if msg and ERR_TRADE_COMPLETE and msg == ERR_TRADE_COMPLETE then
			tradeCompleted = true
		end
	end)

	SRT:RegisterEvent("TRADE_CLOSED", function()
		-- Both sides accepting is the fallback signal: a trade that gets that
		-- far completes immediately, so a close after it means it went through.
		if (tradeCompleted or bothAccepted) and SRT.db.options.autoMarkDelivered then
			Trade:MarkDelivered(partner, offered)
		end

		partner        = nil
		bothAccepted   = false
		tradeCompleted = false
		wipe(offered)
	end)
end)
