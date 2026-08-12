--[[--------------------------------------------------------------------------
    Soft Reserve Tracker -- shared UI helpers

    The flat backdrop and the flat button factory are lifted verbatim from the
    WeakAura (they are repeated in three of its custom-code blocks); everything
    here exists so the three panels can share one copy.

    3.3.5a notes:
      * SetWidth/SetHeight are used rather than SetSize, which is not present
        on every 3.3.5 build.
      * SetBackdrop is a native frame method on this client (it only became a
        mixin in Shadowlands), so no BackdropTemplate is involved.
----------------------------------------------------------------------------]]

local SRT = SoftReserveTracker
local UI = {}
SRT.UI = UI

UI.backdrop = {
	bgFile   = "Interface\\ChatFrame\\ChatFrameBackground",
	edgeFile = "Interface\\ChatFrame\\ChatFrameBackground",
	tile = false, tileSize = 0, edgeSize = 1,
	insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

--- Frames are sized through this so a client without SetSize still works.
function UI:SetSize(frame, width, height)
	frame:SetWidth(width)
	frame:SetHeight(height)
end

-- ---------------------------------------------------------------------------
-- Position persistence
-- ---------------------------------------------------------------------------

function UI:SavePosition(frame, key)
	if not key or not SRT.db then return end
	local point, _, relPoint, x, y = frame:GetPoint()
	if not point then return end
	SRT.db.ui[key] = { point = point, relPoint = relPoint, x = x, y = y }
end

--- Restore a saved position, falling back to the supplied default anchor.
function UI:RestorePosition(frame, key, defPoint, defX, defY)
	local pos = key and SRT.db and SRT.db.ui[key]
	frame:ClearAllPoints()
	if pos then
		frame:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x, pos.y)
	else
		frame:SetPoint(defPoint or "CENTER", UIParent, defPoint or "CENTER", defX or 0, defY or 0)
	end
end

-- ---------------------------------------------------------------------------
-- Widgets
-- ---------------------------------------------------------------------------

--- `template` is optional, for buttons that need a secure template. The styling
--- scripts below are all insecure and cosmetic, so they coexist with one.
function UI:CreateFlatButton(parent, text, width, height, template)
	local btn = CreateFrame("Button", nil, parent, template)
	self:SetSize(btn, width, height)
	btn:SetBackdrop(self.backdrop)
	btn:SetBackdropColor(0.15, 0.15, 0.15, 1)
	btn:SetBackdropBorderColor(0, 0, 0, 1)

	local btnText = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	btnText:SetPoint("CENTER", 0, 0)
	btnText:SetText(text)
	btn:SetFontString(btnText)
	btn.text = btnText

	btn:SetScript("OnEnter",     function(self) self:SetBackdropColor(0.30, 0.30, 0.30, 1) end)
	btn:SetScript("OnLeave",     function(self) self:SetBackdropColor(0.15, 0.15, 0.15, 1) end)
	btn:SetScript("OnMouseDown", function(self) self:SetBackdropColor(0.05, 0.05, 0.05, 1) end)
	btn:SetScript("OnMouseUp",   function(self) self:SetBackdropColor(0.30, 0.30, 0.30, 1) end)

	return btn
end

--- A small "X" in the top-right corner.
function UI:CreateCloseX(parent, target)
	target = target or parent
	local btn = CreateFrame("Button", nil, parent)
	self:SetSize(btn, 20, 20)
	btn:SetPoint("TOPRIGHT", -5, -5)

	local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	txt:SetPoint("CENTER")
	txt:SetText("X")

	btn:SetScript("OnClick", function() target:Hide() end)
	btn:SetScript("OnEnter", function() txt:SetTextColor(1, 0, 0) end)
	btn:SetScript("OnLeave", function() txt:SetTextColor(1, 1, 1) end)

	return btn
end

--- Shorten `text` until it fits `maxWidth`, appending an ellipsis.
---
--- `fs` must have no width set: a FontString with a width wraps onto a second
--- line rather than overflowing, and GetStringWidth then reports the wrapped
--- width. Wrapping inside a fixed-height row is what makes long names collide
--- with the row beneath them.
---
--- Pass plain text, not an item link -- colour codes are zero width, but
--- cutting through a |H...|h escape corrupts it. Colour the result afterwards.
function UI:FitText(fs, text, maxWidth)
	fs:SetText(text)
	if fs:GetStringWidth() <= maxWidth then return text end

	local low, high = 1, string.len(text)
	while low < high do
		local mid = math.floor((low + high + 1) / 2)
		fs:SetText(string.sub(text, 1, mid) .. "...")
		if fs:GetStringWidth() <= maxWidth then
			low = mid
		else
			high = mid - 1
		end
	end

	return string.sub(text, 1, low) .. "..."
end

--- The credit the WeakAura carried on each of its panels.
function UI:CreateWatermark(parent, yOffset)
	local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	fs:SetPoint("BOTTOM", 0, yOffset or 5)
	fs:SetText("by Nymorr")
	fs:SetTextColor(0.4, 0.4, 0.4, 0.6)
	return fs
end

--- A movable, dark, flat-bordered dialog. `posKey` persists its position.
function UI:CreatePanel(name, width, height, posKey, defPoint, defX, defY)
	local f = CreateFrame("Frame", name, UIParent)
	self:SetSize(f, width, height)
	f:SetFrameStrata("DIALOG")
	f:SetBackdrop(self.backdrop)
	f:SetBackdropColor(0.1, 0.1, 0.1, 0.9)
	f:SetBackdropBorderColor(0, 0, 0, 1)
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		UI:SavePosition(self, posKey)
	end)

	self:RestorePosition(f, posKey, defPoint, defX, defY)

	f.title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	f.title:SetPoint("TOP", 0, -15)

	return f
end

--- Escape closes any panel registered here, the way the stock UI behaves.
function UI:MakeEscapable(frame)
	if not frame:GetName() then return end
	tinsert(UISpecialFrames, frame:GetName())
end
