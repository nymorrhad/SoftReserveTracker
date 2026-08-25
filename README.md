# Soft Reserve Tracker

A WoW 3.3.5a (WotLK) addon that tracks soft-reserved raid loot and calls it out
when it drops. Ported from the **SR_tracker** WeakAura by **Nymorr** — see
[docs/port-map.md](docs/port-map.md) for where every behaviour came from.

Built for ChromieCraft / AzerothCore. No library dependencies.

## What it does

- **Loot windows** — opening a corpse with a reserved item pops up a panel
  listing each item, who reserved it, and a **Roll** button that announces it.
- **Group loot** — reserved items that go to a roll are caught from
  `START_LOOT_ROLL` and batched into one pop-up.
- **Reserve list** — searchable by item *or* player, with a live item count.
- **Announcing** — `Roll: [Item] >> SR: Player (x2)` to raid warning, party or
  say, gated on raid leader / assistant / master looter.
- **Persistence** — the list survives `/reload` and logout. The WeakAura's did
  not; this is the main reason the port exists.

## Importing reserves

Click the minimap button → **Import**, paste, **Save**. Two formats are
accepted, and the right one is picked automatically from the first line.

### Raid CSV export (recommended)

Paste the sheet exactly as it comes out, **including its header row**:

```
Item Name,Item ID,From,Raider Name,Raider Class,Raider Spec,Raider Note,Extra Reserves,Date
Boots of Persuasion,40269,Patchwerk,Nymr,Warlock,Affliction,,0,2026-08-12 03:07:51
Surplus Limb,40273,Patchwerk,Nymr,Warlock,Affliction,,0,2026-08-12 03:07:51
Surplus Limb,40273,Patchwerk,Nymr,Warlock,Affliction,,0,2026-08-12 03:07:51
Boots of Persuasion,40269,Patchwerk,Shotkill,Hunter,Survival,,0,2026-08-12 03:09:22
```

One row per reserve. **Item Name**, **Item ID**, **Raider Name** and **Raider
Class** are read; `From`, `Raider Spec`, `Raider Note`, `Extra Reserves` and
`Date` are ignored. The columns are found **by header name**, so the export can
gain columns or reorder them without breaking the import.

`Raider Class` is what colours names by class in the list and the loot pop-up.
It is optional — without it, names of people currently in your group are still
coloured from the roster, and anyone else shows plain.

The same raider on several rows for one item is a multiple reserve, so the
above imports as:

```
Boots of Persuasion   Nymr, Shotkill (x2)
Surplus Limb          Nymr (x2)
```

The header row is what selects this parser. Without it the paste is refused
rather than parsed into nonsense.

### Simple format

One item per line, `ItemName, ItemID, Player1, Player2, ...`

```
Ashes of Al'ar, 32458, Nymorr, Thrall
Warglaive of Azzinoth, 32837, Nymorr, Nymorr, Illidan
```

- Listing a player **twice** on one line means a double reserve → `Nymorr (x2)`.
- Repeating an item ID on a later line adds to that item's reservers.

### Either format

- Matching is by item ID first, item name second, so a wrong name still works
  as long as the ID is right.
- A paste that yields nothing leaves the current list untouched — use **Clear**
  to empty it deliberately.
- `/sr export` writes the stored list back out in the simple format, ready to
  copy from the paste box.

## Rolling

Announcing an item — the **Roll** button on the loot pop-up, or the roll panel —
opens a roll window: a 30 second countdown and a live list of everyone who
`/roll`s, class-coloured, reservers tagged `SR`.

Rolls are ranked in **tiers**, highest roll winning inside the best occupied
tier:

| Tier | Who |
|---|---|
| 1 | Reserved the item, rolled `/roll` (1–100) |
| 2 | Did not reserve it, rolled `/roll` (1–100) |
| 3 | Anyone, rolled `/roll 99` (1–99) |

So a reserver rolling **12 beats a non-reserver rolling 98**, and any 1–100 roll
beats any 1–99 roll. A reserver who rolls the 1–99 off-spec range is taken at
their word and drops to tier 3.

- **A player rolls once per reserve they hold.** Reserving an item three times
  buys three rolls, tagged `SRx3`, and every one of them competes — the best of
  them is what stands. Rolls past the allowance are ignored, so nobody can keep
  rolling until they like the result. Everyone else gets one.
- Only `1–100` and `1–99` are understood. Other ranges are ignored rather than
  compared against main rolls as equals.
- A roll made **after** the result is tagged `late`, logged, and cannot win.
- Rolls made **before** the announce are ignored by default. `/sr earlyroll N`
  counts them, but announcing items back to back it cannot tell a trailing roll
  for the last item from an eager one for the next.
