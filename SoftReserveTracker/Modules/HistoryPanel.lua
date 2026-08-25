--[[--------------------------------------------------------------------------
    Soft Reserve Tracker -- roll history window

    The log of finished rolls: for each one, the item and who won it, and under
    it every single roll that was made, with the same SR / range / late tags the
    live roll list uses.

    New in the addon. Opened from the History button on the announce panel or
    with /sr history.

    Lines are recycled Buttons rather than one frame per entry, because 50
    logged rolls of 25 people is 1300 lines and building them fresh on every
    refresh would be felt.
----------------------------------------------------------------------------]]

local SRT = SoftReserveTracker
local UI, Data = SRT.UI, SRT.Data

local HistoryPanel = {}
SRT.HistoryPanel = HistoryPanel

-- Height matches the reserve list it docks to, so the two line up as one unit.
local PANEL_WIDTH, PANEL_HEIGHT = 380, 480
local LINE_HEIGHT  = 14
local LINE_WIDTH   = PANEL_WIDTH - 56
local ENTRY_GAP    = 5

-- Three columns. The right pair are fixed width and right-aligned so numbers
-- and tags line up down the list; the name between them is fitted rather than
-- given a width, because a FontString with a width wraps instead of
-- overflowing, and a second line inside a 14px row lands on the row below.
local COL_TAIL     = 58    -- the roll, or "dropped"
local COL_WHO      = 72    -- the winner, or the roll value on a roll line
local LEFT_MAX     = LINE_WIDTH - COL_TAIL - COL_WHO - 12
local MARKER_WIDTH = 10    -- the "+" / "-" and its space

local panel

-- Which entries are opened up, keyed by the entry itself so the state follows
-- the right roll as newer ones push it down the list. Weak keys, so entries
-- dropped off the end of the log do not linger here.
local expanded = setmetatable({}, { __mode = "k" })

local UpdateList   -- forward declaration: the click handler below calls it

--- An item link carries its name in brackets and its quality as a colour code.
--- The history shows the name alone, so it can be shortened without cutting
--- through the link's escape sequence. Returns name, colour.
local function ItemLabel(link)
	if not link then return "rolls with no item", nil end
	local name = string.match(link, "%[(.-)%]")
	local colour = string.match(link, "|c(%x%x%x%x%x%x%x%x)")
	return name or link, colour
end

--- Search covers the item, the winner and everyone who rolled, so "what did
--- Nymr roll on" is as answerable as "who won the Boots".
local function EntryMatches(entry, needle)
	if needle == "" then return true end

	local name = ItemLabel(entry.link)
	if string.find(string.lower(name), needle, 1, true) then return true end

	if entry.winner and string.find(string.lower(entry.winner), needle, 1, true) then
		return true
	end

	for _, roll in ipairs(entry.rolls or {}) do
		if string.find(string.lower(roll.name), needle, 1, true) then return true end
	end

	return false
end

local function CreateLine(parent)
	local line = CreateFrame("Button", nil, parent)
	UI:SetSize(line, LINE_WIDTH, LINE_HEIGHT)

	-- No width on the left text: it is fitted to LEFT_MAX instead, so a long
	-- item name is cut short rather than wrapping into the row below.
	line.left = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	line.left:SetPoint("LEFT", 0, 0)
	line.left:SetJustifyH("LEFT")

	line.tail = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	line.tail:SetPoint("RIGHT", 0, 0)
	line.tail:SetJustifyH("RIGHT")
	line.tail:SetWidth(COL_TAIL)

	line.who = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	line.who:SetPoint("RIGHT", line.tail, "LEFT", -4, 0)
	line.who:SetJustifyH("RIGHT")
	line.who:SetWidth(COL_WHO)

	-- Only entry headers carry an entry; roll lines leave it nil and are inert.
	line:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	line:SetScript("OnClick", function(self, button)
		if not self.entry then return end

		if button == "RightButton" then
			if not SRT.RollTracker:ToggleDelivered(self.entry) then
				SRT:Print("Nothing to deliver for that one.")
			end
			return   -- the toggle refreshes the list itself
		end

		if expanded[self.entry] then
			expanded[self.entry] = nil
		else
			expanded[self.entry] = true
		end
		UpdateList()
	end)

	return line
end

