--[[--------------------------------------------------------------------------
    Soft Reserve Tracker -- roll tracking

    Announcing an item opens a roll session: a countdown, a live list of who
    rolled what, and a winner when time runs out. Finished rolls are kept in a
    log, which is what delivery tracking is built on.

    New in the addon -- the WeakAura announced rolls but never watched for the
    results.

    Rolls are ranked in tiers, highest roll winning inside the best occupied
    tier:

        1  reserved the item, rolled 1-100
        2  did not reserve it, rolled 1-100
        3  anyone, rolled 1-99

    so a reserver rolling 12 beats a non-reserver rolling 98. A reserver who
    rolls the 1-99 off-spec range is taken at their word and lands in tier 3.

    3.3.5a notes:
      * Rolls arrive as CHAT_MSG_SYSTEM text, not a structured event. The
        pattern is built from the RANDOM_ROLL_RESULT global so it follows the
        client's locale instead of assuming "%s rolls %d (%d-%d)" in English.
      * No C_Timer: the countdown runs off the panel's OnUpdate.
----------------------------------------------------------------------------]]

local SRT = SoftReserveTracker
local UI, Data = SRT.UI, SRT.Data

local RollTracker = {}
SRT.RollTracker = RollTracker

-- Laid out as columns under a header, in the compact style of the roll windows
-- people already know, kept in ElvUI's flat idiom: thin borders, dark fill, no
-- gradients. None of that addon's code is used -- only the arrangement, which
-- is a common one.
local PANEL_WIDTH = 260
local MAX_ROWS    = 10
local ROW_HEIGHT  = 13
local HEADER_SPACE, FOOTER_SPACE = 56, 30

local ROW_INSET   = 8                        -- row width is the panel less this
local COL_RANK    = 16                       -- "1."
local COL_ROLL    = 34
local COL_TAG     = 38

local RECENT_WINDOW = 60   -- seconds of roll buffer kept for back-filling

-- Seconds remaining at which the raid gets a heads-up.
local COUNTDOWN_MARKS = { 10, 5 }

-- How many reroll rounds before a tie is simply reported unresolved.
local MAX_TIE_ROUNDS = 3

local session       -- the roll in progress or just finished, or nil
local panel
local recentRolls = {}     -- every roll seen, session or not

-- ---------------------------------------------------------------------------
-- Parsing "<name> rolls <n> (<min>-<max>)"
-- ---------------------------------------------------------------------------

