--[[--------------------------------------------------------------------------
    Soft Reserve Tracker -- reserve list panel

    The browsable list of every reserved item, its search box, and the import
    sub-panel used to paste a reserve sheet in.

    Ported from visual_buttons/List/actions in the WeakAura.
    Changes from the original:
      * Import writes to the saved variables, so the list survives a reload.
      * Added Export, which renders the stored list back into the import
        format. It lives on /sr export rather than a third panel button.
      * GET_ITEM_INFO_RECEIVED does not exist on every 3.3.5 build, so the
        refresh it drove is backed by a retry timer, and uncached items are
        primed through a hidden tooltip instead of the visible GameTooltip.
----------------------------------------------------------------------------]]

local SRT = SoftReserveTracker
local UI, Data = SRT.UI, SRT.Data

local ListPanel = {}
SRT.ListPanel = ListPanel

local PANEL_WIDTH, PANEL_HEIGHT = 400, 480
local ROW_WIDTH   = 340
local MAX_REFRESH = 20      -- give the server ~10s to answer item queries

local IMPORT_HINT = "Paste the raid CSV export, header row included.\n"
	.. "|cff888888or: ItemName, ItemID, Player1, Player2|r"

local panel, pendingRefreshes

-- ---------------------------------------------------------------------------
-- List rendering
-- ---------------------------------------------------------------------------

local function CreateRow(parent)
	local row = CreateFrame("Button", nil, parent)
	row:SetWidth(ROW_WIDTH)
	row:SetHeight(32)

	local iconFrame = CreateFrame("Frame", nil, row)
	UI:SetSize(iconFrame, 32, 32)
	iconFrame:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
	iconFrame:SetBackdrop(UI.backdrop)
	iconFrame:SetBackdropColor(0, 0, 0, 0)
	iconFrame:SetBackdropBorderColor(0, 0, 0, 1)
	row.iconFrame = iconFrame

	row.icon = iconFrame:CreateTexture(nil, "OVERLAY")
	row.icon:SetAllPoints(iconFrame)
	row.icon:SetTexCoord(0.15, 0.85, 0.15, 0.85)

	row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.text:SetPoint("TOPLEFT", iconFrame, "TOPRIGHT", 5, 0)
	row.text:SetJustifyH("LEFT")
	row.text:SetJustifyV("TOP")
	row.text:SetWidth(300)

	row:SetScript("OnEnter", function(self)
		if self.itemLink then
			GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
			GameTooltip:SetHyperlink(self.itemLink)
			GameTooltip:Show()
		end
	end)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)

	return row
end

local function ScheduleRefresh()
	if pendingRefreshes and pendingRefreshes <= 0 then return end
	SRT:Debounce("listRefresh", 0.5, function()
		if panel and panel:IsShown() then
			pendingRefreshes = (pendingRefreshes or MAX_REFRESH) - 1
			panel.UpdateList(panel.searchBox:GetText())
		end
	end)
end

