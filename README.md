# Eternity

A full interface suite for **World of Warcraft: Forever**. A small core holds the look, the profiles and the Mover, and each part of the UI is its own addon: turn off what you don't want and Blizzard's version comes back.

> Alpha. Some modules have not been fully tried in game yet, so expect rough edges.

## Install

1. Download `Eternity-<version>-forever.zip` from [Releases](https://github.com/jaimesares/eternity-wow-addon/releases).
2. Unzip it into `World of Warcraft\_forever_\Interface\AddOns`.
3. Restart the game.

Type `/et` to open the options. `EternityUI` and `EternityUI_Options` are required; every other addon is optional.

## Modules

| Addon | What it does |
|---|---|
| `EternityUI_ActionBars` | Action bars, with key binding by hovering (`/kb`) |
| `EternityUI_Alerts` | Your own alerts for missing buffs, weapon enchants, durability, bag space and items |
| `EternityUI_Automation` | Small one-switch automations |
| `EternityUI_Bags` | Bags and bank |
| `EternityUI_Buffs` | Blizzard's buff and debuff frames in the Mover |
| `EternityUI_CastBars` | Cast bars, plus GCD and mirror timers |
| `EternityUI_Chat` | Chat look and tools |
| `EternityUI_Discs` | Radial discs of spells, items, toys, macros and equipment sets, opened with a key (`/etdiscs`) |
| `EternityUI_Experience` | Experience bar |
| `EternityUI_InfoBar` | Information bar |
| `EternityUI_Loot` | Loot window that can open at the mouse, searchable loot history (`/etloot`) and a Mover spot for group rolls |
| `EternityUI_Mail` | History of the letters every character sends and receives, from a button by the mailbox (`/etmail`), and the recipient kept after sending |
| `EternityUI_Map` | World map |
| `EternityUI_Minimap` | Minimap and button collector |
| `EternityUI_Objectives` | Quest tracker |
| `EternityUI_Professions` | Resizable professions window with more recipe filters (`/etprof`) |
| `EternityUI_Gear` | Equipment sets: save what you wear, put a set on with a click, a key, `/gear` or by itself (mounted, swimming, a zone, a buff, a specialization), in combat too; it says what's missing and where, moves a set to or from the bank, swaps trinkets by their cooldowns and imports ItemRack's sets. Based on ItemRack |
| `EternityUI_Stats` | Detailed stats panel |
| `EternityUI_SwingTimer` | Bars for your main hand, off hand and ranged auto attacks, one stack or each on its own |
| `EternityUI_Resources` | Power bar that follows the druid's forms, combo point pips and the druid's mana while shapeshifted |
| `EternityUI_Blacklist` | Your own list of players of either faction with the reason for each (`/bl`): added from a player's right-click menu, with a warning in the tooltip, on target and in your group |
| `EternityUI_Minimal` | Hides the parts of the interface you pick, Eternity's and Blizzard's, and shows them again with one button, a key or `/etmin` |
| `EternityUI_Range` | Your target's distance in yards as a text you place, worked out from your class's spell ranges and colored by zone: melee, dead zone, in range, out of range |
| `EternityUI_Threat` | Your threat on enemies in combat, on their nameplates (Blizzard's or Plater's) and for your target: percent, icon and a border or tint colored by how close you are to losing aggro (tank) or pulling it |
| `EternityUI_Bugs` | Collects Lua errors, warnings and blocked actions and lists them to read, copy and clear (`/etbugs`) |
| `EternityUI_Auras` | The target's debuffs and your own buffs, each in a frame of its own: filtered by caster, type, duration and your own list of spells per frame, in combat too (`/etauras`) |
| `EternityUI_Tooltip` | Tooltips |
| `EternityUI_UnitFrames` | Frames for you, your pet, target, target of target, focus, group, raid and the group's pets: sizes, bars, texts, auras with buff filters, icons and range fading per frame, with a live preview |

## Your own background images

Four places can show an image of yours behind them. Put it in `World of Warcraft\_forever_\Interface\AddOns\EternityUI_Wallpapers` (a folder of its own, so updating Eternity never deletes it), as a `.tga` file named after where it shows, and switch it on in General > Appearance:

| File | Where it shows | Recommended size |
| --- | --- | --- |
| `Options.tga` | The options window | 1030 × 655 |
| `Chat.tga` | Behind the chat | 1024 × 512 |
| `Quests.tga` | Behind the quests (Objectives) | 512 × 1024 |
| `Bags.tga` | The bags and the bank windows (Bags) | 1024 × 1024 |

Other sizes work too: the image is cropped to the place's shape as if it had that one's proportions. "Image dimming" (Appearance) lays a veil over it so text stays readable. A new image file needs the game restarted.

## License

[MIT](LICENSE). `EternityUI_Gear` is based on ItemRack (public domain) by Gello, Rottenbeer, Roadblock and Bl4ut0: see its [README](Modules/EternityUI_Gear/README.md). `EternityUI_ActionBars/src/libs` holds third-party libraries under their own licenses: see the [list](Modules/EternityUI_ActionBars/src/libs/README.md).
