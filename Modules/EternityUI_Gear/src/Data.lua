-- EternityUI_Gear: saved data (EternityUIGearDB). Sets belong to a character, so each one has its
-- own: { sets = { [name] = set }, order = { names }, current, before = { [name] = equip },
-- events = { rules }, eventsOn }. The window's size is shared.
--
-- A set: { equip = { [slot] = item or 0 }, icon = fileID or path, key = binding? }. Slots left
-- out aren't touched; 0 empties the slot. Items are kept as ItemRack keeps them (Items.lua), so
-- its sets come over as they are (Import).
--
-- Ported from ItemRack Universal 4.60 (public domain) by Gello, Rottenbeer, Roadblock and Bl4ut0.

---@type string, EternityUIGearNamespace
local _, ns = ...
local Items = ns.Items

local SCHEMA_VERSION = 1
local DEFAULT_ICON = 132627 -- INV_Chest_Chain (a chest piece)
ns.DEFAULT_ICON = DEFAULT_ICON

---@class EternityUIGearSet
---@field equip table<integer, string|integer>
---@field icon string|integer?
---@field key string?
---@field helm boolean? show (true) or hide (false) the helm when it goes on; nil leaves it
---@field cloak boolean? the same for the cloak
---@field hidden boolean? left out of the set bar, the column and the minimap menu

---@class EternityUIGearRule
---@field type "mounted"|"swim"|"zone"|"spec"|"buff"|"stance"
---@field set string
---@field on boolean
---@field zones table<string, boolean>?
---@field spec integer?
---@field buff string?
---@field stance integer|string? a shapeshift form's index (0: none) or its name

---@class EternityUIGearData
---@field db table?
---@field key string? this character's key, fixed once known
local Data = {}
ns.Data = Data

local function charKey()
    local name = UnitName and UnitName("player") or "?"
    if issecretvalue and issecretvalue(name) then
        name = "?"
    end
    local realm = EternityUI.RealmName and EternityUI.RealmName() or (GetRealmName and GetRealmName()) or "?"
    return tostring(realm) .. "/" .. tostring(name)
end

--- Binds EternityUIGearDB (the client loads it before ADDON_LOADED of this addon).
---@return table
function Data:Bind()
    if self.db then
        return self.db
    end
    local db = _G.EternityUIGearDB
    if type(db) ~= "table" then
        db = {}
    end
    db.version = SCHEMA_VERSION
    db.chars = type(db.chars) == "table" and db.chars or {}
    db.window = type(db.window) == "table" and db.window or {}
    _G.EternityUIGearDB = db
    self.db = db
    return db
end

--- Forgets the bound table (tests).
function Data:Reset()
    self.db = nil
    self.key = nil
end

