# Soft Reserve Tracker — User Guide

A raid-loot addon for WoW 3.3.5a. It holds your raid's soft-reserve sheet,
tells you when a reserved item drops, runs the roll, records who won, and helps
you hand the item over.

> **Adding screenshots:** every image below is already linked. Save the
> screenshot under `docs/images/` with the filename shown and it will appear —
> no editing of this file needed. Delete any image line you don't want.

---

## Contents

1. [What it does](#1-what-it-does)
2. [Installing](#2-installing)
3. [Importing your reserve sheet](#3-importing-your-reserve-sheet)
4. [The launcher bar](#4-the-launcher-bar)
5. [When a reserved item drops](#5-when-a-reserved-item-drops)
6. [Running a roll](#6-running-a-roll)
7. [Roll history](#7-roll-history)
8. [Deliveries and trading](#8-deliveries-and-trading)
9. [Command reference](#9-command-reference)
10. [Options](#10-options)
11. [Troubleshooting](#11-troubleshooting)
12. [What it deliberately does not do](#12-what-it-deliberately-does-not-do)

---

## 1. What it does

| Stage | What the addon does |
|---|---|
| Before the raid | Holds the reserve sheet, imported from your raid's CSV export |
| Loot drops | Pops up the reserved items with who reserved them |
| Rolling | Runs a countdown, collects `/roll`s, decides the winner |
| After | Logs every roll, tracks what you still owe, helps you trade it |

![Overview](images/01-overview.png)
*Figure 1 — The addon in use during a raid.*

---

## 2. Installing

The addon folder must be named exactly `SoftReserveTracker`, because 3.3.5 will
not load an addon whose `.toc` filename differs from its folder name.

**Link it** (recommended — edits are live, nothing to copy):

```powershell
New-Item -ItemType Junction -Path "<wow>\Interface\AddOns\SoftReserveTracker" -Target "<repo>\SoftReserveTracker"
```

**Or copy it:**

```bash
cp -r SoftReserveTracker "<wow>/Interface/AddOns/"
```

### Reloading vs restarting

- `/reload` picks up edits to files already listed in the `.toc`.
- **Adding a new file needs a full client restart.** 3.3.5 reads the addon's
  file manifest at startup, so `/reload` ignores a newly listed file and the
  module behaves as though it doesn't exist.
- Installing for the first time also needs a restart.

Errors need `BugSack` / `!BugGrabber` to be visible.

![Addon list](images/02-addon-list.png)
*Figure 2 — Soft Reserve Tracker enabled in the character select addon list.*

---

## 3. Importing your reserve sheet

Open the reserve list — minimap button, the **List** button on the launcher
bar, or `/sr` — then press **Import**, paste, and press **Save**.

![Import panel](images/03-import-panel.png)
*Figure 3 — The Import panel with a CSV pasted in.*

### Raid CSV export (recommended)

Paste the sheet exactly as it comes out of the site, **including its header
row**:

```
Item Name,Item ID,From,Raider Name,Raider Class,Raider Spec,Raider Note,Extra Reserves,Date
Boots of Persuasion,40269,Patchwerk,Nymr,Warlock,Affliction,,0,2026-08-12 03:07:51
Surplus Limb,40273,Patchwerk,Nymr,Warlock,Affliction,,0,2026-08-12 03:07:51
Surplus Limb,40273,Patchwerk,Nymr,Warlock,Affliction,,0,2026-08-12 03:07:51
Boots of Persuasion,40269,Patchwerk,Shotkill,Hunter,Survival,,0,2026-08-12 03:09:22
```

- One row per reserve.
- Only **Item Name**, **Item ID**, **Raider Name** and **Raider Class** are
  read. `From`, `Raider Spec`, `Raider Note`, `Extra Reserves` and `Date` are
  ignored.
- Columns are found **by header name**, so the export can gain columns or
  reorder them without breaking the import.
- The header row is what selects this parser. Without it the paste is **refused**
  rather than parsed into nonsense.

**The same raider on several rows for one item is a multiple reserve.** The
sample above imports as:

```
Boots of Persuasion   Nymr, Shotkill (x2)
Surplus Limb          Nymr (x2)
```

`Raider Class` is what colours names by class. It is optional — without it,
anyone currently in your group is still coloured from the roster.

### Simple format

One item per line: `ItemName, ItemID, Player1, Player2, ...`

```
Ashes of Al'ar, 32458, Nymorr, Thrall
Warglaive of Azzinoth, 32837, Nymorr, Nymorr, Illidan
```

Listing a player twice on one line is a double reserve. Repeating an item ID on
a later line adds to that item's reservers.

### Either format

- Matching is by **item ID first, item name second** — a wrong name still works
  if the ID is right.
- A paste that yields nothing **leaves your current list untouched**. Use
  **Clear** to empty it deliberately.
- `/sr export` writes the list back out in the simple format, ready to copy.

![Reserve list](images/04-reserve-list.png)
*Figure 4 — The reserve list after importing, names in class colour.*

The list is searchable by item **or** player, and the title shows the count.

![Reserve list search](images/05-reserve-list-search.png)
*Figure 5 — Searching the reserve list by player name.*

---

## 4. The launcher bar

A small movable bar with the three windows you need mid-raid.

| Button | Opens |
|---|---|
| **List** | The reserve list |
| **Roll** | The announce panel |
| **Deliver** | The deliveries window |

Drag it from anywhere — the bar or the buttons. **Right-click** any button to
dismiss it; `/sr show` brings it back. Position and visibility persist.

![Launcher bar](images/06-launcher-bar.png)
*Figure 6 — The launcher bar.*

The **minimap button** does the same job: left-click for the list, right-click
for the announce panel. `/sr minimap` hides it.

---

## 5. When a reserved item drops

Opening a corpse holding a reserved item pops up a panel listing each one, who
reserved it, and a **Roll** button that announces it.

![Loot pop-up](images/07-loot-popup.png)
*Figure 7 — The loot pop-up showing reserved drops.*

- Reservers are shown in class colour, with `(x2)` for a double reserve.
- Group-loot rolls are caught too, and several starting at once are batched
  into one pop-up rather than a stack of them.
- The pop-up is draggable and remembers where you put it.
- `/sr loot` re-checks the open loot window; `/sr scan` checks your bags.

---

## 6. Running a roll

Press **Roll** on the pop-up, or open the announce panel and drop an item in.

![Announce panel](images/08-announce-panel.png)
*Figure 8 — The announce panel. Drop an item in, or shift-click a link.*

The **sec** box sets the countdown length (5–300, default 30). `/sr rolltime N`
does the same.

Announcing calls it in chat and opens the roll window, docked underneath.

![Roll window](images/09-roll-window.png)
*Figure 9 — The roll window counting down with rolls coming in.*

### How the winner is decided

Rolls are ranked in **tiers**. The best occupied tier wins, highest roll inside
it:

| Tier | Who |
|---|---|
| 1 | Reserved the item, rolled `/roll` (1–100) |
| 2 | Did **not** reserve it, rolled `/roll` (1–100) |
| 3 | Anyone, rolled `/roll 99` (1–99) |

So a reserver rolling **12 beats a non-reserver rolling 98**, and any 1–100
roll beats any 1–99 roll. A reserver who rolls the 1–99 off-spec range is taken
at their word and drops to tier 3.

### Roll rules

- **A player rolls once per reserve they hold.** Three reserves, three rolls,
  tagged `SRx3` — all of them compete, and the best stands. Everyone else gets
  one. Rolls past the allowance are ignored.
- Only `1–100` and `1–99` are understood. Other ranges are ignored.
- A roll in the **10 seconds before** the announce still counts — people roll
  the moment they see the item.
- A roll **after** the result is tagged `late`, logged, and cannot win.
- **Ties are called for a reroll**, not resolved arbitrarily. One player holding
  the top score twice is a win, not a tie.
- **Every outcome is announced**, including nobody rolling.

### While a roll is running

Both windows stay put until the roll ends — the timer running out, or **Finish**.
Announcing a second item is refused while one is live, so two rolls can never
overlap. `/sr cancel` abandons a roll with no winner.

![Roll result](images/10-roll-result.png)
*Figure 10 — The result, with the winner called.*

---

## 7. Roll history

Every finished roll is recorded. Open it with **RHistory** on the reserve list,
or `/sr history`. It docks to the right of the list and moves with it.

![Roll history](images/11-roll-history.png)
*Figure 11 — The roll history, entries collapsed.*

- Each entry is one line: item, winner, roll.
- **Click an entry** to open the full field — every roll made, class-coloured,
  with `SR` / `SRx3` / `99` / `late` tags.
- **Right-click** to mark it delivered; right-click again to undo. Delivered
  entries dim rather than disappear.
- The **search box** filters by item, winner, or anyone who rolled. Matches open
  automatically while searching.
- The title shows how many are still outstanding.

![Roll history expanded](images/12-roll-history-expanded.png)
*Figure 12 — An entry expanded, showing everyone who rolled.*

The log keeps the most recent 50 rolls and survives logout.

---

## 8. Deliveries and trading

Open with **Deliver** on the launcher bar, the roll history, or `/sr deliver`.

![Deliveries window](images/13-deliveries.png)
*Figure 13 — The deliveries window: icon, item, winner, Trade button.*

- Hovering a row shows the item tooltip.
- Each **Trade** button is coloured by range: **cyan** in trading distance,
  **red** out of it, rechecked twice a second.
- Pressing **Trade** opens a trade with the winner **without changing your
  target** — group members already have a unit token. If they're not in your
  group, target them and press it again.
- **Winning your own roll is not a delivery** — the item is already yours, so it
  never appears here.

### Handing the item over

When a trade window opens with someone who is owed something, the addon prints
what they're owed and **places those items into the trade slots**. You press
Accept. When the trade completes, the log marks itself delivered.

![Trade filled](images/14-trade-filled.png)
*Figure 14 — The trade window with the owed item placed automatically.*

If you hold **two copies** — one bound to you, one freshly looted — the
tradeable copy is the one that goes in.

If an item lands in the "will not be traded" slot, the client considers it
bound: a soulbound item is only tradeable for **two hours** after it drops, and
only to people who were there. No addon can work around that.

### Bag highlight

Bag slots holding something somebody is owed get a **gold pixel glow** — dashes
chasing each other around the inside edge of the slot.

![Bag glow](images/15-bag-glow.png)
*Figure 15 — An owed item highlighted in the bags.*

Works with the stock bags and **ElvUI**. Another bag replacement draws its own
frames and won't light up — `/sr glow` reports how many slots it can reach,
which tells you which case you're in.

---

## 9. Command reference

`/sr` or `/softreserve`. Typing an unknown command prints this list.

| Command | Does |
|---|---|
| `/sr` | Open the reserve list |
| `/sr roll [item]` | Open the announce panel, optionally pre-filled |
| `/sr show` / `/sr hide` | Show or hide the launcher bar |
| `/sr bar` | Toggle the launcher bar |
| `/sr finish` | End the running roll now |
| `/sr cancel` | Abandon the running roll |
| `/sr rolltime N` | Seconds the roll window stays open (5–300) |
| `/sr rolls` | Show rolls made with no item announced |
| `/sr looserolls` | Toggle collecting those rolls at all |
| `/sr earlyroll N` | Count rolls made N seconds before the announce (0 = off) |
| `/sr consume` | Toggle spending a reserve when its owner wins |
| `/sr tracking` | Toggle roll tracking |
| `/sr history` | Open the roll history (`/sr history clear` wipes it) |
| `/sr owed` | Items won but not handed over yet |
| `/sr deliver` | Open the deliveries window |
| `/sr fill` | Put owed items into the open trade window |
| `/sr glow` | Toggle the bag highlight, and report reachable slots |
| `/sr autofill` | Toggle filling the trade window automatically |
| `/sr export` | Copy the reserve list back out |
| `/sr scan` | Check your bags against the list |
| `/sr loot` | Re-check the open loot window |
| `/sr count` | How many items are reserved |
| `/sr clear` | Delete the reserve list |
| `/sr minimap` | Toggle the minimap button |
| `/sr autoreport` | Toggle the automatic drop report in chat |
| `/sr popup` | Toggle the loot pop-up |
| `/sr debug` | Toggle debug output |

---

## 10. Options

Stored in `SoftReserveTrackerDB`, account-wide.

| Option | Default | Meaning |
|---|---|---|
| `popupOnLoot` | on | Pop up when a loot window holds reserved items |
| `popupOnRoll` | on | Pop up on group-loot rolls |
| `autoReport` | **off** | Announce a summary of reserved drops in chat |
| `reportCooldown` | 10 | Seconds between drop reports |
| `trackRolls` | on | Watch for `/roll` results after announcing |
| `rollDuration` | 30 | Countdown length in seconds |
| `announceWinner` | on | Call the outcome in chat when the timer ends |
| `earlyRollWindow` | 10 | Seconds before the announce that a roll still counts |
| `historyLimit` | 50 | Rolls kept in the log |
| `autoFillTrade` | on | Place owed items into an opened trade window |
| `autoMarkDelivered` | on | Mark the log when a trade completes |
| `glowOwed` | on | Highlight owed items in the bags |
| `debug` | off | Verbose diagnostic output |

---

## 11. Troubleshooting

**A new feature does nothing after `/reload`.**
If the change added a file, `/reload` won't load it. Restart the client fully.

**Nothing glows in my bags.**
Run `/sr glow` twice and read the slot count with your bags open. `0 slots
reachable` means your bag addon isn't supported (stock bags and ElvUI are).
`0 items owed` means there's nothing to highlight.

**Items don't go into the trade window.**
`/sr debug`, then open the trade. The debug line reports the partner it found,
how many items are owed, and per item whether it had no recorded ID, was
already in the trade, wasn't in your bags, or couldn't be picked up.
`/sr fill` retries by hand.

**The item goes to the "will not be traded" slot.**
The client considers it bound. Soulbound loot is tradeable for two hours after
it drops, to eligible players only.

**Rolls aren't registering.**
`/sr debug` and `/roll` once. Rolls are read from chat using the client's own
`RANDOM_ROLL_RESULT` text, so a heavily modified client could break the match.

**Someone rolled but doesn't appear.**
They'd used up their allowance — one roll, or one per reserve held. Off-spec
ranges other than 1–99 are ignored entirely.

**I can't close the roll window.**
That's deliberate while a roll is live. Wait for the timer, press **Finish**,
or `/sr cancel`.

---

## 12. What it deliberately does not do

- **Press Accept on a trade.** Completing a trade is protected; only you can.
- **Guarantee it can open a trade.** It depends on the client permitting
  `InitiateTrade`. If refused, you're told to open it yourself.
- **Trade a soulbound item.** Server-side rule, not an addon limit.
- **Change your target.** Trades open by unit token from the group roster.
- **Resolve a tie.** It calls for a reroll instead.
- **Decide anything you can't see.** Every roll it counted is in the log, with
  the reason it was ranked where it was.
