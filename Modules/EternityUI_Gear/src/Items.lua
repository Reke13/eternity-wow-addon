-- EternityUI_Gear: item identity and the character's slots. Pure functions (no game calls), so the
-- tests can drive them.
--
-- An item is kept as ItemRack keeps it: its item string without "item:" (itemID:enchant:gem1:gem2:
-- gem3:gem4:suffix:unique:level:spec:...). Two copies are "the same" when the item, the enchant, the
-- gems, the random suffix and an engraved rune (modifier 28) match; the level, unique ID and the
-- rest don't count, so a set saved at level 59 still finds its items at 60.
--
-- Ported from ItemRack Universal 4.60 (public domain) by Gello, Rottenbeer, Roadblock and Bl4ut0.

---@type string, EternityUIGearNamespace
local _, ns = ...

---@class EternityUIGearItems
local Items = {}
ns.Items = Items

-- The slots a set can hold, in the order they are swapped: weapons first (a two-hander must go in
-- before the off hand can be chosen), then the rest, ammo last.
Items.SLOTS = { 16, 17, 18, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 19, 0 }

-- Slot names for GetInventorySlotInfo and the character frame's buttons (Character<name>).
Items.SLOT_NAMES = {
    [0] = "AmmoSlot",
    [1] = "HeadSlot",
    [2] = "NeckSlot",
    [3] = "ShoulderSlot",
    [4] = "ShirtSlot",
    [5] = "ChestSlot",
    [6] = "WaistSlot",
    [7] = "LegsSlot",
    [8] = "FeetSlot",
    [9] = "WristSlot",
    [10] = "HandsSlot",
    [11] = "Finger0Slot",
    [12] = "Finger1Slot",
    [13] = "Trinket0Slot",
    [14] = "Trinket1Slot",
    [15] = "BackSlot",
    [16] = "MainHandSlot",
    [17] = "SecondaryHandSlot",
    [18] = "RangedSlot",
    [19] = "TabardSlot",
}

-- Slots the game lets you swap in combat (only through a secure action: a key or a macro).
Items.COMBAT_SLOTS = { [16] = true, [17] = true, [18] = true }

-- Which slots an equip location can go to.
local FITS = {
    INVTYPE_HEAD = { 1 },
    INVTYPE_NECK = { 2 },
    INVTYPE_SHOULDER = { 3 },
    INVTYPE_BODY = { 4 },
    INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 },
    INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 },
    INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 },
    INVTYPE_SHIELD = { 17 },
    INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 18 },
    INVTYPE_THROWN = { 18 },
    INVTYPE_RANGEDRIGHT = { 18 },
    INVTYPE_RELIC = { 18 },
    INVTYPE_TABARD = { 19 },
    INVTYPE_AMMO = { 0 },
}

--- Whether an item of that equip location can go in slot.
---@param equipLoc string?
---@param slot integer
---@return boolean
function Items.Fits(equipLoc, slot)
    for _, s in ipairs(FITS[equipLoc or ""] or {}) do
        if s == slot then
            return true
        end
    end
    return false
end

--- The slots an equip location can go to.
---@param equipLoc string?
---@return integer[]
function Items.SlotsFor(equipLoc)
    return FITS[equipLoc or ""] or {}
end

--- The stored form of an item link or item string ("12345:0:..."), or nil.
---@param link string?
---@return string?
function Items.FromLink(link)
    if type(link) ~= "string" then
        return nil
    end
    local body = link:match("item:([%-%d:]+)")
    if body then
        return body
    end
    if link:match("^%d+[%-%d:]*$") then
        return link
    end
    return nil
end

--- The item ID of a stored item (or a number), or nil.
---@param item string|number?
---@return integer?
function Items.ID(item)
    if type(item) == "number" then
        return item > 0 and item or nil
    end
    if type(item) ~= "string" then
        return nil
    end
    local id = tonumber(item:match("^(%d+)"))
    return id and id > 0 and id or nil
end

--- Whether a set entry means "this slot empty".
---@param item any
---@return boolean
function Items.IsEmpty(item)
    return item == 0 or item == "0" or item == ""
end

local function fields(item)
    local list = {}
    -- Empty fields are kept: "1::3" is { "1", "", "3" }.
    for field in (item .. ":"):gmatch("([^:]*):") do
        list[#list + 1] = field
    end
    return list
end

local function num(text)
    return tonumber(text) or 0
end

--- The rune engraved on an item (modifier 28), or 0. Fields after the bonus IDs are pairs of
--- modifier type and value.
local function rune(list)
    local bonusCount = num(list[13])
    local at = 14 + bonusCount
    local modifiers = num(list[at])
    for i = 0, modifiers - 1 do
        local kind = num(list[at + 1 + i * 2])
        if kind == 28 then
            return num(list[at + 2 + i * 2])
        end
    end
    return 0
end

--- What identifies a copy: item, enchant, gems, suffix and rune ("19019:1900:0:0:0:0:0:0").
---@param item string|number?
---@return string?
function Items.Key(item)
    if type(item) == "number" then
        return item > 0 and (item .. ":0:0:0:0:0:0:0") or nil
    end
    if type(item) ~= "string" or Items.ID(item) == nil then
        return nil
    end
    local f = fields(item)
    return table.concat({
        f[1],
        num(f[2]),
        num(f[3]),
        num(f[4]),
        num(f[5]),
        num(f[6]),
        num(f[7]),
        rune(f),
    }, ":")
end

--- Whether two stored items are the same copy (see Key).
---@param a string|number?
---@param b string|number?
---@return boolean
function Items.Same(a, b)
    local ka, kb = Items.Key(a), Items.Key(b)
    return ka ~= nil and ka == kb
end

--- Whether two stored items are the same item, whatever its enchant or gems.
---@param a string|number?
---@param b string|number?
---@return boolean
function Items.SameBase(a, b)
    local ia = Items.ID(a)
    return ia ~= nil and ia == Items.ID(b)
end

--- A link the client can show for a stored item ("item:12345:...").
---@param item string|number
---@return string
function Items.ItemString(item)
    if type(item) == "number" then
        return "item:" .. item
    end
    return "item:" .. item
end
