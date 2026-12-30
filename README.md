# World Buff Shot

<img src="assets/logo.png" alt="World Buff Shot logo: a skull inside a golden camera lens" width="160">

World of Warcraft addon that takes a screenshot when you kill an enemy player who has
world buffs, and shows which ones they lost. Kills without a known world buff are ignored.

Built for WoW Forever (1.60). The code also has a combat log path for Classic Era and
Anniversary, which has not been tried in game.

## Install

Copy `Spells.lua`, `Stats.lua`, `WorldBuffShot.lua` and `WorldBuffShot.toc` to
`World of Warcraft\_forever_\Interface\AddOns\WorldBuffShot`, then restart the game.

## Commands

| Command | Effect |
|---|---|
| `/wbs test` | Sample message and screenshot |
| `/wbs status` | Settings, and whether the target's buffs are readable |
| `/wbs kills on\|off` | Screenshots of kills (stats keep counting) |
| `/wbs group` | Toggle kills by group members |
| `/wbs guild` | Toggle guild chat announcements |
| `/wbs discord` | Toggle the marker read by the Discord uploader |
| `/wbs stats`, `/wbs stats center`, `/wbs lock` | Stats window |
| `/wbs reset`, `/wbs reset lifetime` | Reset the current stats, or all of them |
| `/wbs list`, `/wbs add <ID>`, `/wbs remove <ID>` | Tracked buffs |
| `/wbs on\|off` | Enable or disable the addon |

## Limits on Forever

- The game may hide enemy buffs, mostly in combat. The addon remembers the buffs it saw
  on a player for 10 minutes; buffs that were never readable cannot be detected.
- Battlegrounds may hide who made a kill. The target's death is then shown as "died" and
  counted apart.
- The game may block automatic guild messages. A "Tell guild" button appears instead.

## Tests

`tests\run.ps1` runs the addon against a simulated WoW API. It needs a 64-bit `lua51.dll`;
by default it uses the one shipped with OBS Studio.
