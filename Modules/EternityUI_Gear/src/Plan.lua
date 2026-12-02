-- EternityUI_Gear: what to move to put a set on. Pure: it works on a snapshot of the inventory
-- (Swap.lua takes it from the game) and returns the moves in order, plus what it couldn't find.
--
--   inventory = {
--       equipped = { [slot] = item },                       -- what is worn now
--       bags = { { bag, slot, item, equipLoc, bind } },      -- equippable items carried (bind: it
--                                                            -- would bind once worn, so it's left
--                                                            -- out: the game would ask first)
--       bank = { { bag, slot, item } }?,                    -- only to say where a missing item is
--       free = { { bag, slot } },                            -- empty slots of normal bags
--       equipLoc = function(item) -> string?,                -- INVTYPE_* of any item
--   }
--
-- Moves, done one after the other:
--   { kind = "bag", slot, bag, bagSlot, item }   pick up from the bag, drop on the slot (what was
--                                                worn goes to that bag slot)
--   { kind = "swap", slot, from, item }          move a worn item to another slot (they trade)
--   { kind = "unequip", slot, bag, bagSlot }     take the slot off into an empty bag slot
--
-- An exact copy wins over another copy of the same item (other enchant or gems), and a copy worn
-- in a slot the set doesn't settle is used before one in the bags (rings and trinkets trade places).
--
-- Ported from ItemRack Universal 4.60 (public domain) by Gello, Rottenbeer, Roadblock and Bl4ut0.

---@type string, EternityUIGearNamespace
local _, ns = ...
local Items = ns.Items

---@class EternityUIGearPlan
local Plan = {}
ns.Plan = Plan

---@class EternityUIGearMove
---@field kind "bag"|"swap"|"unequip"
---@field slot integer
---@field bag integer?
---@field bagSlot integer?
---@field from integer?
---@field item string?

---@class EternityUIGearMissing
---@field slot integer
---@field item string
---@field where "bank"|"space"|"bind"|"refused"|nil nil = not with the character

local function copy(t)
    local c = {}
    for k, v in pairs(t or {}) do
        c[k] = v
    end
    return c
end

