--[[--------------------------------------------------------------------------
    Soft Reserve Tracker -- minimap button

    Replaces the WeakAura's two always-active icon regions (visual_buttons/List
    and visual_buttons/RollSR), which existed only to be clicked. One minimap
    button carries both: left-click opens the list, right-click the roll panel.

    Written without LibDBIcon so the addon stays dependency-free; the button is
    positioned by angle around the minimap and dragged the same way.
----------------------------------------------------------------------------]]

local SRT = SoftReserveTracker

local MinimapButton = {}
SRT.MinimapButton = MinimapButton

local RADIUS = 80
local button

local function UpdatePosition()
	if not button then return end
	local angle = math.rad(SRT.db.minimap.angle or 200)
	button:SetPoint("CENTER", Minimap, "CENTER",
		RADIUS * math.cos(angle),
		RADIUS * math.sin(angle))
end

local function OnDragUpdate(self)
	local mx, my = Minimap:GetCenter()
	local cx, cy = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()

	cx, cy = cx / scale, cy / scale
	SRT.db.minimap.angle = math.deg(math.atan2(cy - my, cx - mx))
	UpdatePosition()
end

local function CreateButton()
	if button then return button end

	button = CreateFrame("Button", "SoftReserveTrackerMinimapButton", Minimap)
	button:SetWidth(31)
	button:SetHeight(31)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")
	button:SetMovable(true)

	local icon = button:CreateTexture(nil, "BACKGROUND")
	icon:SetWidth(20)
	icon:SetHeight(20)
	icon:SetTexture("Interface\\Icons\\INV_Misc_Note_02")
	icon:SetPoint("TOPLEFT", 7, -5)

	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetWidth(53)
	border:SetHeight(53)
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	border:SetPoint("TOPLEFT", 0, 0)

	button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	button:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", OnDragUpdate)
	end)
	button:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
	end)

	button:SetScript("OnClick", function(self, mouseButton)
		if mouseButton == "RightButton" then
			SRT.RollPanel:Toggle()
		else
			SRT.ListPanel:Toggle()
		end
	end)

	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine("Soft Reserve Tracker")
		GameTooltip:AddLine("|cffffffffLeft-click:|r reserve list", 1, 1, 1)
		GameTooltip:AddLine("|cffffffffRight-click:|r announce a roll", 1, 1, 1)
		GameTooltip:AddLine("|cff888888Drag to move. /sr for commands.|r", 1, 1, 1)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)

	UpdatePosition()
	return button
end

function MinimapButton:Show()
	SRT.db.minimap.hide = false
	CreateButton():Show()
end

function MinimapButton:Hide()
	SRT.db.minimap.hide = true
	if button then button:Hide() end
end

function MinimapButton:Toggle()
	if SRT.db.minimap.hide then self:Show() else self:Hide() end
	return not SRT.db.minimap.hide
end

SRT:OnLogin(function()
	CreateButton()
	if SRT.db.minimap.hide then button:Hide() end
end)
