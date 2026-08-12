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

local PANEL_WIDTH, PANEL_HEIGHT = 340, 420
local LINE_HEIGHT  = 14
local LINE_WIDTH   = PANEL_WIDTH - 56
local ENTRY_GAP    = 5

local panel

local function CreateLine(parent)
	local line = CreateFrame("Button", nil, parent)
	UI:SetSize(line, LINE_WIDTH, LINE_HEIGHT)

	line.left = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	line.left:SetPoint("LEFT", 0, 0)
	line.left:SetJustifyH("LEFT")
	line.left:SetWidth(LINE_WIDTH - 92)

	line.right = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	line.right:SetPoint("RIGHT", 0, 0)
	line.right:SetJustifyH("RIGHT")
	line.right:SetWidth(90)

	-- Only entry headers carry an item link; roll lines leave it nil.
	line:SetScript("OnEnter", function(self)
		if self.itemLink then
			GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
			GameTooltip:SetHyperlink(self.itemLink)
			GameTooltip:Show()
		end
	end)
	line:SetScript("OnLeave", function() GameTooltip:Hide() end)

	return line
end

local function UpdateList()
	local f = panel
	if not f then return end

	local history = SRT.RollTracker:GetHistory()
	local y, used = -4, 0

	local function NextLine()
		used = used + 1
		local line = f.lines[used]
		if not line then
			line = CreateLine(f.content)
			f.lines[used] = line
		end
		line.itemLink = nil
		line:ClearAllPoints()
		line:SetPoint("TOPLEFT", f.content, "TOPLEFT", 4, y)
		line:Show()
		y = y - LINE_HEIGHT
		return line
	end

	for _, entry in ipairs(history) do
		local head = NextLine()
		head.itemLink = entry.link
		head.left:SetText(entry.link or "?")

		if entry.tie then
			head.right:SetText("|cffff8800tie " .. (entry.winnerRoll or "?") .. "|r")
		elseif entry.winner then
			head.right:SetText(Data:ColorName(entry.winner)
				.. " |cffffcc00" .. (entry.winnerRoll or "?") .. "|r")
		else
			head.right:SetText("|cff888888no rolls|r")
		end

		for _, roll in ipairs(entry.rolls or {}) do
			local line = NextLine()
			line.left:SetText("    " .. Data:ColorName(roll.name))
			line.right:SetText("|cffffffff" .. roll.roll .. "|r  "
				.. SRT.RollTracker:RollTag(roll))
		end

		y = y - ENTRY_GAP
	end

	for i = used + 1, #f.lines do
		f.lines[i]:Hide()
	end

	if #history == 0 then
		f.emptyText:Show()
	else
		f.emptyText:Hide()
	end

	f.content:SetHeight(math.abs(y) + 10)
	f.title:SetText("Roll History (" .. #history .. ")")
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

	local sf = CreateFrame("ScrollFrame", "SoftReserveTrackerHistoryScroll", f,
		"UIPanelScrollFrameTemplate")
	sf:SetPoint("TOPLEFT", 12, -40)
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

	local btnClose = UI:CreateFlatButton(f, "Close", 90, 20)
	btnClose:SetPoint("BOTTOMRIGHT", -12, 10)
	btnClose:SetScript("OnClick", function() f:Hide() end)

	panel = f
	return f
end

function HistoryPanel:Show()
	local f = CreatePanel()
	Dock(f)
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
