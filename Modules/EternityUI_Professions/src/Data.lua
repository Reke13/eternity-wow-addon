-- EternityUI_Professions: what is known about each profession, saved per character in
-- EternityUIProfessionsDB so a profession's recipes can be read while another one is open (or
-- none is). A snapshot is taken from the open profession (C_TradeSkillUI) each time it changes;
-- recipe schematics and categories don't change, so they're read once per recipe.
--   * Reagent counts come from the bags, the bank (C_Item.GetItemCount) and, for the other
--     characters, from what Eternity Bags saves (EternityUIBagsDB), when that addon is on. No
--     module depends on another: without it, other characters simply count nothing.
--   * Item details (type, slot, level) are asked for once and come back with
--     GET_ITEM_INFO_RECEIVED; until then a filter on them lets the recipe through.

---@type string, EternityUIProfessionsNamespace
local _, ns = ...

local SCHEMA_VERSION = 1

-- Enum.TradeskillRelativeDifficulty, by name (the client's enum when it has one).
local RD = Enum.TradeskillRelativeDifficulty or { Optimal = 0, Medium = 1, Easy = 2, Trivial = 3 }
local DIFFICULTY = {
    [RD.Optimal or 0] = "optimal",
    [RD.Medium or 1] = "medium",
    [RD.Easy or 2] = "easy",
    [RD.Trivial or 3] = "trivial",
}

---@class EternityUIProfessionsReagent
---@field item integer itemID
---@field count integer needed per craft

---@class EternityUIProfessionsRecipe
---@field id integer recipeID (the recipe's spell)
---@field name string
---@field icon integer|string?
---@field cat integer? categoryID
---@field diff string optimal | medium | easy | trivial
---@field ups integer? skill points a craft can give
---@field ilvl integer? the recipe's item level
---@field trivial integer? the skill at which it turns gray (the client gives no "learned at" level)
---@field item integer? itemID it makes
---@field min integer? how many a craft makes, at least
---@field max integer?
---@field reagents EternityUIProfessionsReagent[]
---@field needs string[]? requirements (a station: an anvil, a forge...)
---@field cd number? time() when its cooldown ends
---@field link string? the recipe's hyperlink
---@field order integer position in the client's list

---@class EternityUIProfessionsCategory
---@field name string
---@field parent integer?
---@field order integer?

---@class EternityUIProfessionsSnapshot
---@field id integer the profession's skill line (what OpenTradeSkill takes)
---@field name string
---@field icon integer|string?
---@field skill integer?
---@field maxSkill integer?
---@field updated number? time() of the scan
---@field recipes EternityUIProfessionsRecipe[]
---@field categories table<integer, EternityUIProfessionsCategory>

---@class EternityUIProfessionsData
---@field db table? EternityUIProfessionsDB once bound
local Data = {}
ns.Data = Data

Data.DIFFICULTIES = { "optimal", "medium", "easy", "trivial" }

local function secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

--- A plain number, or nil (secret, missing or not a number).
local function number(value)
    if value == nil or secret(value) or type(value) ~= "number" then
        return nil
    end
    return value
end

--- Our name for a relative difficulty (0-3).
---@param value integer?
---@return string
function Data.Difficulty(value)
    return DIFFICULTY[value or -1] or "trivial"
end

-- Saved data --------------------------------------------------------------------------------

local function charKey()
    local name = UnitName("player") or "?"
    local realm = GetRealmName and GetRealmName() or "?"
    return realm .. "/" .. name
end

--- Binds EternityUIProfessionsDB (the client loads it before ADDON_LOADED of this addon).
---@return table
function Data:Bind()
    if self.db then
        return self.db
    end
    local db = _G.EternityUIProfessionsDB
    if type(db) ~= "table" then
        db = {}
    end
    db.version = SCHEMA_VERSION
    db.chars = type(db.chars) == "table" and db.chars or {}
    db.favorites = type(db.favorites) == "table" and db.favorites or {}
    db.filters = type(db.filters) == "table" and db.filters or {}
    db.window = type(db.window) == "table" and db.window or {}
    -- Left by the crafting queue of 0.11 and 0.12 (since removed), on every character.
    db.window.queue = nil
    for _, char in pairs(db.chars) do
        if type(char) == "table" then
            char.queue = nil
        end
    end
    _G.EternityUIProfessionsDB = db
    self.db = db
    return db
end

--- This character's saved data: { professions = { [skillLine] = snapshot } }.
---@return table
function Data:Char()
    local db = self:Bind()
    local key = charKey()
    local char = db.chars[key]
    if type(char) ~= "table" then
        char = {}
        db.chars[key] = char
    end
    char.professions = type(char.professions) == "table" and char.professions or {}
    return char
end

---@param id integer
---@return EternityUIProfessionsSnapshot?
function Data:Snapshot(id)
    return self:Char().professions[id]
end

--- A recipe from any of this character's snapshots.
---@param recipeID integer
---@return EternityUIProfessionsRecipe?, EternityUIProfessionsSnapshot?
function Data:Recipe(recipeID)
    for _, snapshot in pairs(self:Char().professions) do
        for _, recipe in ipairs(snapshot.recipes or {}) do
            if recipe.id == recipeID then
                return recipe, snapshot
            end
        end
    end
    return nil
end

---@param recipeID integer
---@return boolean
function Data:IsFavorite(recipeID)
    return self:Bind().favorites[recipeID] == true
end

---@param recipeID integer
---@param on boolean
function Data:SetFavorite(recipeID, on)
    self:Bind().favorites[recipeID] = on and true or nil
end

-- The open profession -----------------------------------------------------------------------

local TS = C_TradeSkillUI or {}
Data.TS = TS -- the client's C_TradeSkillUI (tests replace its functions)

--- Whether the open trade skill is one of the player's own (not someone's link, the guild's or
--- an NPC's), and ready to be read.
---@return boolean
function Data.OwnTradeSkillOpen()
    if not TS.IsTradeSkillReady or not TS.IsTradeSkillReady() then
        return false
    end
    if TS.IsTradeSkillLinked and TS.IsTradeSkillLinked() then
        return false
    end
    if TS.IsTradeSkillGuild and TS.IsTradeSkillGuild() then
        return false
    end
    if TS.IsNPCCrafting and TS.IsNPCCrafting() then
        return false
    end
    return Data.OpenProfessionID() ~= nil
end

--- Whether the open trade skill belongs to someone else (a link, the guild or an NPC).
---@return boolean
function Data.ForeignTradeSkillOpen()
    return (TS.IsTradeSkillLinked and TS.IsTradeSkillLinked())
        or (TS.IsTradeSkillGuild and TS.IsTradeSkillGuild())
        or (TS.IsNPCCrafting and TS.IsNPCCrafting())
        or false
end

--- The skill line of the open profession, or nil.
---@return integer?
function Data.OpenProfessionID()
    local base = TS.GetBaseProfessionInfo and TS.GetBaseProfessionInfo()
    local id = base and number(base.professionID)
    if id and id ~= 0 then
        return id
    end
    return nil
end

local function recipeIDs()
    if TS.GetAllRecipeIDs then
        local all = TS.GetAllRecipeIDs()
        if all and #all > 0 then
            return all
        end
    end
    return TS.GetFilteredRecipeIDs and TS.GetFilteredRecipeIDs() or {}
end

-- The basic reagents of a recipe: { item, count } (optional and finishing ones are left out).
local function reagentsOf(recipeID)
    local schematic = TS.GetRecipeSchematic and TS.GetRecipeSchematic(recipeID, false)
    local list = {}
    if not schematic then
        return list, nil
    end
    local basic = Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
        local isBasic = (basic == nil or slot.reagentType == basic) and slot.required ~= false
        local reagent = slot.reagents and slot.reagents[1]
        local item = reagent and number(reagent.itemID)
        if isBasic and item then
            list[#list + 1] = { item = item, count = number(slot.quantityRequired) or 1 }
        end
    end
    return list, schematic
end

local function requirementsOf(recipeID)
    local list = TS.GetRecipeRequirements and TS.GetRecipeRequirements(recipeID)
    if not list or #list == 0 then
        return nil
    end
    local names = {}
    for _, requirement in ipairs(list) do
        if type(requirement.name) == "string" and not secret(requirement.name) then
            names[#names + 1] = requirement.name
        end
    end
    return #names > 0 and names or nil
end

--- Unmet requirements of a recipe of the open profession ("Anvil"...), or nil if all are met.
---@param recipeID integer
---@return string[]?
function Data.UnmetRequirements(recipeID)
    local list = TS.GetRecipeRequirements and TS.GetRecipeRequirements(recipeID)
    local unmet
    for _, requirement in ipairs(list or {}) do
        if requirement.met == false then
            unmet = unmet or {}
            unmet[#unmet + 1] = type(requirement.name) == "string" and requirement.name or "?"
        end
    end
    return unmet
end

local function cooldownEnd(recipeID)
    if not TS.GetRecipeCooldown then
        return nil
    end
    local seconds = number(TS.GetRecipeCooldown(recipeID))
    if seconds and seconds > 0 then
        return time() + seconds
    end
    return nil
end

--- Reads the open profession into this character's snapshot and returns it. Schematics already
--- read are kept: only what changes (difficulty, learned, cooldown, skill) is read again.
---@return EternityUIProfessionsSnapshot?
function Data:Scan()
    if not Data.OwnTradeSkillOpen() then
        return nil
    end
    local base = TS.GetBaseProfessionInfo()
    local child = TS.GetChildProfessionInfo and TS.GetChildProfessionInfo()
    local id = Data.OpenProfessionID()
    local char = self:Char()
    local old = char.professions[id]
    local known = {}
    for _, recipe in ipairs(old and old.recipes or {}) do
        known[recipe.id] = recipe
    end
    local snapshot = {
        id = id,
        name = base.professionName or (old and old.name) or "?",
        icon = old and old.icon,
        skill = nil,
        maxSkill = nil,
        updated = time(),
        recipes = {},
        categories = old and old.categories or {},
    }
    -- The skill as Blizzard's rank bar reads it (Professions.GetProfessionInfo): the child
    -- profession's, unless its ID is 0 (then it's all zeros), in which case the base one's.
    local rank = (child and number(child.professionID) and child.professionID ~= 0) and child or base
    if (number(rank.maxSkillLevel) or 0) <= 0 and rank ~= base then
        rank = base
    end
    snapshot.skill = number(rank.skillLevel)
    snapshot.maxSkill = number(rank.maxSkillLevel)
    if TS.GetTradeSkillTexture then
        snapshot.icon = TS.GetTradeSkillTexture(id) or snapshot.icon
    end
    for order, recipeID in ipairs(recipeIDs()) do
        local info = TS.GetRecipeInfo(recipeID)
        if info and info.learned ~= false and not info.isDummyRecipe and not info.isGatheringRecipe then
            local recipe = known[recipeID]
            if not recipe then
                local reagents, schematic = reagentsOf(recipeID)
                recipe = {
                    id = recipeID,
                    reagents = reagents,
                    item = schematic and number(schematic.outputItemID),
                    min = schematic and number(schematic.quantityMin),
                    max = schematic and number(schematic.quantityMax),
                    needs = requirementsOf(recipeID),
                }
                if not recipe.item and TS.GetRecipeOutputItemData then
                    local output = TS.GetRecipeOutputItemData(recipeID)
                    recipe.item = output and number(output.itemID)
                end
            end
            recipe.name = info.name or recipe.name or "?"
            recipe.icon = info.icon or recipe.icon
            recipe.cat = number(info.categoryID)
            recipe.diff = Data.Difficulty(number(info.relativeDifficulty))
            recipe.ups = number(info.numSkillUps)
            recipe.ilvl = number(info.itemLevel)
            recipe.trivial = number(info.maxTrivialLevel)
            recipe.link = type(info.hyperlink) == "string" and info.hyperlink or recipe.link
            recipe.cd = cooldownEnd(recipeID)
            recipe.order = order
            snapshot.recipes[#snapshot.recipes + 1] = recipe
            self:Category(snapshot, recipe.cat)
        end
    end
    char.professions[id] = snapshot
    return snapshot
end

--- Reads a category and its parents into the snapshot, once.
---@param snapshot EternityUIProfessionsSnapshot
---@param categoryID integer?
function Data:Category(snapshot, categoryID)
    local guard = 0
    while categoryID and not snapshot.categories[categoryID] and guard < 8 do
        guard = guard + 1
        local info = TS.GetCategoryInfo and TS.GetCategoryInfo(categoryID)
        if not info then
            return
        end
        local parent = number(info.parentCategoryID)
        snapshot.categories[categoryID] = {
            name = type(info.name) == "string" and info.name or "?",
            parent = parent ~= 0 and parent or nil,
            order = number(info.uiOrder),
        }
        categoryID = parent ~= 0 and parent or nil
    end
end

-- A category's chain, from its root down to it.
local function pathOf(snapshot, categoryID)
    local path, guard = {}, 0
    while categoryID and guard < 8 do
        guard = guard + 1
        table.insert(path, 1, categoryID)
        local info = snapshot.categories[categoryID]
        if not info or not info.parent or not snapshot.categories[info.parent] then
            break
        end
        categoryID = info.parent
    end
    return path
end

local sharedRoots = setmetatable({}, { __mode = "k" }) -- snapshot -> { root, count }

--- The root category every recipe of a snapshot sits under (often the profession itself:
--- "Blacksmithing"), or nil when they don't share one.
---@param snapshot EternityUIProfessionsSnapshot
---@return integer?
function Data.SharedRoot(snapshot)
    local cached = sharedRoots[snapshot]
    if cached and cached.count == #snapshot.recipes then
        return cached.root
    end
    local root, shared = nil, true
    for _, recipe in ipairs(snapshot.recipes) do
        local first = pathOf(snapshot, recipe.cat)[1]
        if root == nil then
            root = first
        elseif first ~= root then
            shared = false
            break
        end
    end
    root = shared and root or nil
    sharedRoots[snapshot] = { root = root, count = #snapshot.recipes }
    return root
end

--- The category a recipe is grouped under: the first level of its chain, or the second when every
--- recipe shares the first (a root that's just the profession's own name says nothing).
---@param snapshot EternityUIProfessionsSnapshot
---@param categoryID integer?
---@return integer?
function Data.TopCategory(snapshot, categoryID)
    local path = pathOf(snapshot, categoryID)
    if #path == 0 then
        return categoryID
    end
    if #path >= 2 and path[1] == Data.SharedRoot(snapshot) then
        return path[2]
    end
    return path[1]
end

-- The player's professions ------------------------------------------------------------------

--- The player's professions that have a crafting window: { id, name, icon, skill, maxSkill },
--- in the spellbook's order, plus any snapshot of a profession the client didn't list.
---@return table[]
function Data:Professions()
    local list, seen = {}, {}
    local indices = GetProfessions and { GetProfessions() } or {}
    for i = 1, 7 do
        local index = indices[i]
        if index then
            local name, icon, rank, maxRank, _, offset, skillLine = GetProfessionInfo(index)
            local crafting = true
            if C_SpellBook and C_SpellBook.GetSpellBookItemInfo and TS.CanTradeSkillShowCraftingUI then
                local item = Enum.SpellBookSpellBank
                    and C_SpellBook.GetSpellBookItemInfo((offset or 0) + 1, Enum.SpellBookSpellBank.Player)
                crafting = item ~= nil and item.spellID ~= nil and TS.CanTradeSkillShowCraftingUI(item.spellID)
            end
            skillLine = number(skillLine)
            if skillLine and crafting and not seen[skillLine] then
                seen[skillLine] = true
                list[#list + 1] =
                    { id = skillLine, name = name, icon = icon, skill = number(rank), maxSkill = number(maxRank) }
            end
        end
    end
    for id, snapshot in pairs(self:Char().professions) do
        if not seen[id] then
            -- Only when the client listed nothing (a stale snapshot of a dropped profession stays out).
            if #indices == 0 then
                list[#list + 1] = {
                    id = id,
                    name = snapshot.name,
                    icon = snapshot.icon,
                    skill = snapshot.skill,
                    maxSkill = snapshot.maxSkill,
                }
            end
        end
    end
    return list
end

-- Reagent counts ----------------------------------------------------------------------------

Data.SOURCES = { "bags", "bank", "alts" }

--- What the other characters carry of an item, from Eternity Bags' saved data (0 without it).
---@param itemID integer
---@return integer
function Data.OnOtherCharacters(itemID)
    local db = _G.EternityUIBagsDB
    if type(db) ~= "table" or type(db.realms) ~= "table" then
        return 0
    end
    local me, myRealm = UnitName("player"), GetRealmName and GetRealmName()
    local total = 0
    for realm, chars in pairs(db.realms) do
        if type(chars) == "table" then
            for name, char in pairs(chars) do
                if type(char) == "table" and not (realm == myRealm and name == me) then
                    for _, place in ipairs({ "bags", "bank", "mail" }) do
                        local counts = char[place]
                        local count = type(counts) == "table" and counts[itemID]
                        if type(count) == "number" then
                            total = total + count
                        end
                    end
                end
            end
        end
    end
    return total
end

--- Whether Eternity Bags has saved other characters' inventories.
---@return boolean
function Data.HasOtherCharacters()
    local db = _G.EternityUIBagsDB
    return type(db) == "table" and type(db.realms) == "table" and next(db.realms) ~= nil
end

--- How many of an item count for a source: "bags", "bank" (bags and bank) or "alts" (also the
--- other characters).
---@param itemID integer
---@param source string?
---@return integer
function Data.Have(itemID, source)
    local count
    if source == "bags" then
        count = C_Item.GetItemCount(itemID, false, false, false)
    else
        count = C_Item.GetItemCount(itemID, true, false, true)
    end
    count = number(count) or 0
    if source == "alts" then
        count = count + Data.OnOtherCharacters(itemID)
    end
    return count
end

local castTimes = {} -- recipeID -> seconds (0: instant), for the session

--- How long one craft takes, in seconds (the recipe spell's cast time), or nil if unknown.
---@param recipeID integer
---@return number?
function Data.CraftTime(recipeID)
    local cached = castTimes[recipeID]
    if cached then
        return cached
    end
    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(recipeID)
    local ms = info and number(info.castTime)
    if not ms then
        return nil
    end
    castTimes[recipeID] = ms / 1000
    return castTimes[recipeID]
end

--- A duration as text: "3 s", "1 min 30 s", "2 h 5 min".
---@param seconds number
---@return string
function Data.FormatTime(seconds, L)
    seconds = math.max(0, math.floor(seconds + 0.5))
    if seconds < 60 then
        return L.TIME_S:format(seconds)
    elseif seconds < 3600 then
        local s = seconds % 60
        return s > 0 and L.TIME_MS:format(math.floor(seconds / 60), s) or L.TIME_M:format(seconds / 60)
    end
    return L.TIME_HM:format(math.floor(seconds / 3600), math.floor(seconds % 3600 / 60))
end

--- How many crafts the reagents allow, given a count function. A recipe without reagents
--- (rare) can always be made: it counts as 999.
---@param recipe EternityUIProfessionsRecipe
---@param have fun(itemID: integer): integer
---@return integer
function Data.Craftable(recipe, have)
    local best
    for _, reagent in ipairs(recipe.reagents or {}) do
        local n = math.floor(have(reagent.item) / math.max(reagent.count, 1))
        best = best and math.min(best, n) or n
    end
    return best or 999
end

-- Item details ------------------------------------------------------------------------------

local details = {} -- itemID -> { class, sub, slot, ilvl, req, name, quality } (session cache)
local asked = {}

--- What a filter needs to know of an item: class, subclass and slot right away
--- (GetItemInfoInstant), name, quality, item level and required level once the client has it.
---@param itemID integer?
---@return table?
function Data.Item(itemID)
    if not itemID then
        return nil
    end
    local entry = details[itemID]
    if entry and entry.name then
        return entry
    end
    if not entry then
        local _, _, _, slot, _, class, sub = C_Item.GetItemInfoInstant(itemID)
        entry = { class = number(class), sub = number(sub), slot = slot ~= "" and slot or nil }
        details[itemID] = entry
    end
    local info = _G.GetItemInfo or C_Item.GetItemInfo
    local name, _, quality, ilvl, req = info(itemID)
    if name then
        entry.name, entry.quality, entry.ilvl, entry.req = name, quality, number(ilvl), number(req)
    elseif not asked[itemID] and C_Item.RequestLoadItemDataByID then
        asked[itemID] = true
        C_Item.RequestLoadItemDataByID(itemID)
    end
    return entry
end

-- Equip slots in the order the character sheet goes, head to feet, then hands and bags. A robe
-- is a chest piece.
local SLOT_ORDER = {
    "INVTYPE_HEAD",
    "INVTYPE_NECK",
    "INVTYPE_SHOULDER",
    "INVTYPE_CLOAK",
    "INVTYPE_CHEST",
    "INVTYPE_BODY",
    "INVTYPE_TABARD",
    "INVTYPE_WRIST",
    "INVTYPE_HAND",
    "INVTYPE_WAIST",
    "INVTYPE_LEGS",
    "INVTYPE_FEET",
    "INVTYPE_FINGER",
    "INVTYPE_TRINKET",
    "INVTYPE_WEAPON",
    "INVTYPE_2HWEAPON",
    "INVTYPE_WEAPONMAINHAND",
    "INVTYPE_WEAPONOFFHAND",
    "INVTYPE_SHIELD",
    "INVTYPE_HOLDABLE",
    "INVTYPE_RANGED",
    "INVTYPE_RANGEDRIGHT",
    "INVTYPE_THROWN",
    "INVTYPE_RELIC",
    "INVTYPE_AMMO",
    "INVTYPE_BAG",
    "INVTYPE_QUIVER",
}
local SLOT_RANK = {}
for rank, slot in ipairs(SLOT_ORDER) do
    SLOT_RANK[slot] = rank
end
local SLOT_ALIAS = { INVTYPE_ROBE = "INVTYPE_CHEST" }

-- The character sheet's slot of each equip type (its empty-slot texture is the slot's icon).
local SLOT_FRAME = {
    INVTYPE_HEAD = "HeadSlot",
    INVTYPE_NECK = "NeckSlot",
    INVTYPE_SHOULDER = "ShoulderSlot",
    INVTYPE_CLOAK = "BackSlot",
    INVTYPE_CHEST = "ChestSlot",
    INVTYPE_BODY = "ShirtSlot",
    INVTYPE_TABARD = "TabardSlot",
    INVTYPE_WRIST = "WristSlot",
    INVTYPE_HAND = "HandsSlot",
    INVTYPE_WAIST = "WaistSlot",
    INVTYPE_LEGS = "LegsSlot",
    INVTYPE_FEET = "FeetSlot",
    INVTYPE_FINGER = "Finger0Slot",
    INVTYPE_TRINKET = "Trinket0Slot",
    INVTYPE_WEAPON = "MainHandSlot",
    INVTYPE_2HWEAPON = "MainHandSlot",
    INVTYPE_WEAPONMAINHAND = "MainHandSlot",
    INVTYPE_WEAPONOFFHAND = "SecondaryHandSlot",
    INVTYPE_SHIELD = "SecondaryHandSlot",
    INVTYPE_HOLDABLE = "SecondaryHandSlot",
    INVTYPE_RANGED = "MainHandSlot",
    INVTYPE_RANGEDRIGHT = "MainHandSlot",
    INVTYPE_THROWN = "MainHandSlot",
    INVTYPE_RELIC = "MainHandSlot",
}
local BAG_ICON = "Interface\\Icons\\INV_Misc_Bag_08"

--- The icon of an equip slot: the character sheet's empty slot (a bag for bags).
---@param slot string
---@return integer|string
function Data.SlotIcon(slot)
    local frame = SLOT_FRAME[slot]
    if frame and C_PaperDollInfo and C_PaperDollInfo.GetInventorySlotInfo then
        local ok, _, texture = pcall(C_PaperDollInfo.GetInventorySlotInfo, frame)
        if ok and texture then
            return texture
        end
    end
    return BAG_ICON
end

--- Where an equip slot goes in the character sheet's order (head to feet, then hands).
---@param slot string
---@return integer
function Data.SlotRank(slot)
    return SLOT_RANK[slot] or 99
end

--- The subgroup of a recipe in the list: the made item's slot, or, for what isn't worn, its kind
--- (item subclass). Returns key, name and rank (slots first, head to feet).
---@param recipe EternityUIProfessionsRecipe
---@return string, string?, integer
function Data.Subgroup(recipe)
    local item = Data.Item(recipe.item)
    if not item then
        return "other", nil, 9999
    end
    local slot = item.slot and (SLOT_ALIAS[item.slot] or item.slot)
    if slot and slot ~= "INVTYPE_NON_EQUIP_IGNORE" and slot ~= "INVTYPE_NON_EQUIP" then
        local name = _G[slot]
        return slot, type(name) == "string" and name or slot, SLOT_RANK[slot] or 99
    end
    if item.class then
        local name
        local subInfo = C_Item.GetItemSubClassInfo or _G.GetItemSubClassInfo
        if item.sub and subInfo then
            name = subInfo(item.class, item.sub)
        end
        if not name or name == "" then
            local classInfo = C_Item.GetItemClassInfo or _G.GetItemClassInfo
            name = classInfo and classInfo(item.class)
        end
        return "c" .. item.class .. ":" .. (item.sub or 0), name, 100 + item.class
    end
    return "other", nil, 9999
end

--- An item's name if the client has it (asking for it otherwise).
---@param itemID integer
---@return string?
function Data.ItemName(itemID)
    local entry = Data.Item(itemID)
    return entry and entry.name
end

-- Links --------------------------------------------------------------------------------------
-- What a Shift+click hands to Blizzard's HandleModifiedItemClick, as its profession window does.

--- A link we can pass on: a plain, non-empty string (never a secret one).
local function plainLink(value)
    if type(value) == "string" and not secret(value) and value ~= "" then
        return value
    end
    return nil
end

--- An item's link, as Blizzard's ItemUtil.GetItemHyperlink reads it; nil until the client has it.
---@param itemID integer?
---@return string?
function Data.ItemLink(itemID)
    if not itemID then
        return nil
    end
    local getInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if not getInfo then
        return nil
    end
    local _, link = getInfo(itemID)
    return plainLink(link)
end

--- The recipe's own link, the one Blizzard's recipe list puts in chat (C_TradeSkillUI.GetRecipeLink).
---@param recipe EternityUIProfessionsRecipe
---@return string?
function Data.RecipeLink(recipe)
    local link = TS.GetRecipeLink and plainLink(TS.GetRecipeLink(recipe.id))
    if not link and C_Spell and C_Spell.GetSpellLink then
        link = plainLink(C_Spell.GetSpellLink(recipe.id))
    end
    return link or plainLink(recipe.link)
end

--- The link of what a recipe makes, as Blizzard's output icon gives it: the client's while its
--- profession is open (live), else the made item's; a recipe that makes no item gives its own.
---@param recipe EternityUIProfessionsRecipe
---@param live boolean? the recipe's profession is the open one
---@return string?
function Data.OutputLink(recipe, live)
    if live and TS.GetRecipeOutputItemData then
        local output = TS.GetRecipeOutputItemData(recipe.id)
        local link = output and plainLink(output.hyperlink)
        if link then
            return link
        end
    end
    return Data.ItemLink(recipe.item) or (not recipe.item and Data.RecipeLink(recipe)) or nil
end

--- Forgets the session's item details (tests).
function Data.ResetItems()
    details, asked = {}, {}
end
