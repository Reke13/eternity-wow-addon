# Changelog

What changed in each release of the Eternity suite, newest first. Every addon shares the release's version.

## Unreleased

### Added
- Nameplates: a new addon that adds your threat on enemies in combat, on every enemy's nameplate (Blizzard's or Plater's, targeted or not) and, if you turn it on, for your target in a display you place or put on the target's health bar: the percent, an icon and a border or tint on the health bar, colored by how close you are to losing aggro as a tank or to pulling it otherwise. The number can be the % or your threat value. Each enemy's nameplate can also show whom it is attacking: red if it's you, green for a friend, orange for an enemy player, white for a creature. Role, colors, what shows and where (point, offsets, sizes, font) are yours to set, with a preview of Blizzard's and Plater's nameplates and the target always in view, as in Unit frames; with Plater it leaves Plater's own threat colors alone.

## 0.12.2 (2026-12-14)

### Added
- Unit frames: the raid can grow right or left too, with new columns (or raid groups) going down or up, and up to 16 columns.

### Fixed
- Unit frames: the raid grouped by group shows each raid group as its own block, side by side in group order with room between them (in rows when there are fewer columns), instead of filling the columns straight on so a group short of five took the next group's members. The preview shows it too.
- Unit frames: changing how the group or raid grows (or its columns, or the grouping) applies cleanly at once; frames no longer stretch or sit out of place until a /reload.
- Unit frames: the group frame hides in a raid again (the raid frame shows everyone), as "Also in a raid" off (the default) says; with it on, it shows your own raid group instead of the raid's first five.

## 0.12.1 (2026-12-12)