local function UpdateList(searchText)
	local f = panel
	if not f then return end

	searchText = searchText and string.lower(searchText) or ""

	for _, row in ipairs(f.rows) do
		row:Hide()
		row.itemLink = nil
	end

	local srList = Data:GetList()
	local displayCount, totalCount = 0, 0
	local yOffset = -5
	local uncached = false

	-- Stable ordering: the WeakAura iterated the hash directly, so the list
	-- shuffled on every refresh.
	local ids = {}
	for itemID in pairs(srList or {}) do table.insert(ids, itemID) end
	table.sort(ids)

	for _, itemID in ipairs(ids) do
		local players = srList[itemID]
		totalCount = totalCount + 1

		local itemName, itemLink, _, _, _, _, _, _, _, itemTexture = GetItemInfo(itemID)
		if not itemName then
			uncached = true
			SRT:RequestItemInfo(itemID)
			itemName = Data:GetName(itemID)
		end

		local displayItem     = itemLink or (itemName and ("|cffffffff" .. itemName .. "|r")) or ("Item ID: " .. itemID)
		local iconToDisplay   = itemTexture or "Interface\\Icons\\INV_Misc_QuestionMark"
		local searchItemName  = itemName and string.lower(itemName) or tostring(itemID)
		local formattedPlayers = Data:Format(players, true)
		-- Search runs against the uncoloured names: the colour escapes would
		-- otherwise let "|cff..." fragments match, and hide real matches.
		local searchPlayers    = Data:Format(players)

		local match = true
		if searchText ~= "" then
			local nameMatch   = string.find(searchItemName, searchText, 1, true)
			local playerMatch = string.find(string.lower(searchPlayers), searchText, 1, true)
			if not nameMatch and not playerMatch then match = false end
		end

		if match then
			displayCount = displayCount + 1

			local row = f.rows[displayCount]
			if not row then
				row = CreateRow(f.content)
				f.rows[displayCount] = row
			end

			row.itemLink = itemLink
			row.icon:SetTexture(iconToDisplay)
			row.text:SetText(displayItem .. "\n|cffccccccReserved by:|r " .. formattedPlayers .. "\n")

			local textHeight = row.text:GetStringHeight()
			row:SetHeight(math.max(32, textHeight) + 5)
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", f.content, "TOPLEFT", 5, yOffset)
			row:Show()

			yOffset = yOffset - row:GetHeight() - 5
		end
	end

	if displayCount == 0 then
		if totalCount == 0 then
			f.emptyText:SetText("|cff888888No data. Click 'Import' to add Soft Reserves.|r")
		else
			f.emptyText:SetText("|cff888888No results found for '" .. searchText .. "'.|r")
		end
		f.emptyText:Show()
	else
		f.emptyText:Hide()
	end

	f.content:SetHeight(math.abs(yOffset) + 20)

	if searchText == "" then
		f.title:SetText("Soft Reserves List (" .. totalCount .. " Items)")
	else
		f.title:SetText("Search Results (" .. displayCount .. "/" .. totalCount .. ")")
	end

	if uncached then ScheduleRefresh() end
end

-- ---------------------------------------------------------------------------
-- Import / export sub-panel
-- ---------------------------------------------------------------------------