--- This character's data.
---@return table
function Data:Char()
    local db = self:Bind()
    self.key = self.key or charKey()
    local char = db.chars[self.key]
    if type(char) ~= "table" then
        char = {}
        db.chars[self.key] = char
    end
    char.sets = type(char.sets) == "table" and char.sets or {}
    char.order = type(char.order) == "table" and char.order or {}
    char.before = type(char.before) == "table" and char.before or {}
    char.events = type(char.events) == "table" and char.events or {}
    if char.eventsOn == nil then
        char.eventsOn = true
    end
    -- The order lists every set once, and nothing else.
    local seen, order = {}, {}
    for _, name in ipairs(char.order) do
        if char.sets[name] and not seen[name] then
            seen[name] = true
            order[#order + 1] = name
        end
    end
    local rest = {}
    for name in pairs(char.sets) do
        if not seen[name] then
            rest[#rest + 1] = name
        end
    end
    table.sort(rest)
    for _, name in ipairs(rest) do
        order[#order + 1] = name
    end
    char.order = order
    return char
end

--- The sets in their order: { name, set }.
---@return { name: string, set: EternityUIGearSet }[]
function Data:List()
    local char = self:Char()
    local list = {}
    for _, name in ipairs(char.order) do
        list[#list + 1] = { name = name, set = char.sets[name] }
    end
    return list
end

---@param name string
---@return EternityUIGearSet?
function Data:Get(name)
    return name and self:Char().sets[name] or nil
end

--- A name that can be used for a set (trimmed, not empty, no leading ~ that ItemRack keeps for
--- itself).
---@param name string?
---@return string?
function Data.CleanName(name)
    if type(name) ~= "string" then
        return nil
    end
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    name = name:gsub("^~+", "")
    if name == "" or #name > 40 then
        return nil
    end
    return name
end

--- Saves a set (new or replacing one of that name).
---@param name string
---@param equip table<integer, string|integer>
---@param icon string|integer?
---@return EternityUIGearSet?
function Data:Save(name, equip, icon)
    name = Data.CleanName(name)
    if not name then
        return nil
    end
    local char = self:Char()
    local set = char.sets[name] or {}
    set.equip = {}
    for slot, item in pairs(equip or {}) do
        if type(slot) == "number" and slot >= 0 and slot <= 19 then
            set.equip[slot] = Items.IsEmpty(item) and 0 or item
        end
    end
    set.icon = icon or set.icon or DEFAULT_ICON
    if not char.sets[name] then
        char.sets[name] = set
        char.order[#char.order + 1] = name
    end
    return set
end

--- Renames a set. Returns false when the new name is taken or invalid.
---@param old string
---@param new string
---@return boolean
function Data:Rename(old, new)
    new = Data.CleanName(new)
    local char = self:Char()
    if not new or not char.sets[old] or (char.sets[new] and new ~= old) then
        return false
    end
    if new == old then
        return true
    end
    char.sets[new], char.sets[old] = char.sets[old], nil
    char.before[new], char.before[old] = char.before[old], nil
    for i, name in ipairs(char.order) do
        if name == old then
            char.order[i] = new
        end
    end
    if char.current == old then
        char.current = new
    end
    for _, rule in ipairs(char.events) do
        if rule.set == old then
            rule.set = new
        end
    end
    return true
end

---@param name string
function Data:Delete(name)
    local char = self:Char()
    char.sets[name] = nil
    char.before[name] = nil
    for i = #char.order, 1, -1 do
        if char.order[i] == name then
            table.remove(char.order, i)
        end
    end
    if char.current == name then
        char.current = nil
    end
    for i = #char.events, 1, -1 do
        if char.events[i].set == name then
            table.remove(char.events, i)
        end
    end
end

--- Moves a set up (-1) or down (+1) in the list.
---@param name string
---@param delta integer
function Data:Move(name, delta)
    local order = self:Char().order
    for i, n in ipairs(order) do
        if n == name then
            local j = i + delta
            if j >= 1 and j <= #order then
                order[i], order[j] = order[j], order[i]
            end
            return
        end
    end
end

--- The sets an item is in, in the sets' order: the ones with this very copy, or else (when
--- exact is false) any copy of the item.
---@param item string|integer
---@param exact boolean
---@return string[]
function Data:SetsWith(item, exact)
    local found = {}
    for _, entry in ipairs(self:List()) do
        for slot, saved in pairs(entry.set.equip) do
            if
                type(slot) == "number"
                and not Items.IsEmpty(saved)
                and (exact and Items.Same(saved, item) or not exact and Items.SameBase(saved, item))
            then
                found[#found + 1] = entry.name
                break
            end
        end
    end
    return found
end

--- The sets shown in the menus, the bar and the column (not hidden).
---@return { name: string, set: EternityUIGearSet }[]
function Data:Shown()
    local list = {}
    for _, entry in ipairs(self:List()) do
        if not entry.set.hidden then
            list[#list + 1] = entry
        end
    end
    return list
end

-- ItemRack ----------------------------------------------------------------------------------

-- ItemRack's events that have a counterpart here.
local function importRule(eventName, def, setName)
    if type(def) ~= "table" then
        return nil
    end
    if def.Type == "Buff" and (def.Anymount or eventName == "Mounted") then
        return { type = "mounted", set = setName }
    elseif def.Type == "Buff" and type(def.Buff) == "string" then
        return { type = "buff", set = setName, buff = def.Buff }
    elseif def.Type == "Zone" and type(def.Zones) == "table" then
        local zones = {}
        for zone in pairs(def.Zones) do
            if type(zone) == "string" then
                zones[zone] = true
            end
        end
        return { type = "zone", set = setName, zones = zones }
    elseif def.Type == "Stance" and (type(def.Stance) == "number" or type(def.Stance) == "string") then
        return { type = "stance", set = setName, stance = def.Stance }
    elseif def.Type == "Specialization" and tonumber(def.Spec) then
        return { type = "spec", set = setName, spec = tonumber(def.Spec) }
    elseif eventName == "Swimming" then
        return { type = "swim", set = setName }
    end
    return nil
end

--- Copies ItemRack's sets (and the events it can) into this character's. A set of the same name
--- is kept as it is. Returns how many sets and events came over.
---@param user table? ItemRackUser
---@param events table? ItemRackEvents
---@return integer sets, integer rules
function Data:Import(user, events)
    if type(user) ~= "table" or type(user.Sets) ~= "table" then
        return 0, 0
    end
    local char = self:Char()
    local names = {}
    for name, set in pairs(user.Sets) do
        if type(name) == "string" and name:sub(1, 1) ~= "~" and type(set) == "table" and type(set.equip) == "table" then
            names[#names + 1] = name
        end
    end
    table.sort(names)
    local sets = 0
    for _, name in ipairs(names) do
        local clean = Data.CleanName(name)
        if clean and not char.sets[clean] then
            local source = user.Sets[name]
            local equip = {}
            for slot, item in pairs(source.equip) do
                if type(slot) == "number" then
                    if Items.IsEmpty(item) then
                        equip[slot] = 0
                    elseif Items.FromLink(tostring(item)) then
                        equip[slot] = Items.FromLink(tostring(item))
                    end
                end
            end
            local icon = source.icon
            if type(icon) ~= "number" and type(icon) ~= "string" then
                icon = nil
            end
            local set = self:Save(clean, equip, icon)
            if set and type(source.key) == "string" and source.key ~= "" then
                set.key = source.key
            end
            -- ItemRack's helm and cloak switches: 1 show, 0 hide.
            if set and (source.ShowHelm == 1 or source.ShowHelm == 0) then
                set.helm = source.ShowHelm == 1
            end
            if set and (source.ShowCloak == 1 or source.ShowCloak == 0) then
                set.cloak = source.ShowCloak == 1
            end
            -- ItemRack's hidden list holds item IDs and set names.
            for _, hiddenName in ipairs(type(user.Hidden) == "table" and user.Hidden or {}) do
                if set and hiddenName == name then
                    set.hidden = true
                end
            end
            sets = sets + 1
        end
    end
    local rules = 0
    local assigned = type(user.Events) == "table" and type(user.Events.Set) == "table" and user.Events.Set or {}
    local enabled = type(user.Events) == "table" and type(user.Events.Enabled) == "table" and user.Events.Enabled or {}
    for eventName, setName in pairs(assigned) do
        setName = Data.CleanName(setName)
        if setName and char.sets[setName] then
            local rule = importRule(eventName, type(events) == "table" and events[eventName], setName)
            if rule then
                local exists = false
                for _, r in ipairs(char.events) do
                    if
                        r.type == rule.type
                        and r.set == rule.set
                        and r.spec == rule.spec
                        and r.buff == rule.buff
                        and r.stance == rule.stance
                    then
                        exists = true
                    end
                end
                if not exists then
                    rule.on = enabled[eventName] and true or false
                    char.events[#char.events + 1] = rule
                    rules = rules + 1
                end
            end
        end
    end
    if sets > 0 or rules > 0 then
        char.imported = time and time() or true
    end
    return sets, rules
end
