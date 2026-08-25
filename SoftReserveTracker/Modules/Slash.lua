--[[--------------------------------------------------------------------------
    Soft Reserve Tracker -- slash commands

    New in the addon: the WeakAura had no command line, only its two clickable
    icon regions. /sr scan is the WA_SR_TEST bag scan.
----------------------------------------------------------------------------]]

local SRT = SoftReserveTracker

local function Usage()
	SRT:Print("commands:")
	local function line(cmd, desc)
		DEFAULT_CHAT_FRAME:AddMessage("  |cffffcc00/sr " .. cmd .. "|r -- " .. desc)
	end
	line("",           "open the reserve list")
	line("roll [item]", "open the announce panel")
	line("show / hide", "show or hide the launcher bar")
	line("finish",     "end the running roll now")
	line("cancel",     "abandon the running roll")
	line("rolltime N", "seconds the roll window stays open")
	line("history",    "recent rolls and who won them")
	line("history clear", "wipe the roll log")
	line("owed",       "items won but not handed over yet")
	line("deliver",    "open the deliveries window")
	line("fill",       "put owed items into the open trade window")
	line("glow",       "toggle highlighting owed items in your bags")
	line("consume",    "toggle spending a reserve when its owner wins")
	line("countdown",  "toggle \"rolling ends in N seconds\" calls")
	line("tiebreak",   "toggle rerolling a tie automatically")
	line("rolls",      "show rolls made with no item announced")
	line("looserolls", "toggle collecting those rolls at all")
	line("earlyroll N", "count rolls made N seconds before the announce (0 = off)")
	line("autofill",   "toggle filling the trade window automatically")
	line("tracking",   "toggle roll tracking")
	line("scan",       "check your bags against the reserve list")
	line("loot",       "re-check the open loot window")
	line("count",      "how many items are reserved")
	line("export",     "copy the reserve list back out")
	line("clear",      "delete the reserve list")
	line("minimap",    "toggle the minimap button")
	line("autoreport", "toggle the automatic drop report in chat")
	line("popup",      "toggle the loot pop-up")
	line("debug",      "toggle debug output")
end