local function CreateImportFrame(f)
	local importFrame = CreateFrame("Frame", nil, f)
	UI:SetSize(importFrame, 360, 300)
	importFrame:SetPoint("CENTER", f, "CENTER", 0, 0)
	importFrame:SetBackdrop(UI.backdrop)
	importFrame:SetBackdropColor(0.05, 0.05, 0.05, 0.98)
	importFrame:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
	importFrame:SetFrameLevel(f:GetFrameLevel() + 5)
	importFrame:EnableMouse(true)
	importFrame:Hide()

	local importTitle = importFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	importTitle:SetPoint("TOP", 0, -8)
	importTitle:SetJustifyH("CENTER")
	importTitle:SetText(IMPORT_HINT)
	importFrame.titleText = importTitle

	local importScroll = CreateFrame("ScrollFrame", "SoftReserveTrackerImportScroll", importFrame, "UIPanelScrollFrameTemplate")
	importScroll:SetPoint("TOPLEFT", 10, -48)
	importScroll:SetPoint("BOTTOMRIGHT", -30, 45)

	local importBox = CreateFrame("EditBox", nil, importScroll)
	importBox:SetMultiLine(true)
	importBox:SetMaxLetters(0)
	importBox:SetFontObject("ChatFontNormal")
	importBox:SetWidth(310)
	-- No SetHeight: a multi-line EditBox sizes itself to its text, and a fixed
	-- height would clip a long reserve sheet instead of scrolling it.
	importBox:SetAutoFocus(false)
	importBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	importScroll:SetScrollChild(importBox)
	importFrame.box = importBox

	local pasteHint = importBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	pasteHint:SetPoint("TOPLEFT", 5, -5)
	pasteHint:SetText("----- Click here to paste -----")
	pasteHint:SetTextColor(0.5, 0.5, 0.5, 0.8)

	local function UpdateHint()
		if importBox:GetText() == "" and not importBox:HasFocus() then
			pasteHint:Show()
		else
			pasteHint:Hide()
		end
	end

	importBox:SetScript("OnEditFocusGained", UpdateHint)
	importBox:SetScript("OnEditFocusLost", UpdateHint)
	importBox:SetScript("OnTextChanged", function()
		UpdateHint()
		importScroll:UpdateScrollChildRect()
	end)
	importScroll:EnableMouse(true)
	importScroll:SetScript("OnMouseDown", function() importBox:SetFocus() end)

	local btnSave = UI:CreateFlatButton(importFrame, "Save", 80, 24)
	btnSave:SetPoint("BOTTOMLEFT", 20, 10)
	btnSave:SetScript("OnClick", function()
		local items, reserves, bad, format = Data:Import(importBox:GetText())

		if format == "headerless" then
			-- Left open on purpose: the paste is still there to be fixed.
			SRT:Error("That looks like a CSV export with its header row missing.")
			SRT:Print("Include the |cffffcc00Item Name,Item ID,...|r line and import again.")
			return
		end

		importFrame:Hide()
		f.searchBox:SetText("")
		UpdateList("")

		if items > 0 then
			SRT:Print("Imported " .. items .. " item(s), " .. reserves .. " reserve(s)"
				.. (format == "csv" and " from the CSV export." or "."))
		else
			SRT:Error("Nothing imported -- the list is unchanged.")
			SRT:Print("Paste the CSV export with its header row, or use "
				.. "|cffffcc00ItemName, ItemID, Player1, Player2|r.")
		end

		if bad > 0 then
			SRT:Print("|cff888888" .. bad .. " line(s) skipped.|r")
		end
	end)

	local btnClear = UI:CreateFlatButton(importFrame, "Clear", 80, 24)
	btnClear:SetPoint("BOTTOM", importFrame, "BOTTOM", 0, 10)
	btnClear:SetScript("OnClick", function()
		importBox:SetText("")
		Data:Clear()
		f.searchBox:SetText("")
		UpdateList("")
		SRT:Print("Data cleared!")
	end)

	local btnCancel = UI:CreateFlatButton(importFrame, "Cancel", 80, 24)
	btnCancel:SetPoint("BOTTOMRIGHT", -20, 10)
	btnCancel:SetScript("OnClick", function() importFrame:Hide() end)

	return importFrame
end

-- ---------------------------------------------------------------------------
-- Panel
-- ---------------------------------------------------------------------------

