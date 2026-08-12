# WeakAura → addon port map

Source: the **SR_tracker** WeakAura by **Nymorr** — its decoded custom-code
blocks and the packed export string. The aura itself is not redistributed here;
this document records what each behaviour came from.

The WeakAura is a group of five regions:

| Region | Trigger | Purpose |
|---|---|---|
| `main` | Custom / Event | All loot logic. Never displays anything itself. |
| `visual_buttons` | Always active | Container for the two clickable icons. |
| `visual_buttons/List` | Always active | Builds `WA_SR_ListPanel` on click. |
| `visual_buttons/RollSR` | Always active | Builds `WA_SR_RollPanel` on click. |

---

## 1. Ported behaviour

Every row below is a direct port. Nothing here is invented.

| # | Behaviour | WeakAura origin | Addon location |
|---|---|---|---|
| 1 | `FormatSR` — collapse repeated names into `Name (xN)`, preserving first-seen order | `main/actions` init + duplicated in `main/trigger` | [Data:Format](../SoftReserveTracker/Modules/Data.lua) |
| 2 | Reserve lookup: item ID first, lowercase item name second | `main/trigger`, all four branches | [Data:GetPlayers / GetPlayersForLink](../SoftReserveTracker/Modules/Data.lua) |
| 3 | `LOOT_OPENED` → scan every loot slot, dedupe by item ID, show pop-up | `main/trigger` `LOOT_OPENED` branch | [LootScan OnLootOpened](../SoftReserveTracker/Modules/LootScan.lua) |
| 4 | `LOOT_CLOSED` → drop cached matches and pending roll matches | `main/trigger` `LOOT_CLOSED` branch | [LootScan OnLootClosed](../SoftReserveTracker/Modules/LootScan.lua) |
| 5 | `START_LOOT_ROLL` → collect reserved roll items, skip duplicates by link | `main/trigger` `START_LOOT_ROLL` branch | [LootScan OnStartLootRoll](../SoftReserveTracker/Modules/LootScan.lua) |
| 6 | 0.3s batching so several simultaneous rolls produce one pop-up | `WA_SR_RollTimerFrame` OnUpdate in `main/actions` | `SRT:Debounce("rollBatch", 0.3, …)` in [LootScan](../SoftReserveTracker/Modules/LootScan.lua) |
| 7 | `WA_SR_TEST` → scan bags 0–4 and pop up any reserved items | `main/trigger` `WA_SR_TEST` branch | [LootScan:ScanBags](../SoftReserveTracker/Modules/LootScan.lua), `/sr scan` |
| 8 | `WA_SR_COMMAND` → `Roll: [item] >> SR: names` to RAID_WARNING / PARTY / SAY | `main/trigger` `WA_SR_COMMAND` branch | [Announce:AnnounceItem](../SoftReserveTracker/Modules/Announce.lua) |
| 9 | Announce permission: solo always, otherwise leader / assist / master looter | `HasAnnouncePermissions` in `main/trigger` | [Announce:HasPermission](../SoftReserveTracker/Modules/Announce.lua) |
| 10 | Loot pop-up: one row per item, icon + link + `SR:` names + per-row Roll button, draggable, item tooltip on icon hover | `WA_ShowSR_LootPopup` in `main/actions` | [Modules/PopupFrame.lua](../SoftReserveTracker/Modules/PopupFrame.lua) |
| 11 | Reserve list panel: searchable by item **or** player, live item count in the title, tooltips per row | `visual_buttons/List/actions` | [Modules/ListPanel.lua](../SoftReserveTracker/Modules/ListPanel.lua) |
| 12 | Import sub-panel: `ItemName, ItemID, Player1, Player2…`, one line per item, repeated ID appends, Save / Clear / Cancel | `btnSave` / `btnClear` in `visual_buttons/List/actions` | [Data:Import](../SoftReserveTracker/Modules/Data.lua) + [ListPanel CreateImportFrame](../SoftReserveTracker/Modules/ListPanel.lua) |
| 13 | "Click here to paste" placeholder, hides on focus | `pasteHint` in `visual_buttons/List/actions` | [ListPanel](../SoftReserveTracker/Modules/ListPanel.lua) |
| 14 | Roll panel: drop an item onto the box, "Announce SR", Escape closes | `visual_buttons/RollSR/actions` | [Modules/RollPanel.lua](../SoftReserveTracker/Modules/RollPanel.lua) |
| 15 | Flat dark backdrop + hover/press button styling used by every panel | repeated `flatBackdrop` / `CreateFlatButton` in three blocks | [Modules/UI.lua](../SoftReserveTracker/Modules/UI.lua) |
| 16 | "by Nymorr" watermark on the pop-up and the list | `main/actions`, `visual_buttons/List/actions` | [UI:CreateWatermark](../SoftReserveTracker/Modules/UI.lua) |

