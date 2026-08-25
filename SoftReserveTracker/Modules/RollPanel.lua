--[[--------------------------------------------------------------------------
    Soft Reserve Tracker -- manual roll panel

    A small box you drop an item into (or shift-click a link into) and press
    "Announce" to call the roll in chat. Carries the roll timer setting, and
    the roll list attaches underneath it.

    Ported from visual_buttons/RollSR/actions in the WeakAura.
    Changes from the original: shift-clicking an item link anywhere in the UI
    fills the box while it has focus, the roll duration is editable here, and
    the layout is trimmed to match the roll list it docks to.
----------------------------------------------------------------------------]]

local SRT = SoftReserveTracker
local UI = SRT.UI

local RollPanel = {}
SRT.RollPanel = RollPanel

-- Width matches the roll list that docks beneath it, so the two read as one.
local PANEL_WIDTH, PANEL_HEIGHT = 260, 70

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

local function RollDuration()
	return (SRT.db and SRT.db.options.rollDuration) or 30
end

local function RollInProgress()
	return SRT.RollTracker and SRT.RollTracker:IsRunning()
end

--- The roll list docks to this panel, so closing it during a roll would strand
--- the list against a hidden anchor and hide the item being rolled for. Held
--- open until the roll ends, same rule as the list itself.
local function TryClose(f)
	if RollInProgress() then
		SRT:Print("Finish the roll first, or |cffffcc00/sr cancel|r to abandon it.")
		return false
	end
	f:Hide()
	return true
end

local function CreatePanel()
	if panel then return panel end

	local f = UI:CreatePanel("SoftReserveTrackerRollPanel", PANEL_WIDTH, PANEL_HEIGHT,
		"roll", "CENTER", 0, 0)

	-- No title bar: the box is self-explanatory and the space is better spent.
	f.title:SetText("")
	UI:MakeEscapable(f)

	-- Item box ------------------------------------------------------------
	local eb = CreateFrame("EditBox", "SoftReserveTrackerRollEditBox", f)
	UI:SetSize(eb, PANEL_WIDTH - 16, 22)
	eb:SetPoint("TOP", 0, -8)
	eb:SetAutoFocus(false)
	eb:SetFontObject(ChatFontNormal)
	eb:SetTextInsets(5, 5, 0, 0)
	eb:SetBackdrop(UI.backdrop)
	eb:SetBackdropColor(0.05, 0.05, 0.05, 1)
	eb:SetBackdropBorderColor(0, 0, 0, 1)
	editBox = eb

	local hint = eb:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("LEFT", 7, 0)
	hint:SetText("drop or shift-click an item")

	local function UpdateHint()
		if eb:GetText() == "" and not eb:HasFocus() then hint:Show() else hint:Hide() end
	end

	eb:SetScript("OnEditFocusGained", UpdateHint)
	eb:SetScript("OnEditFocusLost", UpdateHint)
	eb:SetScript("OnTextChanged", UpdateHint)

	eb:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
		TryClose(f)
	end)
	eb:SetScript("OnEnterPressed", function() RollPanel:Announce() end)

	f:SetScript("OnReceiveDrag", DropItem)
	eb:SetScript("OnReceiveDrag", DropItem)
	eb:SetScript("OnMouseUp", DropItem)

	-- Roll timer ----------------------------------------------------------
	local timerBox = CreateFrame("EditBox", nil, f)
	UI:SetSize(timerBox, 30, 18)
	timerBox:SetPoint("BOTTOMLEFT", 8, 8)
	timerBox:SetAutoFocus(false)
	timerBox:SetNumeric(true)
	timerBox:SetMaxLetters(3)
	timerBox:SetJustifyH("CENTER")
	timerBox:SetFontObject(GameFontHighlightSmall)
	timerBox:SetBackdrop(UI.backdrop)
	timerBox:SetBackdropColor(0.05, 0.05, 0.05, 1)
	timerBox:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
	f.timerBox = timerBox

	local timerLabel = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	timerLabel:SetPoint("LEFT", timerBox, "RIGHT", 4, 0)
	timerLabel:SetText("sec")

	--- Accept the typed duration, or put back the stored one if it is junk.
	local function CommitTimer(self)
		local seconds = tonumber(self:GetText())
		if seconds and seconds >= 5 and seconds <= 300 then
			SRT.db.options.rollDuration = math.floor(seconds)
		end
		self:SetText(tostring(RollDuration()))
		self:ClearFocus()
	end

	timerBox:SetScript("OnEnterPressed", CommitTimer)
	timerBox:SetScript("OnEditFocusLost", CommitTimer)
	timerBox:SetScript("OnEscapePressed", function(self)
		self:SetText(tostring(RollDuration()))
		self:ClearFocus()
	end)

	-- Buttons -------------------------------------------------------------
	local btnClose = UI:CreateFlatButton(f, "Close", 60, 18)
	btnClose:SetPoint("BOTTOMRIGHT", -8, 8)
	btnClose:SetScript("OnClick", function() TryClose(f) end)

	local btnAnnounce = UI:CreateFlatButton(f, "Announce", 74, 18)
	btnAnnounce:SetPoint("BOTTOMRIGHT", btnClose, "BOTTOMLEFT", -6, 0)
	btnAnnounce:SetScript("OnClick", function() RollPanel:Announce() end)

	-- Clicking the panel body drops focus, matching the WeakAura.
	f:SetScript("OnMouseDown", function(self, button)
		if button == "LeftButton" then
			eb:ClearFocus()
			timerBox:ClearFocus()
		end
	end)

	HookLinkInsert()

	panel = f

	-- Catch-all behind TryClose: Escape via UISpecialFrames, another addon, a
	-- stray Hide(). Attached last so nothing during setup can trip it.
	f:SetScript("OnHide", function(self)
		if RollInProgress() then self:Show() end
	end)

	return f
end

--- The frame, so the roll list can dock to it. nil until first shown.
function RollPanel:GetFrame()
	return panel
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
	f.timerBox:SetText(tostring(RollDuration()))
	f:Show()
	if itemLink then editBox:SetText(itemLink) end
end

function RollPanel:Hide()
	if panel then TryClose(panel) end
end

function RollPanel:Toggle()
	if panel and panel:IsShown() then
		TryClose(panel)
	else
		self:Show()
	end
end
