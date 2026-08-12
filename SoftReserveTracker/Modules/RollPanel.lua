--[[--------------------------------------------------------------------------
    Soft Reserve Tracker -- manual roll panel

    A small box you drop an item into (or shift-click a link into) and press
    "Announce SR" to call the roll in chat.

    Ported from visual_buttons/RollSR/actions in the WeakAura.
    Change from the original: shift-clicking an item link anywhere in the UI
    fills the box while it has focus, which the WeakAura could not do.
----------------------------------------------------------------------------]]

local SRT = SoftReserveTracker
local UI = SRT.UI

local RollPanel = {}
SRT.RollPanel = RollPanel

local panel, editBox

--- Pull an item off the cursor and into the edit box.
local function DropItem()
	local infoType, _, itemLink = GetCursorInfo()
	if infoType == "item" and itemLink then
		editBox:SetText(itemLink)
		editBox:ClearFocus()
		ClearCursor()
	end
end

-- Shift-clicking a link routes through ChatEdit_InsertLink, which only knows
-- about chat edit boxes. Wrapping it lets our box claim the link when focused.
-- hooksecurefunc cannot be used here: the hook has to return true to tell the
-- caller the link was consumed.
local function HookLinkInsert()
	if RollPanel.linkHooked or type(ChatEdit_InsertLink) ~= "function" then return end
	RollPanel.linkHooked = true

	local original = ChatEdit_InsertLink
	ChatEdit_InsertLink = function(link, ...)
		if link and editBox and editBox:IsVisible() and editBox:HasFocus() then
			editBox:SetText(link)
			return true
		end
		return original(link, ...)
	end
end

local function CreatePanel()
	if panel then return panel end

	local f = UI:CreatePanel("SoftReserveTrackerRollPanel", 300, 110, "roll", "CENTER", 0, 0)
	f.title:SetFontObject(GameFontHighlight)
	f.title:ClearAllPoints()
	f.title:SetPoint("TOP", 0, -10)
	f.title:SetText("Announce a Roll")
	UI:MakeEscapable(f)

	local eb = CreateFrame("EditBox", "SoftReserveTrackerRollEditBox", f)
	UI:SetSize(eb, 220, 25)
	eb:SetPoint("TOP", 0, -30)
	eb:SetAutoFocus(false)
	eb:SetFontObject("ChatFontNormal")
	eb:SetTextInsets(5, 5, 0, 0)
	eb:SetBackdrop(UI.backdrop)
	eb:SetBackdropColor(0.05, 0.05, 0.05, 1)
	eb:SetBackdropBorderColor(0, 0, 0, 1)
	editBox = eb

	eb:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
		f:Hide()
	end)
	eb:SetScript("OnEnterPressed", function(self)
		RollPanel:Announce()
	end)

	-- Clicking the panel body drops focus, matching the WeakAura.
	f:SetScript("OnMouseDown", function(self, button)
		if button == "LeftButton" then eb:ClearFocus() end
	end)

	f:SetScript("OnReceiveDrag", DropItem)
	eb:SetScript("OnReceiveDrag", DropItem)
	eb:SetScript("OnMouseUp", DropItem)

	local btnSR = UI:CreateFlatButton(f, "Announce SR", 100, 24)
	btnSR:SetPoint("BOTTOM", f, "BOTTOM", -55, 15)
	btnSR:SetScript("OnClick", function() RollPanel:Announce() end)

	local btnClose = UI:CreateFlatButton(f, "Close", 100, 24)
	btnClose:SetPoint("BOTTOM", f, "BOTTOM", 55, 15)
	btnClose:SetScript("OnClick", function() f:Hide() end)

	HookLinkInsert()

	panel = f
	return f
end

function RollPanel:Announce()
	if not editBox then return end
	local item = editBox:GetText()
	if item and item ~= "" then
		SRT:SendMessage("SR_ANNOUNCE_ITEM", item)
		editBox:SetText("")
		editBox:ClearFocus()
	end
end

function RollPanel:Show(itemLink)
	local f = CreatePanel()
	f:Show()
	if itemLink then editBox:SetText(itemLink) end
end

function RollPanel:Hide()
	if panel then panel:Hide() end
end

function RollPanel:Toggle()
	if panel and panel:IsShown() then
		panel:Hide()
	else
		self:Show()
	end
end
