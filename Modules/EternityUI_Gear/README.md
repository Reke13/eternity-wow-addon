# Eternity Gear

Equipment sets for Eternity, open with `/gear` (`/equipo`).

- **Sets:** save what you wear, all of it or only some slots (a slot can also be saved as empty). Put a set on with a click, a key, `/gear equip <set>` or from the bar or the column beside the character frame, and take it off to get back what you wore before. Copies of an item with another enchant, gems or rune count as different items, and the right copy is picked.
- **In combat:** the game only lets a secure action swap weapons in a fight. A set's key swaps its main hand, off hand and ranged at once, and the rest of the set goes on when the fight ends. Any other way of asking waits for the end of combat.
- **Automatic sets:** while mounted, swimming, in a zone or with a buff, and once when you change specialization. When the rule ends, what you wore before comes back.
- **What's missing:** the window and the chat say which items of a set you don't carry and where they are: your bank, or another character's bags, bank or mailbox (with Eternity Bags).
- **Trinket queue** (Trinkets tab): an ordered list per trinket slot. When the trinket you wear is spent, the first ready one goes on (out of combat: the game doesn't swap trinkets in a fight). Per trinket: Priority (replaces a ready one lower in the list), Keep, and a wait after use while its effect lasts. A trinket you put on yourself stays while it's ready.
- **Forms:** an automatic set for a stance or form (warrior stances, druid forms, stealth...).
- **Per set:** show or hide the helm and the cloak when it goes on, and hide a set from the menus, the bar and the column.
- **Tooltips:** an item's tooltip lists the sets it's in (an option).
- **Bank:** with the bank open, a set's items go to the bank or come back to the bags with one click.
- **Blizzard's equipment manager:** a set worn whole is saved there too (an option), so Eternity Bags marks its items, `/equipset` and macros know it, and Eternity Discs can hold it.
- **Minimap button** (an option): a button of its own on the minimap's edge, apart from Eternity's. It shows the set worn; click to pick a set, Shift-click to take it off, right-click for the window. Drag it around the map, or set its angle in the options.
- **Safe swaps:** an item that would bind to you when worn is never put on by a swap (the game asks first): it's reported so you put it on by hand once. A slot the game refuses (an off hand without dual wield) is reported instead of retried.
- **ItemRack:** its sets, events and trinket queues come over with one click. While ItemRack is loaded, keys, automatic sets and the set column stay off, so the two don't fight; the window offers to turn ItemRack off.

Commands: `/gear`, `/gear equip <set>`, `/gear toggle <set>[, <other set>]`, `/gear unequip [set]`, `/gear import`.

## Credits

Eternity Gear is based on **ItemRack** (ItemRack Universal 4.60) by **Gello**, **Rottenbeer**, **Roadblock** and **Bl4ut0**, released into the public domain. Its ideas and parts of its logic (item identity, set swapping, queuing swaps for the end of combat, weapon swaps from a key in combat, events, bank transfers) were ported and rewritten for Eternity. Thank you.

ItemRack's bundled libraries (LibStub, CallbackHandler, LibDataBroker, LibDBIcon) are not used or included here.
