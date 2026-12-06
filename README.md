# LowThreat

A small addon for tanks on OctoWoW (WoW 1.12 client). When your own attacks
are dodged, parried or missed in the first seconds of a boss fight, it writes
one line in chat so the damage dealers know to wait:

    THREAT: LOW THREAT - Maul parried, Auto dodged

It replaces the macro you would otherwise press by hand, and it is quiet for
the rest of the fight.

## What it does

- **Bosses only**, and only for the **first 20 seconds** of the fight.
- Also for **10 seconds after the boss turns to you**, so a tank swap
  (Ebonroc, Broodlord) is covered. A boss that looks away for a cast and back
  does not count: it has to have been on someone else for 3 seconds.
- Reports **dodge, parry and miss** on your own attacks. Attacks that land in
  the same moment go out as one line, with at least 2 seconds between lines.
- **Swipe is not reported** (1.1.0); `/lt swipe` turns it back on.
- A **resisted taunt** (Growl, Taunt, ...) is reported at any time in the fight.
- **Druids:** only in bear form. Other classes: always.
- Writes to **Say** by default. Yell, Party, Raid, Raid Warning, a numbered
  channel or your own chat window only are the alternatives.

The addon only reads the combat log and writes a chat line. It never casts,
targets or moves anything.

## Install

The repository root is the addon folder.

- With git, inside `Interface\AddOns`:
  `git clone https://github.com/octo-addons/LowThreat.git`
- Or download the zip from GitHub, unpack it into `Interface\AddOns` and
  **rename the folder to `LowThreat`** (GitHub names it `LowThreat-main`).

`LowThreat.toc` must end up at `Interface\AddOns\LowThreat\LowThreat.toc`.
Restart the game; a new addon does not appear on `/reload`.

Requires the English client: it reads the English combat log lines.

## Commands

`/lt` (or `/lowthreat`) shows the settings and the version.

| Command | What it does |
|---|---|
| `/lt on`, `/lt off` | Turn it on or off |
| `/lt say`, `yell`, `party`, `raid`, `rw`, `self` | Where the line goes (`self` = only your own chat window) |
| `/lt channel 5` | Write to channel 5 |
| `/lt start 20` | Seconds after the pull |
| `/lt swap 10` | Seconds after the boss turns to you (0 = off) |
| `/lt gap 2` | Shortest time between two lines |
| `/lt text THREAT: LOW THREAT` | The words in front |
| `/lt taunt` | Report resisted taunts, on or off |
| `/lt swipe` | Report Swipe too, on or off (off by default) |
| `/lt bear` | Druid: bear form only, on or off |
| `/lt all` | Every mob counts, not only bosses (for testing) |
| `/lt test` | Send one example line now |

## Trying it out

1. `/lt test` - the example line should appear in Say.
2. `/lt all` and `/lt self`, then hit a mob from the front until it parries or
   dodges. The line shows in your own chat window only.
3. `/lt all` again and `/lt say` when you are done.

## Notes for developers

- Lua 5.0: no `#`, no `%` operator, no `string.match`/`gmatch`, no `select()`,
  no varargs. Event handlers read the globals `event` and `arg1`.
- Settings live in the saved variable `LowThreatDB`.
- Bump `## Version` in `LowThreat.toc` and `VERSION` in `LowThreat.lua` together.