--- The slots of a set, in swap order.
---@param equip table<integer, any>
---@return integer[]
function Plan.Slots(equip)
    local list = {}
    for _, slot in ipairs(Items.SLOTS) do
        if equip[slot] ~= nil then
            list[#list + 1] = slot
        end
    end
    return list
end

--- Whether what is worn matches the set (exact copies; an empty slot must be empty).
---@param equip table<integer, any>
---@param equipped table<integer, string?>
---@return boolean
function Plan.IsWorn(equip, equipped)
    local any = false
    for slot, item in pairs(equip) do
        if type(slot) == "number" then
            any = true
            if Items.IsEmpty(item) then
                if equipped[slot] then
                    return false
                end
            elseif not Items.Same(item, equipped[slot]) then
                return false
            end
        end
    end
    return any
end

--- How many of the set's slots are worn as saved, and how many slots it has.
---@param equip table<integer, any>
---@param equipped table<integer, string?>
---@return integer worn, integer total
function Plan.Count(equip, equipped)
    local worn, total = 0, 0
    for slot, item in pairs(equip) do
        if type(slot) == "number" then
            total = total + 1
            if Items.IsEmpty(item) and not equipped[slot] or Items.Same(item, equipped[slot]) then
                worn = worn + 1
            end
        end
    end
    return worn, total
end

-- bind = true also looks at items that would bind when worn (only to say why one is missing).
local function findIn(list, item, exact, taken, bind)
    for i, entry in ipairs(list or {}) do
        if not taken[i] and entry.item and (bind or not entry.bind) then
            if exact and Items.Same(entry.item, item) or not exact and Items.SameBase(entry.item, item) then
                return i, entry
            end
        end
    end
    return nil
end

--- The moves that put the set on. only = { [slot] = true } limits them to those slots.
---@param equip table<integer, any>
---@param inventory table
---@param only table<integer, boolean>?
---@return EternityUIGearMove[] moves, EternityUIGearMissing[] missing
function Plan.Build(equip, inventory, only)
    local worn = copy(inventory.equipped)
    local bags = {}
    for i, entry in ipairs(inventory.bags or {}) do
        bags[i] = copy(entry)
    end
    local free = {}
    for i, entry in ipairs(inventory.free or {}) do
        free[i] = copy(entry)
    end
    local equipLoc = inventory.equipLoc or function()
        return nil
    end
    local moves, missing = {}, {}
    local usedBags = {}

    local wanted = {}
    for _, slot in ipairs(Plan.Slots(equip)) do
        if not only or only[slot] then
            wanted[slot] = equip[slot]
        end
    end
    -- A two-hander leaves no room for an off hand: the set's off hand is dropped.
    if wanted[16] and not Items.IsEmpty(wanted[16]) and equipLoc(wanted[16]) == "INVTYPE_2HWEAPON" then
        if wanted[17] and not Items.IsEmpty(wanted[17]) then
            wanted[17] = nil
        end
        -- What the off hand holds now has to come off first.
        if worn[17] and wanted[17] == nil then
            wanted[17] = 0
        end
    end

    -- A slot is settled once it holds what the set wants; nothing is taken from it after.
    local settled = {}
    for slot, item in pairs(wanted) do
        if Items.IsEmpty(item) and not worn[slot] or not Items.IsEmpty(item) and Items.Same(item, worn[slot]) then
            settled[slot] = true
        end
    end

    local function takeFree()
        local spot = table.remove(free, 1)
        return spot
    end

    local function unequip(slot)
        local spot = takeFree()
        if not spot then
            missing[#missing + 1] = { slot = slot, item = worn[slot], where = "space" }
            return false
        end
        moves[#moves + 1] = { kind = "unequip", slot = slot, bag = spot.bag, bagSlot = spot.slot }
        worn[slot] = nil
        return true
    end

    -- Empty slots first when one has to go before another goes in (the off hand before a two-hander).
    if wanted[17] ~= nil and Items.IsEmpty(wanted[17]) and worn[17] then
        if unequip(17) then
            settled[17] = true
        end
    end

    for _, slot in ipairs(Items.SLOTS) do
        local item = wanted[slot]
        -- An earlier trade may already have put the right item here.
        if item ~= nil and not settled[slot] and not Items.IsEmpty(item) and Items.Same(item, worn[slot]) then
            settled[slot] = true
        end
        if item ~= nil and not settled[slot] then
            if Items.IsEmpty(item) then
                if worn[slot] and unequip(slot) then
                    settled[slot] = true
                end
            else
                local done = false
                for _, exact in ipairs({ true, false }) do
                    if done then
                        break
                    end
                    -- Worn in another slot that isn't settled and that it can go to from here.
                    for other, otherItem in pairs(worn) do
                        if
                            other ~= slot
                            and not settled[other]
                            and (exact and Items.Same(otherItem, item) or not exact and Items.SameBase(otherItem, item))
                            and Items.Fits(equipLoc(otherItem), slot)
                        then
                            moves[#moves + 1] = { kind = "swap", slot = slot, from = other, item = otherItem }
                            worn[slot], worn[other] = otherItem, worn[slot]
                            done = true
                            break
                        end
                    end
                    if not done then
                        local index, entry = findIn(bags, item, exact, usedBags)
                        if index then
                            moves[#moves + 1] =
                                { kind = "bag", slot = slot, bag = entry.bag, bagSlot = entry.slot, item = entry.item }
                            local old = worn[slot]
                            worn[slot] = entry.item
                            if old then
                                -- What was worn takes its place in the bag and can be used later.
                                entry.item = old
                                entry.equipLoc = equipLoc(old)
                            else
                                usedBags[index] = true
                                free[#free + 1] = { bag = entry.bag, slot = entry.slot }
                            end
                            done = true
                        end
                    end
                end
                if done then
                    settled[slot] = true
                else
                    local where
                    if findIn(bags, item, false, usedBags, true) then
                        where = "bind"
                    elseif findIn(inventory.bank, item, true, {}) or findIn(inventory.bank, item, false, {}) then
                        where = "bank"
                    end
                    missing[#missing + 1] = { slot = slot, item = item, where = where }
                end
            end
        end
    end
    return moves, missing
end