local function HandleCommand(input)
	input = input and strtrim(input) or ""
	local cmd, rest = string.match(input, "^(%S*)%s*(.-)$")
	cmd = string.lower(cmd or "")

	if cmd == "" or cmd == "list" then
		SRT.ListPanel:Toggle()

	-- "show"/"hide" drive the launcher bar. They used to be aliases for the
	-- list panel, which is now just "" and "list".
	elseif cmd == "show" then
		SRT.Launcher:Show()
		SRT:Print("Launcher bar shown. Drag to move, right-click it to hide.")

	elseif cmd == "hide" then
		SRT.Launcher:Hide()
		SRT:Print("Launcher bar hidden. |cffffcc00/sr show|r brings it back.")

	elseif cmd == "bar" then
		local shown = SRT.Launcher:Toggle()
		SRT:Print("Launcher bar " .. (shown and "shown." or "hidden."))

	elseif cmd == "export" then
		if SRT.Data:IsEmpty() then
			SRT:Print("Nothing to export -- the reserve list is empty.")
		else
			SRT.ListPanel:ShowExport()
		end

	elseif cmd == "finish" then
		if SRT.RollTracker:IsRunning() then
			SRT.RollTracker:Finish()
		else
			SRT:Print("No roll is running.")
		end

	elseif cmd == "cancel" then
		SRT.RollTracker:Cancel()

	elseif cmd == "rolltime" then
		local seconds = tonumber(rest)
		if seconds and seconds >= 5 and seconds <= 300 then
			SRT.db.options.rollDuration = seconds
			SRT:Print("Roll timer set to " .. seconds .. "s.")
		else
			SRT:Print("Roll timer is " .. (SRT.db.options.rollDuration or 30)
				.. "s. Use |cffffcc00/sr rolltime 30|r (5-300).")
		end

	elseif cmd == "history" or cmd == "log" then
		if string.lower(rest or "") == "clear" then
			SRT.RollTracker:ClearHistory()
			SRT:Print("Roll history cleared.")
			return
		end

		SRT.HistoryPanel:Toggle()

	elseif cmd == "deliver" or cmd == "deliveries" then
		SRT.Trade:TogglePanel()

	elseif cmd == "fill" then
		SRT.Trade:AutoFill(true)

	elseif cmd == "rolls" or cmd == "loose" then
		if not SRT.RollTracker:ShowLoose() then
			SRT:Print("No loose rolls being collected right now.")
		end

	elseif cmd == "looserolls" then
		local o = SRT.db.options
		o.looseRolls = not o.looseRolls
		SRT:Print("Collecting rolls with no item announced is "
			.. (o.looseRolls and "|cff00ff00on|r." or "|cffff0000off|r."))

	elseif cmd == "earlyroll" then
		local seconds = tonumber(rest)
		if seconds and seconds >= 0 and seconds <= 30 then
			SRT.db.options.earlyRollWindow = math.floor(seconds)
			SRT:Print(seconds > 0
				and ("Rolls up to " .. seconds .. "s before an announce will count.")
				or "Only rolls made after the announce will count.")
		else
			local w = SRT.db.options.earlyRollWindow or 0
			SRT:Print("Early-roll window is " .. w .. "s"
				.. (w == 0 and " (off)." or ".") .. " Use |cffffcc00/sr earlyroll 5|r (0-30).")
			SRT:Print("|cff888888Above 0, a roll left over from the previous item can be"
				.. " pulled into the next one.|r")
		end

	elseif cmd == "tiebreak" then
		local o = SRT.db.options
		o.autoTieBreak = not o.autoTieBreak
		SRT:Print("Rerolling a tie automatically is "
			.. (o.autoTieBreak and "|cff00ff00on|r." or "|cffff0000off|r."))

	elseif cmd == "countdown" then
		local o = SRT.db.options
		o.countdownWarnings = not o.countdownWarnings
		SRT:Print("Countdown calls in raid chat are "
			.. (o.countdownWarnings and "|cff00ff00on|r." or "|cffff0000off|r."))

	elseif cmd == "consume" then
		local o = SRT.db.options
		o.consumeReserveOnWin = not o.consumeReserveOnWin
		SRT:Print("Spending a reserve on a win is "
			.. (o.consumeReserveOnWin and "|cff00ff00on|r." or "|cffff0000off|r."))

	elseif cmd == "glow" then
		local o = SRT.db.options
		o.glowOwed = not o.glowOwed

		local seen = SRT.Trade:UpdateBagGlow()
		local owed = #SRT.RollTracker:GetOwed()

		SRT:Print("Bag highlight " .. (o.glowOwed and "|cff00ff00on|r." or "|cffff0000off|r."))
		SRT:Print("|cff888888" .. seen .. " bag slot(s) reachable, " .. owed
			.. " item(s) owed. Open your bags first if that reads 0.|r")

	elseif cmd == "autofill" then
		local o = SRT.db.options
		o.autoFillTrade = not o.autoFillTrade
		SRT:Print("Trade auto-fill " .. (o.autoFillTrade and "|cff00ff00on|r." or "|cffff0000off|r."))

	elseif cmd == "owed" or cmd == "pending" then
		local owed = SRT.RollTracker:GetOwed()
		if #owed == 0 then
			SRT:Print("Nothing owed -- everything won has been handed over.")
			return
		end

		SRT:Print(#owed .. " item(s) still owed:")
		for _, entry in ipairs(owed) do
			DEFAULT_CHAT_FRAME:AddMessage("  " .. (entry.link or "?")
				.. " |cff888888->|r " .. SRT.Data:ColorName(entry.winner)
				.. " |cff888888(" .. (entry.winnerRoll or "?") .. ")|r")
		end

	elseif cmd == "tracking" then
		local o = SRT.db.options
		o.trackRolls = not o.trackRolls
		SRT:Print("Roll tracking " .. (o.trackRolls and "|cff00ff00on|r." or "|cffff0000off|r."))

	elseif cmd == "roll" or cmd == "announce" then
		if rest and rest ~= "" then
			SRT.RollPanel:Show(rest)
		else
			SRT.RollPanel:Toggle()
		end

	elseif cmd == "scan" or cmd == "bags" or cmd == "test" then
		SRT.LootScan:ScanBags(true)

	elseif cmd == "loot" then
		local matches = SRT.LootScan:ScanLootWindow()
		if #matches > 0 then
			SRT.Popup:Show(matches)
		else
			SRT:Print("No reserved items in the open loot window.")
		end

	elseif cmd == "count" then
		SRT:Print(SRT.Data:CountItems() .. " item(s) reserved.")

	elseif cmd == "clear" then
		SRT.Data:Clear()
		SRT:Print("Data cleared!")

	elseif cmd == "minimap" then
		local shown = SRT.MinimapButton:Toggle()
		SRT:Print("Minimap button " .. (shown and "shown." or "hidden."))

	elseif cmd == "autoreport" then
		local o = SRT.db.options
		o.autoReport = not o.autoReport
		SRT:Print("Automatic drop report " .. (o.autoReport and "|cff00ff00on|r." or "|cffff0000off|r."))

	elseif cmd == "popup" then
		local o = SRT.db.options
		o.popupOnLoot = not o.popupOnLoot
		o.popupOnRoll = o.popupOnLoot
		SRT:Print("Loot pop-up " .. (o.popupOnLoot and "|cff00ff00on|r." or "|cffff0000off|r."))

	elseif cmd == "debug" then
		local o = SRT.db.options
		o.debug = not o.debug
		SRT:Print("Debug " .. (o.debug and "on." or "off."))

	else
		Usage()
	end
end

SRT:OnLoad(function()
	SLASH_SOFTRESERVETRACKER1 = "/sr"
	SLASH_SOFTRESERVETRACKER2 = "/softreserve"
	SlashCmdList["SOFTRESERVETRACKER"] = HandleCommand
end)
