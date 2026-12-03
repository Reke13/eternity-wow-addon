-- EternityUI_Gear: a set's items between the bags and the bank, while the bank is open.
--   * To the bank: the set's items in the bags (what is worn stays on).
--   * From the bank: the set's items in the bank, into the bags.
-- Each item goes to an empty slot of a normal bag or bank bag; it stops with a message when there's
-- no room left. Never in combat (the bank can't be open then anyway).
--
-- Ported from ItemRack Universal 4.60 (public domain) by Gello, Rottenbeer, Roadblock and Bl4ut0.

---@type string, EternityUIGearNamespace
local _, ns = ...
local L = ns.L
local Items, Data, Swap = ns.Items, ns.Data, ns.Swap

---@class EternityUIGearBank
local Bank = {}
ns.Bank = Bank

local function secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local function freeSlots(bags)
    local list = {}
    for _, bag in ipairs(bags) do
        local family = 0
        if C_Container.GetContainerNumFreeSlots then
            local _, f = C_Container.GetContainerNumFreeSlots(bag)
            family = type(f) == "number" and not secret(f) and f or 0
        end
        if family == 0 then
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                if not C_Container.GetContainerItemInfo(bag, slot) then
                    list[#list + 1] = { bag = bag, slot = slot }
                end
            end
        end
    end
    return list
end

local function setItems(bags, equip)
    local list, taken = {}, {}
    for _, bag in ipairs(bags) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local item = info and not secret(info.hyperlink) and Items.FromLink(info.hyperlink)
            if item then
                for setSlot, wanted in pairs(equip) do
                    if
                        type(setSlot) == "number"
                        and not taken[setSlot]
                        and not Items.IsEmpty(wanted)
                        and Items.Same(wanted, item)
                    then
                        taken[setSlot] = true
                        list[#list + 1] = { bag = bag, slot = slot, locked = info.isLocked }
                        break
                    end
                end
            end
        end
    end
    return list
end

--- Moves a set's items to the bank ("to") or to the bags ("from"). Returns how many moved and
--- how many had no room.
---@param name string
---@param direction "to"|"from"
---@return integer moved, integer stuck
function Bank.Move(name, direction)
    local set = Data:Get(name)
    if not set or not Swap.bankOpen or InCombatLockdown() then
        return 0, 0
    end
    local bags, bank = Swap.Bags(), Swap.BankBags()
    local sources = setItems(direction == "to" and bags or bank, set.equip)
    local spots = freeSlots(direction == "to" and bank or bags)
    local moved, stuck = 0, 0
    for _, source in ipairs(sources) do
        if not source.locked then
            local spot = table.remove(spots, 1)
            if not spot then
                stuck = stuck + 1
            else
                ClearCursor()
                C_Container.PickupContainerItem(source.bag, source.slot)
                if CursorHasItem() then
                    C_Container.PickupContainerItem(spot.bag, spot.slot)
                    if CursorHasItem() then
                        ClearCursor()
                    else
                        moved = moved + 1
                    end
                end
            end
        end
    end
    if stuck > 0 then
        ns.Print(L.BANK_FULL:format(stuck))
    end
    return moved, stuck
end

--- How many of a set's items are in the bags (not worn) and in the bank (while it's open).
---@param name string
---@return integer inBags, integer inBank
function Bank.Counts(name)
    local set = Data:Get(name)
    if not set or not Swap.bankOpen then
        return 0, 0
    end
    return #setItems(Swap.Bags(), set.equip), #setItems(Swap.BankBags(), set.equip)
end
