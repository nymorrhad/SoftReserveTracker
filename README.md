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

The repo *is* the addon folder, so link it into the client:

```bash
cmd //c mklink /J "D:\wotlk-chromie\wotlk-chromie\Interface\AddOns\SoftReserveTracker" "D:\wotlk-chromie-addon"
```

The junction name must be `SoftReserveTracker` so it matches
`SoftReserveTracker.toc`. Then `/reload` (or restart if the client was already
running when the link was made).

## Importing reserves

Click the minimap button → **Import**, paste, **Save**. One item per line:

```
Ashes of Al'ar, 32458, Nymorr, Thrall
Warglaive of Azzinoth, 32837, Nymorr, Nymorr, Illidan
```

Format is `ItemName, ItemID, Player1, Player2, ...`

- Listing a player **twice** on one line means a double reserve, and shows as
  `Nymorr (x2)`.
- Repeating an item ID on a later line adds to that item's reservers.
- Matching is by item ID first, item name second, so a wrong name still works
  as long as the ID is right.

**Export** renders the stored list back out in the same format.

## Commands

| Command | Does |
|---|---|
| `/sr` | Open the reserve list |
| `/sr roll [item]` | Open the announce panel, optionally pre-filled |
| `/sr scan` | Check your bags against the list |
| `/sr loot` | Re-check the open loot window |
| `/sr count` | How many items are reserved |
| `/sr clear` | Delete the list |
| `/sr minimap` | Toggle the minimap button |
| `/sr autoreport` | Toggle the automatic drop report in chat (default off) |
| `/sr popup` | Toggle the loot pop-up |
| `/sr debug` | Toggle debug output |

The minimap button is left-click for the list, right-click for the roll panel.

## Layout

| Path | Holds |
|---|---|
| `Core.lua` | Namespace, event dispatch, message bus, timers, saved variables |
| `Modules/UI.lua` | Shared backdrop, buttons, panel factory, position saving |
| `Modules/Data.lua` | Reserve list storage, import/export, `(xN)` formatting |
| `Modules/Announce.lua` | Permissions, channel selection, chat output |
| `Modules/PopupFrame.lua` | The loot pop-up |
| `Modules/LootScan.lua` | Loot window, group-loot roll and bag scanning |
| `Modules/ListPanel.lua` | Reserve list panel and the import/export sub-panel |
| `Modules/RollPanel.lua` | Manual announce panel |
| `Modules/Minimap.lua` | Minimap button |
| `Modules/Slash.lua` | `/sr` commands |
| `input/` | Raw material from the human. Read-only. |
| `docs/` | Port map and design notes |

Errors need `BugSack` / `!BugGrabber` to be visible — both are already in the
client.