### Added
- Alerts: each rule can show anywhere (as before), only in some dungeons, raids or zones, and never in others. One rule can mix several zones, dungeons and raids, ticked in a list with checkboxes by section (where you are, dungeons, raids, each continent's zones), a whole section at once if you like. The rule's form is grouped into Rule, When, Where and Look. They are saved by ID, so they work in any language.
- Bags: with Eternity's sort, a small icon beside Sort (bags and bank) sorts the Blizzard way in one click; it moves locked items too and, like Sort, does nothing in combat.
- Bags: `/etbags taint` also lists every Blizzard value an Eternity addon wrote (the hovered button's fields and Blizzard's globals, two tables deep) and keeps the report in the saved variables to read after a `/reload`; secret values in instances and combat are skipped.
- Options: the window can be resized by its bottom right corner, as large as the screen (ultrawide ones too), and keeps its size. In the V2 layout a wider window puts the cards side by side and a card's options in more columns, and the Modules page more per line. Rows of tabs or choices too long for it (Unit frames' frames, a module's many tabs) scroll sideways with the mouse wheel or the arrows at their ends instead of being cut off. In a narrow window the controls of Personalization and of V1's module pages (and Personalization's preview) narrow so labels aren't covered, and a long label goes on to more lines.
- Unit frames: the time left inside each buff and debuff icon, on by default on every frame, also in combat (the game draws it while it keeps auras secret). Per frame, under Auras: look: on or off, position and a size that follows the icons'. Under General > Aura time: a switch for every frame at once, a format (seconds by default: 90, 125 up to 10 minutes, then 85m; or minutes from a minute: 2m), the number only under the seconds you choose, tenths under the seconds you choose, outline, colors by time left like the cooldown numbers, and Blizzard's own countdown hidden, so two numbers never overlap.

### Changed
- Professions: the window has no footer any more: the panes end as close to the bottom edge as to the sides. "Open profession" is gone; "Crafting..." and the age of saved recipes show over the craft buttons, only when they apply.
- Professions: the window can be made narrower than its filter icons; the profession tabs and the filter icons then scroll sideways, with the mouse wheel or a thin bar under them.
- Professions: a filter that narrows the recipe list now stands out: the search box with text, each filter in the Filters panel away from its default and the Filters button (with how many are on) get an accent border, and the difficulties light up once one is turned off. Reset clears them all.
- Action Bars: applying the bars' options reads each option once instead of once per button, so changing an option or loading the bars does far less work.

### Removed
- Professions: the crafting queue, with its panel, its "Add to queue" button and menu entries, its reagent list, `/etprof queue` and the `/click EternityUIProfessionsCraftNext` macro button, for a cleaner window. A saved queue is dropped. "Don't close the profession while crafting" moves to the Window options.

### Fixed
- Professions: Create and Create all no longer lock up while a recipe is being crafted. As in the game's own window, they stay usable whenever you have the reagents: clicking again in the middle of a batch hands the new craft to the game.
- Professions: resizing the window from its corner is smooth again, and the corner stays under the cursor at any window scale.
- Bags: with Blizzard's bags (Eternity's bag window turned off), B after walking away from the bank opens them again instead of closing them at once, and Eternity no longer closes Blizzard's bag frames itself, which ran their code under Eternity's taint.
- Bags: a window that opens the bags (a vendor, the mailbox, Blizzard's bank window) no longer counts as pressing B: the bags the bank left open stay open at a vendor, and Blizzard's bank window no longer closes as soon as it opens. Closing it from there ran Blizzard's bank and bag code under Eternity's taint, a likely cause of "EternityUI_Bags was forbidden to call UNKNOWN()" when using the Hearthstone or a potion from the bags.
- Bags: the "Blizzard's bank" button closes the bank and the next visit opens Blizzard's window, instead of showing it from Eternity's code (which ran its code under Eternity's taint). Turning off "Replace bags" closes the bags first for the same reason.
- Chat: no more "secret number" error from the input box's look when the chat window shows protected lines (in an instance or in combat); the box keeps its default width then.
- Unit frames: the target of target's health shows a player's class color also when your target is an NPC (a boss on its tank), where the game hides the class and the bar stayed green; it follows "Players' health in their class color", on by default, as the other frames.
- Action Bars: in a vehicle, on an override bar, while possessing or with a remote-controlled toy, the main bar shows its actions again (they were empty), and a button beside it gets you out, also in combat. The pet bar stays shown while possessing, with the controlled creature's actions.

## 0.12.0 (2026-12-04)

### Added
- Core: a version check. Eternity shares its version with your group and guild and says once per session, in chat and beside the version in the options, when a newer one is out; `/et version` lists who runs which. Options in Personalization > General.
- Action Bars: a cooldown number on each button, with colors by time left, a minimum duration (so the global cooldown shows none), font, size, outline and position under Appearance > Cooldown numbers, and a switch per bar.
- Professions: Shift+click on a recipe, the item it makes, a reagent, the queue or the shopping list links it in chat or searches it at the auction house, as in the game's own window.
- Auras: the time left can go inside each icon (center, top, bottom, a corner, or above or below it), with offsets, font, outline and a size that follows the icon's; it changes color as it runs out and shows tenths under the seconds you choose. Blizzard's own countdown on the shadow stays hidden, so two numbers never overlap. Per frame.
- Auras: a warning before an aura ends, to see when to refresh a debuff or a buff: under the seconds you choose (per frame, and per spell in the Spells tab) the number turns the warning's color and, out of combat, the icon gets a border or a glow that can pulse (while the game keeps auras secret, in combat, only the number warns). An optional sound plays when one crosses the mark, only out of combat (in combat the game hides how long auras have left).
- Gear: a new addon for equipment sets, based on ItemRack: save what you wear (all or some slots), put a set on with a click, a key, `/gear` or by itself (mounted, swimming, a zone, a buff, a specialization), and take it off to get back what you wore. In combat a set's key swaps its weapons at once and the rest goes on when the fight ends.
- Gear: it brings over ItemRack's sets and events, says what a set is missing and where it is (your bank, another character), moves a set to or from the bank, shows an alert when a set goes on, and puts your sets beside the character frame and on a bar of their own.
- Gear: an optional button of its own on the minimap, apart from Eternity's, with the set you wear and a list of sets; its place on the edge is set by dragging it or in the options.
- Gear: a trinket queue per trinket slot: when the one you wear is spent, the next ready one goes on as soon as you're out of combat, with priority, keep and a wait after use per trinket.
- Gear: automatic sets for a stance or form, the helm and cloak shown or hidden per set, sets hidden from the menus, and the sets an item is in on its tooltip.
- Professions: the recipe shows its auction cost, value and profit from Auctionator (or another auction addon), and the made item's and reagents' tooltips get their prices, with an option to turn it off.
- Discs: equipment sets as slots, one set or all of them (from Blizzard's equipment manager, where Gear saves its sets too).

### Changed
- Auras: the time left reads in plain seconds by default (90, 125) instead of minutes; tenths below the chosen seconds stay as they were. An option per frame, "Always in seconds", brings minutes back.
- Action Bars: cooldown numbers read in plain seconds by default (90, 125) instead of minutes, also when the game draws a secret time in combat; tenths below the chosen seconds stay as they were. The option "Always in seconds" brings minutes back.
- Alerts: the countdown inside an icon reads in plain seconds by default (90, 125) instead of 1:30 or 2:05. The option "Always in seconds" under the countdown brings minutes back.
- Unit frames: out of combat the party and raid frames make all their buttons at once when they're applied, instead of a few per frame. In a group, every step moved each member to another button (about 20 ms a step); now it's one go (24 ms in all, measured with `/et startup`). In combat they still wait for the end of it.

### Fixed
- Unit frames: entering a battleground (Alterac Valley...) still failed with "calling 'SetSize' on bad self" on the raid frames. The game locks the aura icons to addons while auras are secret without marking them forbidden; Eternity now leaves them alone until auras can be read again and gives them its look then (the dispel highlight too).
- Bugs: the chat notice names the addon each error came from, and errors that come close together are said in one line counted by addon ("3 errors from WeakAuras, 1 from EternityUI_Bags") instead of being left out.
- Startup report: opening `/et startup` while a load is still being measured says how many seconds are left, above the previous report, instead of showing that one as if it were this load's.
- Professions: Create and Create all no longer stay disabled under "Crafting..." after a batch ends without the game announcing it.
- Bags: after closing the bags window with its close button (or with B while the bank kept them open), using or selling an item from the bags at the next vendor no longer fails with "EternityUI_Bags was forbidden to call UNKNOWN()".

## 0.11.0 (2026-11-30)

### Added
- Bags: the tooltip of supply crates and writs shows what handing them in gives (money, items, Merchant's Favor and reputation), as the game says it once their quest has been seen, with an option to turn it off.
- Bags: the tooltip of a crafting writ shows the item its quest will ask for and, beside it, the recipe that makes it (reagents, how many you have, profession and skill) and the item's own tooltip, for every writ from the first time (an option, on by default).
- Professions: a new addon with its own professions window, resizable, with many more recipe filters and a crafting queue across professions (`/etprof`). It can replace the game's window or leave it as it is.
- Unit frames: the group role icon (tank, healer or damage) on the party and raid frames, with its own position and size, and an option to hide the damage icon so only tanks and healers show.
- Unit frames: a frame whose unit has a Magic, Curse, Disease or Poison debuff is highlighted in that type's color, as a border, a glow or a tint of the health bar. It can show only what you can dispel (from the spells you know) or any type, with a switch per type, the type that wins when there are several, thickness, opacity and custom colors, on every frame or only some, and in the preview. While the game keeps auras secret (in combat, battlegrounds and arenas) it draws the highlight itself.
- Minimap: a Buttons tab lists the addon buttons the panel has found, each with a switch to leave it out of the panel; a button left out goes back to the minimap where its addon puts it, and switching it on brings it back.

### Changed
- Bags: Eternity's sort fills profession bags (herbs, enchanting, mining...) and quivers with what fits in them and sorts the rest into the normal bags; their slots get a green outline. The bank always fills from its first slot, so its items come first and the empty slots after them.

### Fixed
- Range: out of combat it failed with "table index is nil" on every refresh (the duel and follow distances have no spell).
- Bags: every character showed twice in the gold list (and the total counted them twice) since the game started answering an empty realm name. Eternity now keeps the last realm name seen, and the characters, guild banks and Discs keys saved under the empty realm go back to the real one.
- Unit frames: logging in or reloading in a battleground (Alterac Valley...) failed with "calling 'SetSize' on bad self": the game locks the aura icons there, so they get Eternity's look once it frees them.
- Loot: with master loot, "Assign loot" shows the list of group members again while Eternity's loot window is on, so the master looter can pick who gets each item.
- Options: in the new layout, a card's options fill its two columns evenly, each option stays in the column of the one it depends on, and long names go on to a second line instead of being cut with "...".

## 0.10.0 (2026-11-20)

### Added
- Range: a new addon that shows your target's distance in yards (e.g. 8-35) as a text you place, colored by zone: melee, dead zone, in range or out of range, each color your choice.
- Minimal: a new addon that hides the parts of the interface you pick (Eternity's, Blizzard's, Zygor, Questie, Spy or any frame by name) and shows them again with one button, a key or `/etmin`, in combat too.
- Bags: a small icon on items saved in one of your equipment sets, with an option to place it in any corner.
- Bags: `/etbags taint` checks what a bag item's click reads, to find the cause of a blocked item use.
- Options: a new layout for the modules' pages, picked in Personalization > General ("Options layout"): cards that fold, two columns, a lighter field per option whose tone you set, a mark and a reset button on the options you changed, and a Basic / Advanced level. The classic layout stays the default.
- Options: in the new layout, a module's preview (Action Bars, Unit Frames) opens in a window beside the options from a button next to the close button.
- Action Bars: "All bars" settings for size, spacing, scale, opacity and when the bars show. Every bar follows them until you change that setting in the bar itself.
- Alerts: a missing buff rule can also warn when the buff has a few seconds left (1 to 600, off by default), with a countdown on its icon. Buffs that don't run out never count.
- Alerts: in General, where the names go (below, above, beside or inside the icon) and their size, the size of the value, the icon border, and the countdown's position (inside or outside the icon), size, color and a border of its own color and size.
- Alerts: each rule can set its own icon size, show or hide its name, glow in its own color, use an icon of its own and turn its countdown off.
- Alerts: rules can have an "up to level" besides "from level": they show only between the two, both included (no limit by default).
- Unit frames: threat (aggro) on every frame: a border or glow, yellow when the unit is about to pull aggro and orange or red once it has it (on enemies, your threat on them). Each frame can switch it off; the look, the colors and the early warning are in General.
- Unit frames: each group member's target beside their frame (off by default): a small health bar with an icon (raid mark, class or portrait), name and percent, with its own size, place and colors. Click it to target that unit.
- Unit frames: raid tanks in a frame of their own (main tanks and assists, or the tank role), each with their target, buffs on, and their own aura filters.
- Alerts: a "Duplicate" button on each rule makes a copy right under it and opens it.
- Auras: more orders for your buffs and the target's debuffs (ending soonest, by name or as they were cast, without putting yours first; important ones first) and a "Reverse order" switch. The game sorts them, so they also work in combat.

### Changed
- Action Bars: the preview shows real buttons with your shape, border, backdrop, shadow and icons, and the bar's opacity.
- Options: sliders update the live preview while you drag them.
- Alerts: the rules belong to the profile, like every other option: each profile has its own list, and a profile copied, exported or imported takes its rules. The rules saved for the whole account are copied into every profile the first time. Profiles keep a module's own data (`Store:GetData`/`SetData`).

### Fixed
- Map: with OpenMap (or MoveAny, Mapster, Leatrix Maps) the world map could no longer be dragged. Eternity now leaves the map's position and scale to that addon and says so once in the chat.
- Minimap: the addon buttons panel opens again with Zygor Guides (it failed with "stack overflow"), and another addon's broken frames no longer stop it.
- Unit frames: the level of NPCs and enemy players is shown in its difficulty color (gray to red) instead of always white.
- Buffs: the messages pointed to `/editmode`, which Forever doesn't have; they now say game menu (Esc) > Edit Mode.

## 0.9.0 (2026-11-14)

### Added
- Bags: choose which sort the Sort button uses: Eternity's (the default), which leaves locked items where they are, or Blizzard's, which is instant.

### Changed
- Bags: the "..." button opens the bags' options. Forgetting characters moves from its menu to a Characters tab there.
- Bags: with Blizzard's sort the padlock is greyed out and the slots' padlocks are hidden (the locks are kept). Clicking the padlock switches to Eternity's sort and starts locking.

## 0.8.0 (2026-11-13)

### Added
- Mail: a new addon with the history of the mail every character sends and receives (`/etmail` or the button by the mailbox), with class-coloured names and item rows, and "Remember the name when sending".
- Bags: the bags open with the personal, warband and guild bank, with options to close both with the bags key and to keep the bags open when walking away.
- Bags: the tooltip of a supply crate lists each material it takes, how many you have and on which characters.
- Bags: what waits in each character's mailbox, and what you mail to your own characters, counts in the item tooltips and the supply crates.
- Bags: the item tooltip shows where each count is (bags, bank, mail, equipped) as a small icon, with an option to keep the words.
- Chat: a copy button on each chat window (and `/etchat copy`) opens its text in a box to select and copy, without colors or icons. Protected lines show as "(protected)". It can be hidden in the options.
- Unit frames: PvP and combat icons on every frame (all but the raid by default): the faction's icon while flagged for PvP, another in free-for-all, and crossed swords while the unit is in combat. Each can be switched off, placed and sized per frame.
- Stats: drag the panel by its title to place it anywhere, and resize it from its corner (the columns fit the width and the rows scroll). It remembers both.
- Stats: a tab to the right of Titles in the character window shows or hides the panel; right-click opens its settings.
- Stats: panel settings over the panel, to check the sections and each stat it shows, with icons to turn them all on or off, and an option to keep one section open at a time.
- Stats: total avoidance in Defense, without and with block.

### Changed
- Automation: "Keep the recipient after sending" moves to the new Mail addon.
- Unit frames: the target of target fades out of range by default, by its own distance from you.
- Options: descriptions no longer show as text. A small "i" beside the title of each page, option, tab and chart shows them in a tooltip.
- Stats: the panel shows two columns and stats at zero by default.

### Fixed
- Unit frames: a target close by is no longer faded when the game hides its group range; out of range goes by a class spell or the follow distance.
- Unit frames: the raid target icon shows when the game gives its index as a secret, centred on the health and power bars.
- Unit frames: a unit without power hides the power bar and gives its room to health.
- Unit frames: the combat and resting icons show again, with the client's own art (resting is animated).
- Bags: using an item from the bags (Hearthstone, a sleeping bag...) with the mouse still on it no longer shows "EternityUI_Bags was forbidden to call UNKNOWN()".
- Stats: the panel shows the same stats in the same format in and out of combat.

## 0.7.0 (2026-11-11)

### Added
- Blacklist: a new addon to keep your own list of players of either faction with the reason for each (`/bl`). Add them from a player's right-click menu or the list window; listed players are flagged in the tooltip, on target and when they join your group.
- Chat: shift-click an item (or any link) while writing in the messenger to put its link there; links in the conversation show their tooltip on mouseover.
- Chat: an option to play the whisper sound even while that conversation is open.

## 0.6.0 (2026-11-10)

### Added
- Objectives: a "This zone only" button beside the tracker's collapse button. One click tracks only the quests of your zone, following you as you travel; another gives your own back.

## 0.5.0 (2026-11-09)

### Added
- Unit frames: the unit's tooltip on mouseover, with an option to show it always, only out of combat or never.

### Fixed
- Chat: an error every time you left combat (since 0.4.0).

## 0.4.0 (2026-11-09)

### Added
- **Unit frames** (new addon): player, pet, target, target of target, focus, group, raid and group pets. Per-frame bars, texts, portraits, icons and colors, incoming heals and shields, range fade, buffs and debuffs with named filters, and a live preview.
- Five fonts: Roboto, Open Sans, Quicksand, Orbitron and Cormorant.
- Your own background image for the options, chat, quests and bags.
- Bags: lock slots so Sort leaves them alone.
- Automation: keep the mail recipient after sending.
- Mover: an Elements panel to choose which handles show, and a Mover button on each module's page.
- Sliders: click the value to type an exact number.
- Chat and Objectives: a lighter background in combat.
- Resources: font option.

### Changed
- Bugs: the Errors tab shows every session by default and remembers your pick.
- Options: the General and Appearance tabs scroll.

### Fixed
- Action bars: an error when giving the micro menu back to Blizzard.

## 0.3.0 (2026-11-09)

### Added
- Resources: number format (short, full or with a thousands separator).

## 0.2.0 (2026-11-09)

### Added
- **Auras** (new addon): your target's debuffs and your own buffs in separate frames, filtered by spell list, also in combat.
- Info bar: bag slots, level progress and durability items, a Content tab to switch and order them, and row layout options.
- Tooltip: spell IDs on buffs and debuffs, plus NPC, currency, mount, pet, toy, achievement and quest IDs.

## 0.1.6 (2026-11-08)

### Added
- **Bugs** (new addon): collects Lua errors, warnings and blocked actions to read, copy and clear (`/etbugs`).
- Bags: other characters' bags, banks and gold, and the saved guild bank.
- Info bar: a Performance tab showing where FPS go.
- Resources: background, border, corners and text look options.
- Mover: the toolbar can be dragged.

### Fixed
- Alerts: every class shows in the class filter.
- Objectives: the tracker no longer jumps between two spots. Moving it with the Mover is now off by default.
- Action bars: no "after combat" notice for pet and form changes.

## 0.1.5 (2026-11-07)

### Added
- **Resources** (new addon): power bar that follows druid forms, combo points and druid mana.
- **Swing timer** (new addon): split out of Cast bars.
- Options: a search box for settings and pages.
- Bags: a keyring check box.

### Changed
- Bags: Esc closes the bags and bank. Right click on the background no longer opens the options.

### Fixed
- Options: an error in the profile share box.

## 0.1.4 (2026-11-06)

### Added
- **Loot** (new addon): loot window, loot history (`/etloot`) and movable roll windows.
- The quest tracker can be placed with the Mover.

### Fixed
- Mover: the Edit Mode button works.

## 0.1.3 (2026-11-06)

### Fixed
- Minimap: collected buttons respond to clicks again.

## 0.1.2 (2026-11-06)

### Added
- **Buffs** (new addon): Blizzard's buff and debuff frames in the Mover.
- **Portraits** (new addon): theme class portraits over Blizzard's player, target, focus and party portraits.
- Five themes: Bubblegum, Sakura, Fuchsia, Cotton Candy and Borahae, with optional wallpapers.
- Mover: scaling.

### Changed
- Bags, chat, minimap, map, quests, action bars and alerts: assorted improvements.
- The options window opens over Blizzard's options instead of closing them.

### Fixed
- Map: the quest details parchment is kept.

## 0.1.1 (2026-11-05)

- Maintenance release, no player-facing changes.

## 0.1.0 (2026-11-05)

- First release: the core, options and Mover, plus Action bars, Alerts, Automation, Bags, Cast bars, Chat, Discs, Experience, Info bar, Map, Minimap, Objectives, Stats and Tooltip.
