--[[--------------------------------------------------------------------------
    Soft Reserve Tracker -- loot pop-up

    The window that appears when a loot source contains reserved items: one row
    per item with its icon, link, reservers and a Roll button.

    Ported from _G.WA_ShowSR_LootPopup in the WeakAura's main/init block.
    Changes from the original: the frame remembers where it was dragged to, and
    rows are recycled by index instead of leaking a new row per pop-up.
----------------------------------------------------------------------------]]

local SRT = SoftReserveTracker
local UI, Data = SRT.UI, SRT.Data

local Popup = {}
SRT.Popup = Popup

local ROW_HEIGHT   = 40
local ROW_SPACING  = 5
local FRAME_WIDTH  = 380

local frame

local function CreateRow(parent, index)
	local row = CreateFrame("Frame", nil, parent)
	UI:SetSize(row, FRAME_WIDTH - 20, ROW_HEIGHT)

	local iconFrame = CreateFrame("Frame", nil, row)
	UI:SetSize(iconFrame, 32, 32)
	iconFrame:SetPoint("LEFT", 5, 0)
	iconFrame:SetBackdrop(UI.backdrop)
	iconFrame:SetBackdropColor(0, 0, 0, 0)
	iconFrame:SetBackdropBorderColor(0, 0, 0, 1)

	row.icon = iconFrame:CreateTexture(nil, "OVERLAY")
	row.icon:SetAllPoints(iconFrame)
	row.icon:SetTexCoord(0.15, 0.85, 0.15, 0.85)

	-- A button over the icon so the item tooltip can be hovered.
	local hoverBtn = CreateFrame("Button", nil, row)
	hoverBtn:SetAllPoints(iconFrame)
	hoverBtn:SetScript("OnEnter", function(self)
		if row.itemLink then
			GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
			GameTooltip:SetHyperlink(row.itemLink)
			GameTooltip:Show()
		end
	end)
	hoverBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

	row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.text:SetPoint("LEFT", iconFrame, "RIGHT", 8, 0)
	row.text:SetJustifyH("LEFT")
	row.text:SetWidth(220)

	local btnAnnounce = UI:CreateFlatButton(row, "Roll", 75, 24)
	btnAnnounce:SetPoint("RIGHT", -5, 0)
	btnAnnounce:SetScript("OnClick", function()
		if row.itemLink then
			SRT:SendMessage("SR_ANNOUNCE_ITEM", row.itemLink)
		end
	end)
	row.announce = btnAnnounce

	return row
end

local function CreateFrameOnce()
	if frame then return frame end

	frame = UI:CreatePanel("SoftReserveTrackerPopup", FRAME_WIDTH, 100, "popup", "TOP", 0, -150)
	frame:SetBackdropColor(0.1, 0.1, 0.1, 0.95)
	frame.title:SetFontObject(GameFontHighlight)
	frame.title:ClearAllPoints()
	frame.title:SetPoint("TOP", 0, -10)
	frame.title:SetText("|cff00ffff[Soft Reserves]|r")

	UI:CreateCloseX(frame, frame)
	UI:CreateWatermark(frame, 5)
	UI:MakeEscapable(frame)

	frame.rows = {}
	frame:Hide()

	return frame
end

--- matches is an array of { link = itemLink, sr = "formatted names" }.
function Popup:Show(matches)
	if not matches or #matches == 0 then return end

	local f = CreateFrameOnce()

	for _, row in ipairs(f.rows) do
		row:Hide()
		row.itemLink = nil
	end

	local yOffset = -35

	for i, data in ipairs(matches) do
		local row = f.rows[i]
		if not row then
			row = CreateRow(f, i)
			f.rows[i] = row
		end

		local itemID = tonumber(string.match(data.link, "item:(%d+)"))
		local _, _, _, _, _, _, _, _, _, itemTexture = GetItemInfo(itemID or 0)

		row.itemLink = data.link
		row.icon:SetTexture(itemTexture or "Interface\\Icons\\INV_Misc_QuestionMark")
		row.text:SetText(data.link .. "\n|cffffcc00SR:|r " .. (data.srColored or data.sr))

		row:ClearAllPoints()
		row:SetPoint("TOP", 0, yOffset)
		row:Show()

		yOffset = yOffset - ROW_HEIGHT - ROW_SPACING
	end

	f:SetHeight(math.abs(yOffset) + 25)
	f:Show()
end

function Popup:Hide()
	if frame then frame:Hide() end
end

function Popup:IsShown()
	return frame and frame:IsShown()
end
