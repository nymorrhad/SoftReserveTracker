--[[--------------------------------------------------------------------------
    Soft Reserve Tracker -- Core

    Addon namespace, event dispatch, internal message bus, timers and saved
    variable initialisation.

    Ported from the "SR_tracker" WeakAura by Nymorr. See docs/port-map.md for
    the origin of every behaviour in this addon.

    3.3.5a notes:
      * No C_Timer -- SRT:After / SRT:Debounce are OnUpdate driven.
      * WeakAuras.ScanEvents is replaced by SRT:SendMessage / RegisterMessage.
      * RegisterEvent is wrapped in pcall so an event missing on an unpatched
        client cannot abort a module's load.
----------------------------------------------------------------------------]]

local ADDON_NAME = "SoftReserveTracker"

SoftReserveTracker = SoftReserveTracker or {}
local SRT = SoftReserveTracker

SRT.name    = ADDON_NAME
SRT.version = "1.0.0"

local PREFIX = "|cff00ffff[SR]|r "

-- ---------------------------------------------------------------------------
-- Output
-- ---------------------------------------------------------------------------

function SRT:Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

function SRT:Error(msg)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. "|cffff0000" .. tostring(msg) .. "|r")
end

function SRT:Debug(msg)
	if self.db and self.db.options and self.db.options.debug then
		DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. "|cff888888" .. tostring(msg) .. "|r")
	end
end

-- ---------------------------------------------------------------------------
-- Saved variable defaults
--
-- Every field is defaulted defensively: a nil entry must never error on first
-- login, and a DB written by an older version is filled in, never replaced.
-- ---------------------------------------------------------------------------

local defaults = {
	-- byID is canonical. The WeakAura aliased byName[name] to the *same* table
	-- as byID[id]; the saved-variable writer does not preserve shared table
	-- references, so names are kept as a lookup into byID instead.
	list = {
		byID    = {},   -- [itemID] = { "Player", "Player", ... }
		nameID  = {},   -- ["lowercase item name"] = itemID
		names   = {},   -- [itemID] = "Item Name As Imported"
		classes = {},   -- ["Player"] = "WARLOCK", for class colouring
	},
	options = {
		debug          = false,
		popupOnLoot    = true,   -- show the pop-up when a loot window has SR items
		popupOnRoll    = true,   -- show the pop-up on group-loot rolls
		autoReport     = false,  -- chat report of SR drops (WA had this coded but unused)
		reportCooldown = 10,
		trackRolls     = true,   -- watch for /roll results after announcing an item
		rollDuration   = 30,     -- seconds the roll window stays open
		announceWinner = true,   -- call the outcome in chat when the timer ends
		countdownWarnings = true, -- "rolling ends in N seconds" to the raid
		autoTieBreak      = true, -- a tie reopens the roll for the tied players
		-- Seconds before an announce in which an existing roll still counts.
		-- Off by default: announcing items back to back, it cannot tell a
		-- trailing roll for the last item from an eager one for the next.
		earlyRollWindow = 0,
		historyLimit    = 50,    -- rolls kept in the log
		autoFillTrade      = true,  -- drop owed items into an opened trade window
		autoMarkDelivered  = true,  -- mark the log when a trade completes
		glowOwed           = true,  -- highlight owed items in the bags
		consumeReserveOnWin = true, -- a won reserve is spent and leaves the list
		looseRolls          = true, -- gather rolls made with no item announced
	},
	minimap = {
		hide  = false,
		angle = 200,
	},
	bar = {
		hidden = false,   -- the on-screen List/Roll launcher
	},
	ui = {},                     -- per-frame saved positions
	history = {},                -- finished rolls, newest first, capped by historyLimit
}

local function CopyDefaults(src, dst)
	if type(dst) ~= "table" then dst = {} end
	for k, v in pairs(src) do
		if type(v) == "table" then
			dst[k] = CopyDefaults(v, dst[k])
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
	return dst
end

-- ---------------------------------------------------------------------------
-- Timers (no C_Timer on 3.3.5a)
-- ---------------------------------------------------------------------------

local timers = {}         -- ordered list of pending one-shot timers
local debounced = {}      -- [key] = timer, so it can be reset in place

local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(self)
	local now = GetTime()
	local i = 1
	while i <= #timers do
		local t = timers[i]
		if t.cancelled then
			table.remove(timers, i)
		elseif now >= t.at then
			table.remove(timers, i)
			if t.key then debounced[t.key] = nil end
			t.fn(t.arg)
		else
			i = i + 1
		end
	end
	if #timers == 0 then self:Hide() end