local function CreatePanel()
	if panel then return panel end

	local f = UI:CreatePanel("SoftReserveTrackerListPanel", PANEL_WIDTH, PANEL_HEIGHT, "list", "CENTER", 200, 0)
	f.title:SetText("Soft Reserves List")
	UI:CreateWatermark(f, 45)
	UI:MakeEscapable(f)

	-- Search --------------------------------------------------------------
	local searchBox = CreateFrame("EditBox", nil, f)
	UI:SetSize(searchBox, 340, 24)
	searchBox:SetPoint("TOP", 0, -40)
	searchBox:SetFontObject("GameFontHighlight")
	searchBox:SetAutoFocus(false)
	searchBox:SetTextInsets(8, 8, 0, 0)
	searchBox:SetBackdrop(UI.backdrop)
	searchBox:SetBackdropColor(0.05, 0.05, 0.05, 1)
	searchBox:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
	f.searchBox = searchBox

	local hintText = searchBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	hintText:SetPoint("LEFT", 8, 0)
	hintText:SetText("Search item or player...")

	searchBox:SetScript("OnEditFocusGained", function() hintText:Hide() end)
	searchBox:SetScript("OnEditFocusLost", function(self)
		if self:GetText() == "" then hintText:Show() end
	end)
	searchBox:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
	searchBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	searchBox:SetScript("OnTextChanged", function(self, userInput)
		if userInput then UpdateList(self:GetText()) end
		if self:GetText() == "" and not self:HasFocus() then hintText:Show() else hintText:Hide() end
	end)

	-- Scrolling list ------------------------------------------------------
	local sf = CreateFrame("ScrollFrame", "SoftReserveTrackerListScroll", f, "UIPanelScrollFrameTemplate")
	sf:SetPoint("TOPLEFT", 15, -75)
	sf:SetPoint("BOTTOMRIGHT", -35, 65)

	local content = CreateFrame("Frame", nil, sf)
	UI:SetSize(content, 350, 400)
	sf:SetScrollChild(content)
	f.content = content

	f.emptyText = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	f.emptyText:SetPoint("TOPLEFT", 5, -5)
	f.emptyText:SetWidth(ROW_WIDTH)
	f.emptyText:SetJustifyH("LEFT")
	f.emptyText:Hide()

	f.rows = {}
	f.UpdateList = UpdateList

	-- Buttons -------------------------------------------------------------
	local importFrame = CreateImportFrame(f)
	f.importFrame = importFrame

	local btnImport = UI:CreateFlatButton(f, "Import", 90, 24)
	btnImport:SetPoint("BOTTOM", f, "BOTTOM", -100, 15)
	btnImport:SetScript("OnClick", function()
		importFrame.titleText:SetText(IMPORT_HINT)
		importFrame.box:SetText("")
		importFrame:Show()
	end)

	local btnHistory = UI:CreateFlatButton(f, "RHistory", 90, 24)
	btnHistory:SetPoint("BOTTOM", f, "BOTTOM", 0, 15)
	btnHistory:SetScript("OnClick", function() SRT.HistoryPanel:Toggle() end)

	local btnClose = UI:CreateFlatButton(f, "Close", 90, 24)
	btnClose:SetPoint("BOTTOM", f, "BOTTOM", 100, 15)
	btnClose:SetScript("OnClick", function() f:Hide() end)

	-- The history window hangs off this panel's edge, so it goes with it
	-- rather than being left anchored to something no longer on screen.
	f:SetScript("OnHide", function()
		if SRT.HistoryPanel then SRT.HistoryPanel:HideIfDocked() end
	end)

	-- Item cache ----------------------------------------------------------
	-- This event is missing on some 3.3.5 builds; the retry timer in
	-- ScheduleRefresh covers the panel either way.
	if pcall(f.RegisterEvent, f, "GET_ITEM_INFO_RECEIVED") then
		f:SetScript("OnEvent", function()
			if f:IsShown() then ScheduleRefresh() end
		end)
	end

	panel = f
	return f
end

function ListPanel:Show()
	local f = CreatePanel()
	pendingRefreshes = MAX_REFRESH
	f.searchBox:SetText("")
	f.searchBox:ClearFocus()
	f:Show()
	UpdateList("")
end

--- Open the list with the current reserves rendered into the paste box, ready
--- to be copied out. This used to be a third button on the panel; it lives on
--- /sr export now so the panel keeps just Import and Close.
function ListPanel:ShowExport()
	self:Show()

	local importFrame = panel.importFrame
	importFrame.titleText:SetText("Ctrl+C to copy, then Cancel.")
	importFrame.box:SetText(Data:Export())
	importFrame:Show()
	importFrame.box:SetFocus()
	importFrame.box:HighlightText()
end

--- The frame, so the history window can dock to it. nil until first shown.
function ListPanel:GetFrame()
	return panel
end

function ListPanel:Hide()
	if panel then panel:Hide() end
end

function ListPanel:Toggle()
	if panel and panel:IsShown() then
		panel:Hide()
	else
		self:Show()
	end
end

--- Keep an open list honest when the data changes underneath it.
SRT:RegisterMessage("SR_LIST_CHANGED", function()
	if panel and panel:IsShown() then
		pendingRefreshes = MAX_REFRESH
		UpdateList(panel.searchBox:GetText())
	end
end)
