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
