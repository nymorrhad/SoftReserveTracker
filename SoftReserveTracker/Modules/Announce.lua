--[[--------------------------------------------------------------------------
    Soft Reserve Tracker -- chat announcements

    Ported from HasAnnouncePermissions / AnnounceDropReport and the
    WA_SR_COMMAND branch of the WeakAura's main trigger.

    3.3.5a notes:
      * Group size is GetNumRaidMembers / GetNumPartyMembers. GetNumGroupMembers
        and IsInRaid arrived in Cataclysm and do not exist here.
      * Rank is IsRaidLeader / IsRaidOfficer, not UnitIsGroupLeader.
      * RAID_WARNING is silently dropped by the server for a plain member, so
        the channel falls back to RAID unless the player is leader or assist.
----------------------------------------------------------------------------]]

local SRT = SoftReserveTracker
local Data = SRT.Data

local Announce = {}
SRT.Announce = Announce

-- ---------------------------------------------------------------------------
-- Group state
-- ---------------------------------------------------------------------------

local function inRaid()
	return GetNumRaidMembers and GetNumRaidMembers() > 0
end

local function inParty()
	return GetNumPartyMembers and GetNumPartyMembers() > 0
end

local function isLeaderOrAssist()
	return (IsRaidLeader and IsRaidLeader()) or (IsRaidOfficer and IsRaidOfficer()) or false
end

--- True when the player is the master looter.
--- The WeakAura only checked the party index; in a raid that return is nil and
--- the master looter's raid index comes back in the third value instead.
local function isMasterLooter()
	if not GetLootMethod then return false end

	local method, partyIndex, raidIndex = GetLootMethod()
	if method ~= "master" then return false end

	if partyIndex == 0 then return true end

	if raidIndex and GetRaidRosterInfo then
		local name = GetRaidRosterInfo(raidIndex)
		if name and name == UnitName("player") then return true end
	end

	return false
end

--- Solo players may always announce (there is nobody to spam). In a group it
--- takes leader, assistant or master looter.
function Announce:HasPermission()
	if not inRaid() and not inParty() then return true end
	return isLeaderOrAssist() or isMasterLooter()
end

-- ---------------------------------------------------------------------------
-- Channels
-- ---------------------------------------------------------------------------

--- warning=true asks for RAID_WARNING, which is downgraded to RAID when the
--- player lacks the rank to use it.
function Announce:GetChannel(warning)
	if inRaid() then
		if warning and isLeaderOrAssist() then return "RAID_WARNING" end
		return "RAID"
	elseif inParty() then
		return "PARTY"
	end
	return "SAY"
end

-- ---------------------------------------------------------------------------
-- Announcements
-- ---------------------------------------------------------------------------

--- "Roll: [Item] >> SR: Player" -- the WA_SR_COMMAND behaviour, fired by the
--- pop-up's per-item Roll button and by the manual roll panel.
function Announce:AnnounceItem(itemLink)
	if not itemLink or itemLink == "" then return false end

	if not self:HasPermission() then
		SRT:Error("You need to be Raid Leader, Assistant, or Master Looter to announce rolls.")
		return false
	end

	-- Refused before it reaches chat: announcing over a live roll would call
	-- for rolls on two items at once, and the second session would replace the
	-- first, throwing away the rolls already collected for it.
	local running = SRT.RollTracker and SRT.RollTracker:GetCurrentLink()
	if running then
		SRT:Error("A roll is still running for " .. running .. ".")
		SRT:Print("Wait for the timer, press |cffffcc00Finish|r, or |cffffcc00/sr cancel|r to abandon it.")
		return false
	end

	local players = Data:GetPlayersForLink(itemLink)

	local text = "Roll: " .. itemLink
	if players then
		text = text .. " >> SR: " .. Data:Format(players)
	end

	SendChatMessage(text, self:GetChannel(true))

	-- Announcing is what opens a roll session, so the results of the call can
	-- be collected. RollTracker decides whether it is enabled.
	SRT:SendMessage("SR_ROLL_STARTED", itemLink)

	return true
end

--- A one-shot summary of every reserved item in a loot window.
---
--- This is AnnounceDropReport from the WeakAura's main trigger. It was written
--- there but never called from any branch, so it never ran; here it is wired
--- to loot detection behind the autoReport option (off by default).
function Announce:ReportDrops(matches)
	if not matches or #matches == 0 then return false end
	if not self:HasPermission() then return false end

	local cooldown = (SRT.db and SRT.db.options.reportCooldown) or 10
	if self.lastReportTime and (GetTime() - self.lastReportTime < cooldown) then
		return false
	end
	self.lastReportTime = GetTime()

	local channel = self:GetChannel(false)

	SendChatMessage("--- SR Drop Report ---", channel)
	for _, match in ipairs(matches) do
		SendChatMessage(match.link .. " >> Reserved by: " .. match.sr, channel)
	end

	return true
end

-- The pop-up's Roll button and the manual panel both reach the announcer
-- through this message, which is what WeakAuras.ScanEvents("WA_SR_COMMAND")
-- did in the aura.
SRT:RegisterMessage("SR_ANNOUNCE_ITEM", function(_, itemLink)
	Announce:AnnounceItem(itemLink)
end)
