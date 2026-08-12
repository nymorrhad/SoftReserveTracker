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

## Installing

The shippable addon is the `SoftReserveTracker/` folder — everything else in
this repo is source material and notes that the client never sees.

**Link** it, so edits here are live in game with nothing to copy (PowerShell):

```powershell
New-Item -ItemType Junction -Path "<wow>\Interface\AddOns\SoftReserveTracker" -Target "D:\wotlk-chromie-addon\SoftReserveTracker"
```

**Or copy** it, if you would rather not link:

```bash
cp -r SoftReserveTracker "<wow>/Interface/AddOns/"
```

Either way the folder in AddOns must be named exactly `SoftReserveTracker`, so
it matches `SoftReserveTracker.toc` — 3.3.5 will not load an addon whose `.toc`
filename differs from its folder name.

### Reloading vs restarting

`/reload` picks up edits to files the `.toc` already lists. **Adding a new file
requires a full client restart** — 3.3.5 reads the addon's file manifest when
it builds the addon list at startup, so `/reload` ignores a newly listed file
and the module behaves as though it does not exist. Same applies to installing
the addon for the first time.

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

## Commands

| Command | Does |
|---|---|
| `/sr` | Open the reserve list |
| `/sr roll [item]` | Open the announce panel, optionally pre-filled |
| `/sr show` / `/sr hide` | Show or hide the launcher bar |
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

There is also an on-screen **launcher bar** with those same two buttons, for
when the minimap is buried under other addons. Drag it anywhere — from the bar
or from the buttons — and right-click it to dismiss. `/sr show` brings it back.
Its position and whether it is showing both persist.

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
| `SoftReserveTracker/Modules/Minimap.lua` | Minimap button |
| `SoftReserveTracker/Modules/Slash.lua` | `/sr` commands |
| `input/` | Raw material from the human. Read-only. Not shipped. |
| `docs/` | Port map and design notes. Not shipped. |

Errors need `BugSack` / `!BugGrabber` to be visible — both are already in the
client.