- **A tie reopens the roll.** The timer restarts and only the tied players may
  roll, one each — reserves already had their say in the round that tied. Their
  rerolls are tracked like any others, and the earlier round stays in the log.
  After three rounds it is reported unresolved rather than looping. `/sr tiebreak`
  turns it off, going back to just calling the tie.
- **Every outcome is announced**, including nobody rolling at all — silence
  reads as a missed call.
- The raid gets `Rolling ends in 10 seconds` and `Rolling ends in 5 seconds`
  as the timer runs down. `/sr countdown` turns those off.

**Only the call for rolls uses raid warning.** The countdown and the result go
to ordinary raid chat, because other roll addons treat a raid warning as "a roll
has been called" and pop their own window open — announcing a winner there would
do that to the whole raid every time an item is settled.

### Rolls with no item

The loot master often calls a roll by hand, for something the addon was never
told about. Those rolls used to vanish. Now they gather in the same window with
**no countdown** — you can see who rolled what, and press **Log** to keep them in
the history. Nothing becomes owed, since there is no item behind them.

`/sr rolls` reopens the window, `/sr looserolls` turns the whole thing off.
Announcing a real item clears them, and says so.

### Roll history

Every finished roll is recorded, and the **RHistory** button on the reserve list
opens the log, docked to the right edge of the list so the two move together.

Each entry is one line — the item, the winner and their roll. **Click it** to
open up the full field: every roll that was made, each name in class colour with
its value and the same `SR` / `SRx3` / `99` / `late` tags the live roll list
uses. Click again to fold it away.

The **search box** filters by item, by winner, or by anyone who rolled — so
"what did Nymr roll on" is as answerable as "who won the Boots". Matches open
automatically while a search is active, since finding an entry by a roller's
name is no use if their roll stays folded; clearing the box restores whatever
you had open.

A roll is only ever counted for one item: anything seen while a roll is open
belongs to that item, so announcing a second item straight after the first can
never inherit its rolls. Repeat rolls from a multi-reserve player are all listed
individually, so you can see exactly what was rolled.

The log keeps the most recent 50 rolls and survives logout. `/sr history` opens
the same window, `/sr history clear` wipes it.

### Deliveries

Winning an item and actually receiving it are two different things, so the log
tracks whether each won item has been handed over. **Right-click an entry** to
mark it delivered; right-click again to undo. Delivered entries dim rather than
disappear — the log is still the record of what happened, it just stops asking
for attention.

Not everything owed gets handed to the person who won it. They pass, the item
goes to somebody else, or it was rolled on by mistake. The **x** on each
Deliveries row **drops it from the outstanding list without touching the log** —
the roll, every roller and the result stay recorded, which is exactly what you
need when a result is questioned later. Right-clicking the entry in the history
puts it back.

The window title shows how many are still outstanding, and `/sr owed` lists
them oldest first.

Not everything is deliverable. A tie is a call to reroll rather than a result,
an item nobody rolled for was never won, and **winning your own roll is not a
delivery** — the item is already in your bags, so it never appears as owed.

### Trade assistance

The **Deliveries** window (from the launcher bar, the roll history, or
`/sr deliver`) lists what is still owed and to whom — item icon, name, winner,
and a **Trade** button per row. Hovering a row shows the item tooltip.

Each **Trade** button is coloured by range: **cyan** when that player is close
enough to trade, **red** when they are not, rechecked twice a second. Someone
who has left the group reads as out of range, since there is no longer a unit to
measure against. It answers "can I hand this over right now" before you click
rather than after.

Pressing **Trade** opens a trade with the winner **without changing your
target** — group members already have a unit token, so there is no need to
target anyone. If they are not in your group, target them and press it again.

When the trade window opens, the addon prints what they are owed and **places
those items into the trade slots** for you. When the trade completes, the log is
marked delivered automatically.

If you hold **two copies** of an item — one already bound to you and one freshly
looted — the tradeable copy is the one that goes in. They are identical by item
ID, so the copy is chosen by reading its tooltip; a bound copy is only used when
there is no other.

What it will not do, because it cannot:

- **Press Accept.** Completing a trade is protected — only you can do that.
- **Open the trade, guaranteed.** It depends on the client permitting
  `InitiateTrade`. If it refuses, you are told to open the trade yourself.

Everything works mid-fight: the window opens, the list updates, items go into
trade slots and the trade can be opened. Nothing here is a protected frame or a
protected call.

`/sr autofill` turns the automatic placing off if you would rather do it by
hand; the reminder of what is owed still prints.

Bag slots holding something somebody is owed get a **gold pixel glow** — small
squares chasing each other around the slot — so
the item you are looking for is obvious without opening a window. `/sr glow`
turns it off, and reports how many bag slots it can currently reach — useful if
nothing lights up.