end)

--- Run fn(arg) once, delay seconds from now.
function SRT:After(delay, fn, arg)
	local t = { at = GetTime() + delay, fn = fn, arg = arg }
	table.insert(timers, t)
	driver:Show()
	return t
end

--- Like After, but a second call with the same key restarts the countdown
--- instead of queueing a second run. Used to batch bursts of events.
function SRT:Debounce(key, delay, fn, arg)
	local t = debounced[key]
	if t then
		t.at  = GetTime() + delay
		t.fn  = fn
		t.arg = arg
	else
		t = self:After(delay, fn, arg)
		t.key = key
		debounced[key] = t
	end
	driver:Show()
	return t
end

function SRT:CancelDebounce(key)
	local t = debounced[key]
	if t then
		t.cancelled = true
		debounced[key] = nil
	end
end

-- ---------------------------------------------------------------------------
-- Event dispatch
-- ---------------------------------------------------------------------------

local eventHandlers = {}

local eventFrame = CreateFrame("Frame", "SoftReserveTrackerFrame", UIParent)
eventFrame:SetScript("OnEvent", function(self, event, ...)
	local handlers = eventHandlers[event]
	if not handlers then return end
	for i = 1, #handlers do
		handlers[i](event, ...)
	end
end)

SRT.eventFrame = eventFrame

--- Register a handler called as fn(event, ...).
--- The RegisterEvent call is guarded: an event that does not exist on this
--- client leaves the handler dormant rather than erroring at load time.
function SRT:RegisterEvent(event, fn)
	if not eventHandlers[event] then
		eventHandlers[event] = {}
		local ok = pcall(eventFrame.RegisterEvent, eventFrame, event)
		if not ok then
			eventHandlers[event].unsupported = true
		end
	end
	table.insert(eventHandlers[event], fn)
	return not eventHandlers[event].unsupported
end

function SRT:IsEventSupported(event)
	return eventHandlers[event] and not eventHandlers[event].unsupported
end

-- ---------------------------------------------------------------------------
-- Internal message bus -- the stand-in for WeakAuras.ScanEvents
-- ---------------------------------------------------------------------------

local messageHandlers = {}

function SRT:RegisterMessage(message, fn)
	if not messageHandlers[message] then messageHandlers[message] = {} end
	table.insert(messageHandlers[message], fn)
end

function SRT:SendMessage(message, ...)
	local handlers = messageHandlers[message]
	if not handlers then return end
	for i = 1, #handlers do
		handlers[i](message, ...)
	end
end

-- ---------------------------------------------------------------------------
-- Module init callbacks
-- ---------------------------------------------------------------------------

local onLoad, onLogin = {}, {}

--- fn() runs once the saved variables are available.
function SRT:OnLoad(fn)
	if self.loaded then fn() else table.insert(onLoad, fn) end
end

--- fn() runs at PLAYER_LOGIN, once the UI exists.
function SRT:OnLogin(fn)
	if self.loggedIn then fn() else table.insert(onLogin, fn) end
end

-- ---------------------------------------------------------------------------
-- Hidden tooltip used to prime the client's item cache without disturbing
-- the real GameTooltip.
-- ---------------------------------------------------------------------------

local scanTooltip = CreateFrame("GameTooltip", "SoftReserveTrackerScanTooltip", nil, "GameTooltipTemplate")
scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")
SRT.scanTooltip = scanTooltip

--- Ask the server for an item the client has not cached yet. GetItemInfo will
--- start returning data a moment later; callers should schedule a refresh.
function SRT:RequestItemInfo(itemID)
	if not itemID then return end
	scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")
	pcall(scanTooltip.SetHyperlink, scanTooltip, "item:" .. itemID)
	scanTooltip:Hide()
end

-- ---------------------------------------------------------------------------
-- Bootstrap
-- ---------------------------------------------------------------------------

SRT:RegisterEvent("ADDON_LOADED", function(_, addon)
	if addon ~= ADDON_NAME then return end

	SoftReserveTrackerDB = CopyDefaults(defaults, SoftReserveTrackerDB)
	SRT.db = SoftReserveTrackerDB
	SRT.loaded = true

	for i = 1, #onLoad do onLoad[i]() end
	wipe(onLoad)
end)

SRT:RegisterEvent("PLAYER_LOGIN", function()
	SRT.loggedIn = true
	for i = 1, #onLogin do onLogin[i]() end
	wipe(onLogin)
end)
