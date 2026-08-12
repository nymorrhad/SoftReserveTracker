--[[--------------------------------------------------------------------------
    Soft Reserve Tracker -- launcher bar

    A small movable bar with the two buttons that matter mid-raid: the reserve
    list and the roll announcer. Toggled with /sr show and /sr hide.

    This is the closest addon equivalent of the WeakAura's two always-active
    icon regions (visual_buttons/List and visual_buttons/RollSR), which sat on
    screen for exactly this purpose.

    The bar is draggable from anywhere on it, buttons included: a 6px margin is
    not a grab handle anyone can reliably hit, so the buttons forward their drag
    to the frame.
----------------------------------------------------------------------------]]

local SRT = SoftReserveTracker
local UI = SRT.UI

local Launcher = {}
SRT.Launcher = Launcher

local BAR_WIDTH, BAR_HEIGHT = 212, 34
local BUTTON_WIDTH, BUTTON_HEIGHT = 64, 24

local bar

--- Make `button` drag the bar and right-click dismiss it.
local function WireButton(f, button, tooltipTitle, tooltipLine)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")

	button:SetScript("OnDragStart", function() f:StartMoving() end)
	button:SetScript("OnDragStop", function()
		f:StopMovingOrSizing()
		UI:SavePosition(f, "bar")
	end)

	-- CreateFlatButton already uses OnEnter/OnLeave for its hover shading, so
	-- the tooltip hooks have to keep doing that work too.
	local onEnter = button:GetScript("OnEnter")
	local onLeave = button:GetScript("OnLeave")

	button:SetScript("OnEnter", function(self)
		if onEnter then onEnter(self) end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(tooltipTitle)
		GameTooltip:AddLine(tooltipLine, 1, 1, 1)
		GameTooltip:AddLine("|cff888888Drag to move. Right-click to hide.|r", 1, 1, 1)
		GameTooltip:Show()
	end)

	button:SetScript("OnLeave", function(self)
		if onLeave then onLeave(self) end
		GameTooltip:Hide()
	end)
end

local function CreateBar()
	if bar then return bar end

	local f = CreateFrame("Frame", "SoftReserveTrackerBar", UIParent)
	UI:SetSize(f, BAR_WIDTH, BAR_HEIGHT)
	f:SetFrameStrata("MEDIUM")
	f:SetBackdrop(UI.backdrop)
	f:SetBackdropColor(0.1, 0.1, 0.1, 0.9)
	f:SetBackdropBorderColor(0, 0, 0, 1)
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		UI:SavePosition(self, "bar")
	end)

	UI:RestorePosition(f, "bar", "CENTER", 0, -200)

	local btnList = UI:CreateFlatButton(f, "List", BUTTON_WIDTH, BUTTON_HEIGHT)
	btnList:SetPoint("LEFT", 6, 0)
	btnList:SetScript("OnClick", function(_, mouseButton)
		if mouseButton == "RightButton" then
			Launcher:Hide()
		else
			SRT.ListPanel:Toggle()
		end
	end)
	WireButton(f, btnList, "Soft Reserves", "Open the reserve list")

	local btnRoll = UI:CreateFlatButton(f, "Roll", BUTTON_WIDTH, BUTTON_HEIGHT)
	btnRoll:SetPoint("CENTER", 0, 0)
	btnRoll:SetScript("OnClick", function(_, mouseButton)
		if mouseButton == "RightButton" then
			Launcher:Hide()
		else
			SRT.RollPanel:Toggle()
		end
	end)
	WireButton(f, btnRoll, "Soft Reserves", "Announce a roll")

	local btnDeliver = UI:CreateFlatButton(f, "Deliver", BUTTON_WIDTH, BUTTON_HEIGHT)
	btnDeliver:SetPoint("RIGHT", -6, 0)
	btnDeliver:SetScript("OnClick", function(_, mouseButton)
		if mouseButton == "RightButton" then
			Launcher:Hide()
		else
			SRT.Trade:TogglePanel()
		end
	end)
	WireButton(f, btnDeliver, "Soft Reserves", "Items still owed")

	bar = f
	return f
end

function Launcher:Show()
	SRT.db.bar.hidden = false
	CreateBar():Show()
end

function Launcher:Hide()
	SRT.db.bar.hidden = true
	if bar then bar:Hide() end
end

--- Returns true when the bar ends up visible.
function Launcher:Toggle()
	if SRT.db.bar.hidden then self:Show() else self:Hide() end
	return not SRT.db.bar.hidden
end

function Launcher:IsShown()
	return (bar and bar:IsShown()) and true or false
end

SRT:OnLogin(function()
	CreateBar()
	if SRT.db.bar.hidden then bar:Hide() end
end)