### Ported, but it never actually ran in the aura

| # | Behaviour | Note |
|---|---|---|
| 17 | `AnnounceDropReport` — `--- SR Drop Report ---` followed by one line per reserved drop, permission-gated, 10s cooldown | Fully written in `main/trigger` but **not called from any branch**, so it was dead code. Ported as [Announce:ReportDrops](../SoftReserveTracker/Modules/Announce.lua), wired to `LOOT_OPENED`, and gated behind the `autoReport` option which defaults to **off**. `/sr autoreport` enables it. |

---

## 2. Fixes applied during the port

| # | Issue in the WeakAura | Fix |
|---|---|---|
| F1 | The list lived in `_G.WA_Global_SR_LIST` and was lost on every `/reload` and logout. | Stored in `SoftReserveTrackerDB`, declared in the `.toc`, defaulted defensively. |
| F2 | `byName[name]` aliased the *same table* as `byID[id]`. Saved variables do not preserve shared table references, so persisting that shape would silently fork the two copies. | `byID` is canonical; `nameID[name] = itemID` is a lookup into it. |
| F3 | `seenIDs[itemID] = true` errors with *table index is nil* when a loot link has no parseable `item:` ID. | `AddIfReserved` falls back to the link itself as the dedupe key. |
| F4 | Master-looter check only tested `partyMasterIndex == 0`. In a raid that return is nil and the master looter comes back as the *third* value, so a raid ML who was not also an assistant was denied. | `isMasterLooter` checks the raid index against `GetRaidRosterInfo`. |
| F5 | Announcements always asked for `RAID_WARNING`; the server silently drops it for a plain member, so a master looter without assist announced into the void. | `Announce:GetChannel` falls back to `RAID` unless the player is leader or assist. |
| F6 | The list panel iterated `pairs(byID)`, so row order reshuffled on every refresh and every keystroke in the search box. | Item IDs are sorted before rendering. |
| F7 | Uncached items were primed with `GameTooltip:SetHyperlink(...)` on the **visible** tooltip, which flickers the real tooltip during a refresh. | A hidden `SoftReserveTrackerScanTooltip` does the priming (`SRT:RequestItemInfo`). |
| F8 | `f:RegisterEvent("GET_ITEM_INFO_RECEIVED")` — this event is not present on every 3.3.5 build, and registering an unknown event can error. | Registration is `pcall`ed, and a capped retry timer (20 × 0.5s) refreshes the panel regardless. |
| F9 | Pop-up rows were appended with `table.insert(f.rows, row)` while being read by index, leaking a row set per pop-up in some paths. | Rows are assigned by index and recycled. |
| F10 | Panels always reopened at their hardcoded anchor; dragging them was forgotten immediately. | Positions persist per panel in `db.ui`. |

---

## 3. New features (no WeakAura origin)

Labelled as new per the working agreement.