Both the stock bags and **ElvUI's** are supported. Another bag replacement draws
its own frames and will not light up; the rest of the addon is unaffected.

Once a roll is announced **both windows stay put** until the roll ends — either
the timer runs out, or you press **Finish**. Neither the roll list nor the
announce panel it docks to can be closed by Escape or by anything else, and
announcing a second item is refused while one is live, so two rolls can never
overlap and no collected rolls are thrown away. Once it ends, **Finish** becomes
**Close** and both windows are free again.

`/sr cancel` abandons a roll without a winner, for when the wrong item was
announced. It is a typed command rather than a button so it cannot be misclicked
during a roll.

The roll window **docks under the announce panel** when that panel is open, so
the two read as one window — drag the announce panel to move both. Announcing
from the loot pop-up leaves the announce panel closed, and then the roll window
stands alone on its own remembered position.

The countdown length is the **sec** box on the announce panel (5–300), or
`/sr rolltime N`.

## Commands

| Command | Does |
|---|---|
| `/sr` | Open the reserve list |
| `/sr roll [item]` | Open the announce panel, optionally pre-filled |
| `/sr show` / `/sr hide` | Show or hide the launcher bar |
| `/sr finish` | End the running roll now |
| `/sr cancel` | Abandon the running roll |
| `/sr rolltime N` | Seconds the roll window stays open (default 30) |
| `/sr history` | Open the roll history window (`clear` to wipe it) |
| `/sr owed` | Items won but not handed over yet |
| `/sr deliver` | Open the deliveries window |
| `/sr fill` | Put owed items into the open trade window |
| `/sr autofill` | Toggle filling the trade window automatically |
| `/sr glow` | Toggle highlighting owed items in your bags |
| `/sr countdown` | Toggle the "rolling ends in N seconds" calls |
| `/sr tiebreak` | Toggle rerolling a tie automatically |
| `/sr rolls` | Show rolls made with no item announced |
| `/sr looserolls` | Toggle collecting those rolls at all |
| `/sr earlyroll N` | Count rolls made N seconds before the announce (0 = off) |
| `/sr consume` | Toggle spending a reserve when its owner wins |
| `/sr tracking` | Toggle roll tracking |
| `/sr export` | Copy the reserve list back out |
| `/sr scan` | Check your bags against the list |
| `/sr loot` | Re-check the open loot window |
| `/sr count` | How many items are reserved |
| `/sr clear` | Delete the list |
| `/sr minimap` | Toggle the minimap button |
| `/sr autoreport` | Toggle the automatic drop report in chat (default off) |
| `/sr popup` | Toggle the loot pop-up |
| `/sr debug` | Toggle debug output |

The minimap button is left-click for the list, right-click for the roll panel.

There is also an on-screen **launcher bar** — **List**, **Roll** and
**Deliver** — for when the minimap is buried under other addons. Drag it
anywhere, from the bar or from the buttons, and right-click it to dismiss.
`/sr show` brings it back. Its position and whether it is showing both persist.

## Layout

Only `SoftReserveTracker/` is deployed to the client.

| Path | Holds |
|---|---|
| `SoftReserveTracker/` | **The addon.** This is what goes in `Interface\AddOns\`. |
| `SoftReserveTracker/SoftReserveTracker.toc` | Load order and metadata |
| `SoftReserveTracker/Core.lua` | Namespace, event dispatch, message bus, timers, saved variables |
| `SoftReserveTracker/Modules/UI.lua` | Shared backdrop, buttons, panel factory, position saving |
| `SoftReserveTracker/Modules/Data.lua` | Reserve list storage, import/export, `(xN)` formatting |
| `SoftReserveTracker/Modules/Announce.lua` | Permissions, channel selection, chat output |
| `SoftReserveTracker/Modules/PopupFrame.lua` | The loot pop-up |
| `SoftReserveTracker/Modules/LootScan.lua` | Loot window, group-loot roll and bag scanning |
| `SoftReserveTracker/Modules/ListPanel.lua` | Reserve list panel and the import/export sub-panel |
| `SoftReserveTracker/Modules/RollPanel.lua` | Manual announce panel |
| `SoftReserveTracker/Modules/RollTracker.lua` | Roll countdown, roll collection, winner, log |
| `SoftReserveTracker/Modules/HistoryPanel.lua` | Roll history window |
| `SoftReserveTracker/Modules/Trade.lua` | Deliveries window and trade assistance |
| `SoftReserveTracker/Modules/Minimap.lua` | Minimap button |
| `SoftReserveTracker/Modules/Launcher.lua` | On-screen launcher bar |
| `SoftReserveTracker/Modules/Slash.lua` | `/sr` commands |
| `docs/` | Port map and design notes. Not shipped. |

Errors need `BugSack` / `!BugGrabber` to be visible — both are already in the
client.