function UpdateList()
	local f = panel
	if not f then return end

	local history = SRT.RollTracker:GetHistory()
	local needle  = string.lower(f.searchBox and f.searchBox:GetText() or "")
	local y, used, shown = -4, 0, 0

	local function NextLine()
		used = used + 1
		local line = f.lines[used]
		if not line then
			line = CreateLine(f.content)
			f.lines[used] = line
		end
		line.entry = nil
		line:ClearAllPoints()
		line:SetPoint("TOPLEFT", f.content, "TOPLEFT", 4, y)
		line:Show()
		y = y - LINE_HEIGHT
		return line
	end

	for _, entry in ipairs(history) do
	  if EntryMatches(entry, needle) then
		shown = shown + 1

		local head = NextLine()
		head.entry = entry

		-- A search opens what it finds: matching on a roller's name is no use
		-- if their roll stays folded away. Manual state is untouched, so
		-- clearing the box restores whatever was open before.
		local open = expanded[entry] or needle ~= ""
		local name, colour = ItemLabel(entry.link)
		local fitted = UI:FitText(head.left, name, LEFT_MAX - MARKER_WIDTH)

		-- Settled entries -- handed over, or dropped because the item went
		-- elsewhere -- are dimmed rather than hidden. The log is still the
		-- record of what happened, which is the point when a result is
		-- disputed; it just stops asking for attention.
		local settled = entry.delivered or entry.dismissed
		local itemColour = settled and "|cff666666" or (colour and ("|c" .. colour) or "")

		head.left:SetText("|cff888888" .. (open and "-" or "+") .. "|r "
			.. itemColour .. fitted .. ((itemColour ~= "") and "|r" or ""))

		if entry.tie then
			head.who:SetText("")
			head.tail:SetText("|cffff8800tie " .. (entry.winnerRoll or "?") .. "|r")
		elseif entry.winner then
			-- Fitted plain, then recoloured: a long name would otherwise wrap
			-- and push the row below out of line.
			local shown = UI:FitText(head.who, entry.winner, COL_WHO)
			head.who:SetText(settled and ("|cff666666" .. shown .. "|r")
				or Data:ColorName(shown))

			-- "dropped" rather than the roll, so a write-off is never mistaken
			-- for a delivery when someone reads the log back.
			head.tail:SetText(entry.dismissed and "|cff666666dropped|r"
				or ((settled and "|cff666666" or "|cffffcc00")
					.. (entry.winnerRoll or "?") .. "|r"))
		else
			head.who:SetText("")
			head.tail:SetText("|cff888888no rolls|r")
		end

		-- Collapsed by default: the item and who won it is the answer most of
		-- the time, and the full field is one click away when it is disputed.
		if open then
			for _, roll in ipairs(entry.rolls or {}) do
				local line = NextLine()
				local fittedName = UI:FitText(line.left, "    " .. roll.name, LEFT_MAX)

				-- Refitted plain, then recoloured: the class colour is applied
				-- to the name only, and indentation must survive the fit.
				line.left:SetText("    " .. Data:ColorName(
					string.sub(fittedName, 5)))
				line.who:SetText("|cffffffff" .. roll.roll .. "|r")
				line.tail:SetText(SRT.RollTracker:RollTag(roll))
			end
			y = y - ENTRY_GAP
		end
	  end
	end

	for i = used + 1, #f.lines do
		f.lines[i]:Hide()
	end

	if shown == 0 then
		if #history == 0 then
			f.emptyText:SetText("|cff888888No rolls recorded yet.|r")
		else
			f.emptyText:SetText("|cff888888No results for '" .. needle .. "'.|r")
		end
		f.emptyText:Show()
	else
		f.emptyText:Hide()
	end

	f.content:SetHeight(math.abs(y) + 10)

	local counts = (needle == "") and ("(" .. #history .. ")")
		or ("(" .. shown .. "/" .. #history .. ")")

	local owed = #SRT.RollTracker:GetOwed()
	local owedText = (owed > 0) and ("  |cffff8800" .. owed .. " owed|r") or ""

	f.title:SetText("Roll History " .. counts .. owedText)
end

--- Hang the history off the right edge of the reserve list, so the two read as
--- one window and move together. With the list closed it stands on its own
--- saved position.
local function Dock(f)
	local host = SRT.ListPanel:GetFrame()

	if host and host:IsShown() then
		f.docked = true
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", host, "TOPRIGHT", 3, 0)
	else
		f.docked = false
		UI:RestorePosition(f, "history", "CENTER", -200, 0)
	end
end

local function CreatePanel()
	if panel then return panel end

	local f = UI:CreatePanel("SoftReserveTrackerHistoryPanel", PANEL_WIDTH, PANEL_HEIGHT,
		"history", "CENTER", -200, 0)
	f.title:SetText("Roll History")
	UI:MakeEscapable(f)

	-- While docked the frame is anchored to the list panel, so letting it be
	-- dragged would silently tear it off. Drag the list to move both.
	f:SetScript("OnDragStart", function(self)
		if not self.docked then self:StartMoving() end
	end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		if not self.docked then UI:SavePosition(self, "history") end
	end)

	local searchBox = CreateFrame("EditBox", nil, f)
	UI:SetSize(searchBox, PANEL_WIDTH - 24, 22)
	searchBox:SetPoint("TOP", 0, -38)
	searchBox:SetFontObject(GameFontHighlightSmall)
	searchBox:SetAutoFocus(false)
	searchBox:SetTextInsets(8, 8, 0, 0)
	searchBox:SetBackdrop(UI.backdrop)
	searchBox:SetBackdropColor(0.05, 0.05, 0.05, 1)
	searchBox:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
	f.searchBox = searchBox

	local hint = searchBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("LEFT", 8, 0)
	hint:SetText("Search item, winner or roller...")

	local function UpdateHint()
		if searchBox:GetText() == "" and not searchBox:HasFocus() then
			hint:Show()
		else
			hint:Hide()
		end
	end

	searchBox:SetScript("OnEditFocusGained", UpdateHint)
	searchBox:SetScript("OnEditFocusLost", UpdateHint)
	searchBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	searchBox:SetScript("OnEscapePressed", function(self)
		self:SetText("")
		self:ClearFocus()
	end)
	searchBox:SetScript("OnTextChanged", function()
		UpdateHint()
		UpdateList()
	end)

	-- The item tooltip used to carry this hint; with tooltips gone it needs a
	-- line of its own, or right-click is undiscoverable.
	local hintLine = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hintLine:SetPoint("TOP", 0, -64)
	hintLine:SetText("left-click for rolls  .  right-click: delivered / undo")

	local sf = CreateFrame("ScrollFrame", "SoftReserveTrackerHistoryScroll", f,
		"UIPanelScrollFrameTemplate")
	sf:SetPoint("TOPLEFT", 12, -82)
	sf:SetPoint("BOTTOMRIGHT", -32, 38)

	local content = CreateFrame("Frame", nil, sf)
	UI:SetSize(content, LINE_WIDTH, 300)
	sf:SetScrollChild(content)
	f.content = content

	f.emptyText = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.emptyText:SetPoint("TOPLEFT", 4, -4)
	f.emptyText:SetText("|cff888888No rolls recorded yet.|r")
	f.emptyText:Hide()

	f.lines = {}

	local btnClear = UI:CreateFlatButton(f, "Clear", 90, 20)
	btnClear:SetPoint("BOTTOMLEFT", 12, 10)
	btnClear:SetScript("OnClick", function()
		SRT.RollTracker:ClearHistory()
		SRT:Print("Roll history cleared.")
	end)

	local btnDeliver = UI:CreateFlatButton(f, "Deliveries", 90, 20)
	btnDeliver:SetPoint("BOTTOM", 0, 10)
	btnDeliver:SetScript("OnClick", function() SRT.Trade:TogglePanel() end)

	local btnClose = UI:CreateFlatButton(f, "Close", 90, 20)
	btnClose:SetPoint("BOTTOMRIGHT", -12, 10)
	btnClose:SetScript("OnClick", function() f:Hide() end)

	panel = f
	return f
end

function HistoryPanel:Show()
	local f = CreatePanel()
	Dock(f)
	f.searchBox:SetText("")
	f.searchBox:ClearFocus()
	f:Show()
	UpdateList()
end

function HistoryPanel:Hide()
	if panel then panel:Hide() end
end

--- Called when the reserve list closes: only follow it down if attached to it.
function HistoryPanel:HideIfDocked()
	if panel and panel.docked then panel:Hide() end
end

function HistoryPanel:Toggle()
	if panel and panel:IsShown() then
		panel:Hide()
	else
		self:Show()
	end
end

-- Keep an open window current as rolls finish, including late rolls landing on
-- an entry that is already logged.
SRT:RegisterMessage("SR_HISTORY_CHANGED", function()
	if panel and panel:IsShown() then UpdateList() end
end)