--- Turn the client's RANDOM_ROLL_RESULT format string into a Lua pattern:
--- escape every magic character, then turn the %s and %d directives into
--- captures. Doing it this way keeps the addon working on a non-English client.
local function BuildRollPattern()
	local fmt = RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)"
	fmt = string.gsub(fmt, "([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
	fmt = string.gsub(fmt, "%%%%s", "(.+)")
	fmt = string.gsub(fmt, "%%%%d", "(%%d+)")
	return fmt
end

local ROLL_PATTERN

--- Only a straight 1-100 or the 1-99 off-spec convention are understood.
--- Anything else is somebody rolling for their own reasons.
local function IsTrackedRange(low, high)
	return low == 1 and (high == 100 or high == 99)
end

-- ---------------------------------------------------------------------------
-- Session
-- ---------------------------------------------------------------------------

local function TierFor(isSR, high)
	if high == 100 then
		return isSR and 1 or 2
	end
	return 3
end

--- Only the current round's rolls decide anything. Earlier rounds stay on the
--- session so the log keeps the whole story.
local function CurrentRolls()
	if not session then return {} end

	local round = session.round or 1
	local out = {}
	for _, r in ipairs(session.rolls) do
		if (r.round or 1) == round then table.insert(out, r) end
	end
	return out
end

--- How many times this player may roll: once per reserve they hold on the
--- item, and once for everybody else. Reserving an item three times buys three
--- rolls, which is the whole point of reserving it more than once.
---
--- A reroll round is closed to everyone but the players who tied, and gives
--- them one roll each -- reserves already had their say in the round that tied.
local function AllowanceFor(key)
	if session.tieBreak then
		return session.tieBreak[key] and 1 or 0
	end

	local reserved = session.reservers[key] or 0
	return reserved > 0 and reserved or 1
end

--- Add a roll to the open session, up to the player's allowance. Rolls past it
--- are ignored, so nobody can keep rolling until they like the result.
--- Returns true when it was actually added.
local function AddToSession(name, roll, high, late)
	local key  = string.lower(name)
	local made = session.counts[key] or 0

	if made >= AllowanceFor(key) then return false end
	session.counts[key] = made + 1

	local srCount = session.reservers[key] or 0
	local isSR    = srCount > 0

	table.insert(session.rolls, {
		name    = name,
		roll    = roll,
		range   = high,
		isSR    = isSR,
		srCount = srCount,
		tier    = TierFor(isSR, high),
		late    = late or nil,
		round   = session.round or 1,
	})

	return true
end

local function SortRolls(rolls)
	table.sort(rolls, function(a, b)
		if (a.late or false) ~= (b.late or false) then return not a.late end
		if a.tier ~= b.tier then return a.tier < b.tier end
		if a.roll ~= b.roll then return a.roll > b.roll end
		return a.name < b.name
	end)
end

--- Best occupied tier, then highest roll inside it. Late rolls never count.
--- Returns winner, tied (tied always contains the winner).
local function DetermineWinner()
	local rolls = CurrentRolls()

	local bestTier
	for _, r in ipairs(rolls) do
		if not r.late and (not bestTier or r.tier < bestTier) then
			bestTier = r.tier
		end
	end
	if not bestTier then return nil, {} end

	local best, tied = nil, {}
	for _, r in ipairs(rolls) do
		if not r.late and r.tier == bestTier then
			if not best or r.roll > best.roll then
				best, tied = r, { r }
			elseif r.roll == best.roll then
				table.insert(tied, r)
			end
		end
	end

	-- A multi-reserve player can hold the top score twice over. That is one
	-- winner, not a tie, so collapse the list to distinct names.
	local seenName, unique = {}, {}
	for _, r in ipairs(tied) do
		local key = string.lower(r.name)
		if not seenName[key] then
			seenName[key] = true
			table.insert(unique, r)
		end
	end

	return best, unique
end

--- "Rolling ends in N seconds", to the raid.
--- Reopen the roll for the players who tied, and nobody else.
---
--- Saying "please reroll" and then listening for nothing was the gap: those
--- rerolls landed in the loose-roll window and never decided the item.
local function StartTieBreak(tied)
	session.round    = (session.round or 1) + 1
	session.tieBreak = {}
	for _, r in ipairs(tied) do
		session.tieBreak[string.lower(r.name)] = true
	end

	-- Fresh allowances and a fresh countdown for the new round.
	session.counts = {}
	session.warned = {}

	local duration = SRT.db.options.rollDuration or 30
	session.endsAt = GetTime() + duration
	for _, mark in ipairs(COUNTDOWN_MARKS) do
		if mark >= duration then session.warned[mark] = true end
	end

	return duration
end

local function AnnounceTieBreak(value, tied, seconds)
	local Announce = SRT.Announce
	if not Announce:HasPermission() then return end

	local names = {}
	for _, r in ipairs(tied) do table.insert(names, r.name) end

	-- Raid warning, like the original call: this is asking for rolls, not
	-- reporting a result.
	SendChatMessage("Tie on " .. value .. " for " .. session.link .. ": "
		.. table.concat(names, ", ") .. " -- reroll now, " .. seconds .. " seconds.",
		Announce:GetChannel(true))
end

local function AnnounceCountdown(seconds)
	local Announce = SRT.Announce
	if not Announce:HasPermission() then return end

	SendChatMessage("Rolling ends in " .. seconds .. " seconds",
		Announce:GetChannel(false))
end

--- The result goes to raid chat, never raid warning.
---
--- Other roll addons watch raid warning to decide a roll has been called, so
--- announcing the winner there pops their roll window open for the whole raid
--- every time an item is settled. The call to action is worth a warning; the
--- result is not.
local function AnnounceOutcome(winner, tied)
	local Announce = SRT.Announce
	if not Announce:HasPermission() then return end

	local channel = Announce:GetChannel(false)

	if not winner then
		-- Worth saying out loud: silence reads as "the call was missed".
		SendChatMessage("No rolls for " .. session.link .. ".", channel)
	elseif #tied > 1 then
		local names = {}
		for _, r in ipairs(tied) do table.insert(names, r.name) end
		SendChatMessage("Tie on " .. winner.roll .. " for " .. session.link
			.. ": " .. table.concat(names, ", ") .. " -- please reroll.", channel)
	else
		SendChatMessage(winner.name .. " wins " .. session.link
			.. " with " .. winner.roll .. (winner.isSR and " (SR)" or ""), channel)
	end
end

-- ---------------------------------------------------------------------------
-- History
-- ---------------------------------------------------------------------------

local function SnapshotRolls()
	local out = {}
	for _, r in ipairs(session.rolls) do
		table.insert(out, {
			name = r.name, roll = r.roll, tier = r.tier,
			range = r.range, isSR = r.isSR, srCount = r.srCount, late = r.late,
			round = r.round,
		})
	end
	return out
end

local function PushHistory()
	local db = SRT.db

	local entry = {
		link       = session.link,
		itemID     = session.itemID,
		time       = time(),
		winner     = session.winner and session.winner.name or nil,
		winnerRoll = session.winner and session.winner.roll or nil,
		winnerSR   = session.winner and session.winner.isSR or false,
		tie        = (session.tied and #session.tied > 1) or false,
		manual     = session.loose or nil,
		rolls      = SnapshotRolls(),
	}

	table.insert(db.history, 1, entry)

	local limit = db.options.historyLimit or 50
	while #db.history > limit do table.remove(db.history) end

	session.historyEntry = entry
	SRT:SendMessage("SR_HISTORY_CHANGED")
end

--- A roll that lands after the result is still worth logging.
local function RefreshHistoryRolls()
	local entry = session and session.historyEntry
	if not entry then return end
	entry.rolls = SnapshotRolls()
	SRT:SendMessage("SR_HISTORY_CHANGED")
end

function RollTracker:GetHistory()
	return SRT.db and SRT.db.history or {}
end

-- ---------------------------------------------------------------------------
-- Delivery
-- ---------------------------------------------------------------------------

--- Only a clean win can be owed to anyone. A tie is a call to reroll, not a
--- result, and an item nobody rolled for was never won.
---
--- Winning your own roll is not a delivery either: the item is already in your
--- bags, so it should never appear in the owed list or the deliveries window.
function RollTracker:IsDeliverable(entry)
	if not (entry and entry.winner and not entry.tie) then return false end

	-- A loose roll has no item behind it, so there is nothing to hand over.
	if not entry.itemID then return false end

	local player = UnitName("player")
	if player and string.lower(entry.winner) == string.lower(player) then
		return false
	end

	return true
end

function RollTracker:SetDelivered(entry, delivered)
	if not self:IsDeliverable(entry) then return false end

	if delivered then
		entry.delivered   = true
		entry.deliveredAt = time()
	else
		entry.delivered   = nil
		entry.deliveredAt = nil
	end

	SRT:SendMessage("SR_HISTORY_CHANGED")
	return true
end

function RollTracker:ToggleDelivered(entry)
	-- Anything already settled -- handed over or written off -- goes back to
	-- outstanding. This is the way back from a dismissal.
	if entry and (entry.delivered or entry.dismissed) then
		entry.delivered   = nil
		entry.deliveredAt = nil
		entry.dismissed   = nil
		SRT:SendMessage("SR_HISTORY_CHANGED")
		return true
	end

	return self:SetDelivered(entry, true)
end

--- Write an item off the outstanding list without claiming it was handed over.
---
--- It went to somebody else, the winner passed, or it was rolled on by mistake.
--- The log entry stays exactly as it was, because that record is the whole
--- point when a result is disputed later.
function RollTracker:Dismiss(entry)
	if not self:IsDeliverable(entry) then return false end

	entry.dismissed   = true
	entry.dismissedAt = time()

	SRT:SendMessage("SR_HISTORY_CHANGED")
	return true
end

--- Items that were won and have not been handed over yet, oldest first so the
--- longest-outstanding debt reads first.
function RollTracker:GetOwed()
	local owed = {}
	local history = self:GetHistory()

	for i = #history, 1, -1 do
		local entry = history[i]
		if self:IsDeliverable(entry)
			and not entry.delivered and not entry.dismissed
		then
			table.insert(owed, entry)
		end
	end

	return owed
end

function RollTracker:ClearHistory()
	if SRT.db then wipe(SRT.db.history) end
	SRT:SendMessage("SR_HISTORY_CHANGED")
end

-- ---------------------------------------------------------------------------
-- Panel
-- ---------------------------------------------------------------------------

--- One line of the list: place, who, what they rolled, and why it counts.
local function CreateRow(parent, index)
	local row = CreateFrame("Frame", nil, parent)
	UI:SetSize(row, PANEL_WIDTH - ROW_INSET * 2, ROW_HEIGHT)
	row:SetPoint("TOP", 0, -(HEADER_SPACE + (index - 1) * ROW_HEIGHT))

	row.rank = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.rank:SetPoint("LEFT", 0, 0)
	row.rank:SetJustifyH("RIGHT")
	row.rank:SetWidth(COL_RANK)

	row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.name:SetPoint("LEFT", row.rank, "RIGHT", 5, 0)
	row.name:SetJustifyH("LEFT")
	row.name:SetWidth(PANEL_WIDTH - ROW_INSET * 2 - COL_RANK - COL_ROLL - COL_TAG - 14)

	row.roll = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.roll:SetPoint("RIGHT", -(COL_TAG + 4), 0)
	row.roll:SetJustifyH("RIGHT")
	row.roll:SetWidth(COL_ROLL)

	-- Wide enough for "SRx3" and "late".
	row.tag = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.tag:SetPoint("RIGHT", 0, 0)
	row.tag:SetJustifyH("RIGHT")
	row.tag:SetWidth(COL_TAG)

	return row
end

--- Column labels and a hairline, so the numbers read as a table rather than a
--- run-on line. The rule is a plain 1px fill, which is what ElvUI uses.
local function CreateHeader(f)
	local head = CreateFrame("Frame", nil, f)
	UI:SetSize(head, PANEL_WIDTH - ROW_INSET * 2, 12)
	head:SetPoint("TOP", 0, -40)

	local function label(text, justify)
		local fs = head:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		fs:SetJustifyH(justify)
		fs:SetText(text)
		return fs
	end

	local who = label("PLAYER", "LEFT")
	who:SetPoint("LEFT", COL_RANK + 5, 0)

	local roll = label("ROLL", "RIGHT")
	roll:SetPoint("RIGHT", -(COL_TAG + 4), 0)
	roll:SetWidth(COL_ROLL)

	local rule = f:CreateTexture(nil, "ARTWORK")
	rule:SetTexture("Interface\Buttons\WHITE8X8")
	rule:SetVertexColor(1, 1, 1, 0.12)
	rule:SetHeight(1)
	rule:SetPoint("TOPLEFT", ROW_INSET, -52)
	rule:SetPoint("TOPRIGHT", -ROW_INSET, -52)

	return head
end

--- SR for a reserved main roll, the range for an off-spec roll, late for one
--- that arrived after the result.
local function TagFor(data)
	if data.late then return "|cff888888late|r" end
	if data.tier == 1 then
		-- SRx3 explains at a glance why that name appears three times.
		if data.srCount and data.srCount > 1 then
			return "|cff00ff00SRx" .. data.srCount .. "|r"
		end
		return "|cff00ff00SR|r"
	end
	if data.tier == 3 then return "|cff888888" .. (data.range or 99) .. "|r" end
	return ""
end

--- Shared with the history window so logged rolls read the same as live ones.
function RollTracker:RollTag(data)
	return TagFor(data)
end

--- Ends the roll while it runs, dismisses the result once it is over.
local function UpdateButtons()
	if session and session.loose then
		panel.btnAction.text:SetText("Log")
	elseif session and session.finished then
		panel.btnAction.text:SetText("Close")
	else
		panel.btnAction.text:SetText("Finish")
	end
end

local function UpdatePanel()
	if not panel or not session then return end

	UpdateButtons()
	panel.itemText:SetText(session.link or "|cff888888rolls with no item called|r")

	local rolls = CurrentRolls()

	if session.loose then
		panel.statusText:SetText(string.format(
			"|cffffcc00loose|r |cff888888. %d rolled . Log to keep them|r", #rolls))
	elseif session.finished then
		if session.winner and #session.tied > 1 then
			panel.statusText:SetText("|cffff8800tie on " .. session.winner.roll .. " -- reroll|r")
		elseif session.winner then
			panel.statusText:SetText(Data:ColorName(session.winner.name)
				.. " |cff00ff00wins with " .. session.winner.roll .. "|r")
		else
			panel.statusText:SetText("|cff888888no rolls|r")
		end
	else
		local left = math.max(0, session.endsAt - GetTime())

		-- A reroll round says so, and how many are still in it.
		local prefix = session.tieBreak
			and string.format("|cffff8800reroll|r |cff888888. %d in|r . ", #rolls)
			or ""

		panel.statusText:SetText(prefix
			.. string.format("|cffffcc00%.0fs|r |cff888888. %d rolled|r", left, #rolls))
	end

	SortRolls(rolls)

	for i = 1, MAX_ROWS do
		local data = rolls[i]
		local row = panel.rows[i]

		if data then
			if not row then
				row = CreateRow(panel, i)
				panel.rows[i] = row
			end
			row.rank:SetText(i .. ".")
			row.name:SetText(Data:ColorName(data.name))
			row.roll:SetText(tostring(data.roll))
			row.tag:SetText(TagFor(data))
			row:Show()
		elseif row then
			row:Hide()
		end
	end

	-- Only the top MAX_ROWS are drawn; the status line carries the true total.
	local shown = math.min(#rolls, MAX_ROWS)
	panel:SetHeight(HEADER_SPACE + math.max(shown, 1) * ROW_HEIGHT + FOOTER_SPACE)
end

local function OnUpdate()
	if not session or session.finished or session.loose then return end

	if GetTime() >= session.endsAt then
		RollTracker:Finish()
		return
	end

	if SRT.db.options.countdownWarnings then
		local left = session.endsAt - GetTime()
		for _, mark in ipairs(COUNTDOWN_MARKS) do
			if left <= mark and not session.warned[mark] then
				session.warned[mark] = true
				AnnounceCountdown(mark)
			end
		end
	end

	UpdatePanel()
end

--- Hang the roll list under the announce panel when that panel is open, so the
--- two read as one window and move together. Announcing from the loot pop-up
--- leaves the panel closed, and then the list stands on its own saved position.
local function Dock(f)
	local host = SRT.RollPanel:GetFrame()

	if host and host:IsShown() then
		f.docked = true
		f:ClearAllPoints()
		f:SetPoint("TOP", host, "BOTTOM", 0, -3)
	else
		f.docked = false
		UI:RestorePosition(f, "rolltracker", "CENTER", -260, 0)
	end
end

local function CreatePanel()
	if panel then return panel end

	local f = UI:CreatePanel("SoftReserveTrackerRollTracker", PANEL_WIDTH, 120,
		"rolltracker", "CENTER", -260, 0)

	-- Hidden before any OnHide handler exists. Start() sets the session before
	-- building the panel, so a setup-time Hide() with the handler already
	-- attached would cancel the roll that had just begun.
	f:Hide()

	-- No separate title: the item link is the heading.
	f.title:SetText("")
	UI:MakeEscapable(f)

	f.itemText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.itemText:SetPoint("TOPLEFT", 8, -8)
	f.itemText:SetWidth(PANEL_WIDTH - 16)
	f.itemText:SetJustifyH("LEFT")

	f.statusText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.statusText:SetPoint("TOPLEFT", 8, -24)
	f.statusText:SetWidth(PANEL_WIDTH - 16)
	f.statusText:SetJustifyH("LEFT")

	-- One button, because there are only ever two things to do here: end the
	-- roll, or dismiss the result. Abandoning a roll is deliberate enough to
	-- live on /sr cancel rather than sit next to Finish waiting to be misclicked.
	local btnAction = UI:CreateFlatButton(f, "Finish", 70, 18)
	btnAction:SetPoint("BOTTOMRIGHT", -8, 7)
	btnAction:SetScript("OnClick", function()
		if session and session.loose then
			RollTracker:LogLoose()
		elseif session and not session.finished then
			RollTracker:Finish()
		else
			RollTracker:Cancel()
		end
	end)
	f.btnAction = btnAction

	-- While docked the frame is anchored to the roll panel, so letting it be
	-- dragged would silently tear it off. Drag the roll panel to move both.
	f:SetScript("OnDragStart", function(self)
		if not self.docked then self:StartMoving() end
	end)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		if not self.docked then UI:SavePosition(self, "rolltracker") end
	end)

	CreateHeader(f)

	f:SetScript("OnUpdate", OnUpdate)
	f.rows = {}
	panel = f

	-- Attached last, so nothing during setup can trip it. A running roll owns
	-- the window: any close path -- Escape, another addon, a stray Hide() --
	-- is refused, because a countdown that keeps running out of sight would
	-- announce a winner over rolls nobody could see.
	f:SetScript("OnHide", function(self)
		-- A running roll owns the window; a loose collection does not, so it
		-- can be dismissed like any other frame.
		if session and not session.finished and not session.loose then
			self:Show()
		end
	end)

	return f
end

-- ---------------------------------------------------------------------------
-- Public
-- ---------------------------------------------------------------------------

--- Begin watching for rolls on an item that was just announced.
function RollTracker:Start(itemLink)
	if not SRT.db.options.trackRolls then return end
	if not itemLink or itemLink == "" then return end

	local players, itemID = Data:GetPlayersForLink(itemLink)

	-- Counted, not flagged: the reserve list repeats a name once per reserve,
	-- and that count is the player's roll allowance.
	local reservers = {}
	if players then
		for _, name in ipairs(players) do
			local key = string.lower(name)
			reservers[key] = (reservers[key] or 0) + 1
		end
	end

	if session and session.loose and #session.rolls > 0 then
		SRT:Print("|cff888888" .. #session.rolls
			.. " loose roll(s) cleared -- they were not for this item.|r")
	end

	session = {
		link      = itemLink,
		itemID    = itemID,
		reservers = reservers,   -- key -> number of reserves held
		reserved  = players ~= nil,
		rolls     = {},
		counts    = {},          -- key -> rolls made so far
		round     = 1,           -- rises with each reroll after a tie
		endsAt    = GetTime() + (SRT.db.options.rollDuration or 30),
		warned    = {},          -- countdown marks already called
	}

	-- A mark at or beyond the whole duration would fire immediately, so a 5
	-- second roll never announces "ends in 10 seconds".
	local duration = SRT.db.options.rollDuration or 30
	for _, mark in ipairs(COUNTDOWN_MARKS) do
		if mark >= duration then session.warned[mark] = true end
	end

	-- People sometimes roll a beat before the call goes out, and those rolls
	-- are already buffered. Taking them is opt-in and off by default: a loose
	-- roll is indistinguishable from a trailing roll for the item that was just
	-- settled, so announcing items back to back would drag the previous item's
	-- rolls into the new one.
	local window = SRT.db.options.earlyRollWindow or 0
	if window > 0 then
		local cutoff = GetTime() - window
		for _, r in ipairs(recentRolls) do
			if not r.used and r.at >= cutoff then
				r.used = true
				AddToSession(r.name, r.roll, r.high, false)
			end
		end
	end

	local f = CreatePanel()
	Dock(f)
	f:Show()
	UpdatePanel()
end

function RollTracker:Finish()
	if not session or session.finished then return end

	local winner, tied = DetermineWinner()

	-- A tie reopens the roll for the tied players rather than ending here.
	-- Capped, so a run of identical rolls cannot loop forever.
	if winner and #tied > 1
		and SRT.db.options.autoTieBreak
		and (session.round or 1) < MAX_TIE_ROUNDS
	then
		local seconds = StartTieBreak(tied)
		AnnounceTieBreak(winner.roll, tied, seconds)

		SRT:Print("Tie on " .. winner.roll .. " -- rerolling, only "
			.. #tied .. " player(s) can roll.")

		UpdatePanel()
		return
	end

	session.finished = true
	session.winner   = winner
	session.tied     = tied



	UpdatePanel()
	PushHistory()

	-- A won reserve is a spent reserve. Only on a clean win by someone who
	-- actually reserved it: a tie is unresolved, and a non-reserver taking it
	-- on an open roll has no reserve to spend.
	if SRT.db.options.consumeReserveOnWin
		and winner and winner.isSR and #tied == 1
	then
		local removed = Data:ConsumeReserve(session.itemID, winner.name)
		if removed > 0 then
			local others = Data:GetPlayers(session.itemID)
			local left = others and #others or 0

			SRT:Print(winner.name .. " is off this item's reserves"
				.. (removed > 1 and (" (" .. removed .. " reserves)") or "")
				.. (left > 0
					and (" -- " .. left .. " reserve(s) still on it.")
					or " -- nobody else has it reserved."))
		end
	end

	-- Every outcome is announced, including no rolls at all.
	if SRT.db.options.announceWinner then
		AnnounceOutcome(winner, tied)
	end

	if winner then
		SRT:Print(winner.name .. " wins " .. session.link .. " with " .. winner.roll
			.. (winner.isSR and " |cff00ff00(SR)|r" or ""))
	else
		SRT:Print("No rolls for " .. session.link .. ".")
	end

	SRT:SendMessage("SR_ROLL_FINISHED", session)
end

function RollTracker:Cancel()
	if not session then
		if panel then panel:Hide() end
		return
	end

	local wasRunning = not session.finished
	session = nil


	if panel then panel:Hide() end
	if wasRunning then SRT:Print("Roll cancelled.") end
end

function RollTracker:IsRunning()
	return (session and not session.finished) and true or false
end

--- The item a roll is currently open on, or nil.
function RollTracker:GetCurrentLink()
	return session and not session.finished and session.link or nil
end

function RollTracker:GetSession()
	return session
end

--- Start collecting rolls that belong to no announced item.
---
--- The loot master often calls a roll by hand -- in chat, or for something the
--- addon was never told about. Those rolls used to vanish. Now they gather in
--- the same window with no countdown attached, so at least they can be seen and
--- kept.
local function StartLoose()
	session = {
		loose     = true,
		reservers = {},
		rolls     = {},
		counts    = {},
		round     = 1,
	}

	local f = CreatePanel()
	Dock(f)
	f:Show()
end

--- Write a loose collection to the log and close it. There is no item, so the
--- winner is simply the highest roll and nothing becomes owed.
function RollTracker:LogLoose()
	if not session or not session.loose then return end

	if #session.rolls == 0 then
		SRT:Print("No rolls to log.")
		return
	end

	local winner, tied = DetermineWinner()
	session.winner   = winner
	session.tied     = tied
	session.finished = true

	local count = #session.rolls
	PushHistory()

	SRT:Print("Logged " .. count .. " loose roll(s)"
		.. (winner and (" -- highest " .. winner.name .. " with " .. winner.roll) or "")
		.. ".")

	session = nil
	if panel then panel:Hide() end
end

--- Reopen the loose window, if rolls are being collected.
function RollTracker:ShowLoose()
	if session and session.loose then
		CreatePanel():Show()
		UpdatePanel()
		return true
	end
	return false
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

local function PruneRecent(now)
	local i = 1
	while i <= #recentRolls do
		if now - recentRolls[i].at > RECENT_WINDOW then
			table.remove(recentRolls, i)
		else
			i = i + 1
		end
	end
end

local function OnSystemMessage(_, msg)
	if not msg or not ROLL_PATTERN then return end

	local name, roll, low, high = string.match(msg, ROLL_PATTERN)
	if not name then return end

	roll, low, high = tonumber(roll), tonumber(low), tonumber(high)
	if not IsTrackedRange(low, high) then return end

	-- Buffered whether or not a roll is open, so a roll made just before the
	-- call still counts and one made after the result is still logged.
	--
	-- Anything seen while a session exists belongs to that item and is marked
	-- spent immediately, so it can never be back-filled into the next one.
	-- That covers rolls the session itself rejected, such as a player's second
	-- attempt, which are just as wrong to carry forward.
	local now = GetTime()
	PruneRecent(now)
	table.insert(recentRolls, {
		name = name, roll = roll, high = high, at = now,
		used = session ~= nil,
	})

	-- Nothing announced: gather it rather than drop it on the floor.
	if not session then
		if not SRT.db.options.looseRolls then return end
		StartLoose()
		if AddToSession(name, roll, high, false) then UpdatePanel() end
		return
	end

	if session.finished then
		if AddToSession(name, roll, high, true) then
			RefreshHistoryRolls()
			UpdatePanel()
		end
		return
	end

	if AddToSession(name, roll, high, false) then
		UpdatePanel()
	end
end

SRT:OnLoad(function()
	ROLL_PATTERN = BuildRollPattern()
	SRT:RegisterEvent("CHAT_MSG_SYSTEM", OnSystemMessage)
end)

-- Announcing an item is what opens a session.
SRT:RegisterMessage("SR_ROLL_STARTED", function(_, itemLink)
	RollTracker:Start(itemLink)
end)