| # | Feature | Where |
|---|---|---|
| N1 | Persistent reserve list across sessions | [Core.lua](../SoftReserveTracker/Core.lua), [Data.lua](../SoftReserveTracker/Modules/Data.lua) |
| N2 | `/sr` command set — `list`, `roll`, `show`, `hide`, `bar`, `finish`, `cancel`, `rolltime`, `tracking`, `scan`, `loot`, `count`, `export`, `clear`, `minimap`, `autoreport`, `popup`, `debug` | [Modules/Slash.lua](../SoftReserveTracker/Modules/Slash.lua) |
| N3 | Minimap button (left-click list, right-click roll panel, draggable). Covers the aura's two always-active icon regions from the minimap; see N11 for the on-screen equivalent. | [Modules/Minimap.lua](../SoftReserveTracker/Modules/Minimap.lua) |
| N4 | **Export** — renders the stored list back into the import format for copying out. The aura was import-only. | [Data:Export](../SoftReserveTracker/Modules/Data.lua), `/sr export` |
| N5 | Shift-click an item link into the roll box (wraps `ChatEdit_InsertLink`) | [Modules/RollPanel.lua](../SoftReserveTracker/Modules/RollPanel.lua) |
| N6 | Import feedback: item count, reserve count and skipped-line count | [ListPanel](../SoftReserveTracker/Modules/ListPanel.lua) |
| N7 | Escape closes the panels (`UISpecialFrames`); panels are clamped to screen | [UI.lua](../SoftReserveTracker/Modules/UI.lua) |
| N8 | Options for the pop-up and the auto-report | `db.options` |
| N9 | Raid CSV import: header-driven column mapping, quoted-field aware, one row per reserve. Reads Item Name / Item ID / Raider Name / Raider Class and ignores From, Spec, Note, Extra Reserves and Date. A headerless CSV is refused rather than parsed into nonsense, and a paste that yields nothing leaves the list untouched. | [Data:Import](../SoftReserveTracker/Modules/Data.lua) |
| N10 | Class-coloured reserver names in the list and the loot pop-up, from the sheet's class column or the live group roster. Chat announcements stay uncoloured so they read the same for everyone. | [Data:ColorName / Data:Format](../SoftReserveTracker/Modules/Data.lua) |
| N11 | On-screen launcher bar with List and Roll buttons, draggable from anywhere on it, right-click to dismiss, position and visibility persisted. `/sr show` / `/sr hide`. The nearest addon equivalent of the aura's two always-active icon regions. | [Modules/Launcher.lua](../SoftReserveTracker/Modules/Launcher.lua) |
| N12 | Roll tracking: announcing an item opens a countdown that collects `/roll` results from `CHAT_MSG_SYSTEM`, first roll per player only, straight 1-100 only, reservers tagged and preferred for the win, ties called for a reroll. The pattern is built from `RANDOM_ROLL_RESULT` so it follows the client locale. The aura announced rolls but never watched for results. | [Modules/RollTracker.lua](../SoftReserveTracker/Modules/RollTracker.lua) |
| N13 | Roll tiers (SR 1-100 > non-SR 1-100 > anyone 1-99), rolls captured outside the countdown -- back-filled from the 10s before the announce, and logged as `late` after the result -- and a persistent roll log of item, rollers and winner behind `/sr history`. | [Modules/RollTracker.lua](../SoftReserveTracker/Modules/RollTracker.lua) |
| N14 | Roll history window: every logged roll with its item, winner, and every individual roll beneath it, class-coloured and tagged. Opened from the announce panel's History button or `/sr history`. | [Modules/HistoryPanel.lua](../SoftReserveTracker/Modules/HistoryPanel.lua) |
| N15 | Delivery tracking: each won item is marked handed-over or not, right-click on a log entry to toggle, outstanding count in the window title and `/sr owed`. Ties and unrolled items are not deliverable. | [RollTracker](../SoftReserveTracker/Modules/RollTracker.lua), [HistoryPanel](../SoftReserveTracker/Modules/HistoryPanel.lua) |
| N16 | Trade assistance: deliveries window listing what is owed, owed items placed into an opened trade window, and the log marked delivered when the trade completes. Trades open by unit token from the group roster, so no targeting and no secure frame is involved -- a protected frame cannot be shown in combat, which is exactly when the window is wanted. InitiateTrade is feature detected and pcall-wrapped; Accept is never pressed. | [Modules/Trade.lua](../SoftReserveTracker/Modules/Trade.lua) |

---

## 4. 3.3.5a API notes for this port

- **No `C_Timer`.** `SRT:After` / `SRT:Debounce` are a single shared `OnUpdate`
  driver in [Core.lua](../SoftReserveTracker/Core.lua). This replaces the aura's dedicated
  `WA_SR_RollTimerFrame`.
- **No `WeakAuras.ScanEvents`.** The internal events `WA_SR_COMMAND` and
  `WA_SR_TEST` became `SRT:SendMessage("SR_ANNOUNCE_ITEM", link)` and a direct
  call to `LootScan:ScanBags()`.
- **Group API is WotLK-era**: `GetNumRaidMembers` / `GetNumPartyMembers` /
  `IsRaidLeader` / `IsRaidOfficer`. `GetNumGroupMembers`, `IsInRaid` and
  `UnitIsGroupLeader` are Cataclysm and are not used.
- **`GetContainerNumSlots` / `GetContainerItemLink`** are still globals here;
  the `C_Container` namespace does not exist.
- **`START_LOOT_ROLL`** passes `(rollID, rollTime)` on this client.
- **`GetItemInfo`** returns 10 values, texture last — no `expansionID`,
  `setID` or `isCraftingReagent`.
- **`SetBackdrop`** is a native frame method (it only became a mixin in
  Shadowlands), so no `BackdropTemplate`.
- Frames are sized with `SetWidth`/`SetHeight` rather than `SetSize`.
- The combat log is not touched by this addon, so the 3.3.5 argument-order
  trap does not apply here.
