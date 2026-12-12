-- EternityUI_Professions: the recipe filters and the list's order. Pure functions over a recipe,
-- the filter state (saved in EternityUIProfessionsDB.filters, for the whole account) and a
-- context that answers what the filters need to ask: counts, item details, favorites.

---@type string, EternityUIProfessionsNamespace
local _, ns = ...

---@class EternityUIProfessionsFilterState
---@field search string text to look for
---@field searchReagents boolean the text also matches reagent names
---@field craftable boolean only what can be made now (with the counted reagents)
---@field minCount integer at least this many crafts (0: no limit)
---@field difficulty table<string, boolean> optimal, medium, easy, trivial
---@field skillUp boolean only recipes that can still raise the skill
---@field category integer? a top category
---@field itemClass integer? the made item's class (Enum.ItemClass)
---@field slot string? the made item's equip slot (INVTYPE_*)
---@field ilvlMin integer
---@field ilvlMax integer 0: no limit
---@field reqMin integer
---@field reqMax integer 0: no limit
---@field favorites boolean
---@field noCooldown boolean
---@field source string bags | bank | alts: where reagents count from
---@field sort string name | difficulty | level

---@class EternityUIProfessionsFilterContext
---@field craftable fun(recipe: EternityUIProfessionsRecipe): integer
---@field item fun(itemID: integer?): table?
---@field itemName fun(itemID: integer): string?
---@field favorite fun(recipeID: integer): boolean
---@field topCategory fun(categoryID: integer?): integer?
---@field now number time()

local Filters = {}
ns.Filters = Filters

local DIFFICULTY_RANK = { optimal = 1, medium = 2, easy = 3, trivial = 4 }
-- A robe is a chest piece: one slot for the filter and its icons.
local SLOT_ALIAS = { INVTYPE_ROBE = "INVTYPE_CHEST" }

--- An equip slot as the slot filter sees it (INVTYPE_ROBE is INVTYPE_CHEST).
---@param slot string?
---@return string?
function Filters.Slot(slot)
    return slot and (SLOT_ALIAS[slot] or slot)
end

--- The filters as they start (and as "Reset" leaves them).
---@return EternityUIProfessionsFilterState
function Filters.Defaults()
    return {
        search = "",
        searchReagents = true,
        craftable = false,
        minCount = 0,
        difficulty = { optimal = true, medium = true, easy = true, trivial = true },
        skillUp = false,
        category = nil,
        itemClass = nil,
        slot = nil,
        ilvlMin = 0,
        ilvlMax = 0,
        reqMin = 0,
        reqMax = 0,
        favorites = false,
        noCooldown = false,
        source = "bank",
        sort = "skill",
    }
end

--- Fills what a saved state lacks with the defaults (in place) and returns it.
---@param state table
---@return EternityUIProfessionsFilterState
function Filters.Complete(state)
    local defaults = Filters.Defaults()
    for key, value in pairs(defaults) do
        if state[key] == nil then
            state[key] = value
        end
    end
    if type(state.difficulty) ~= "table" then
        state.difficulty = defaults.difficulty
    end
    for key in pairs(defaults.difficulty) do
        if state.difficulty[key] == nil then
            state.difficulty[key] = true
        end
    end
    -- Version 2: the order by skill became the default (it replaces the old default, by name).
    if (state.version or 1) < 2 then
        if state.sort == "name" then
            state.sort = "skill"
        end
        state.version = 2
    end
    return state
end

--- Resets every filter except the reagent source and the order (in place).
---@param state EternityUIProfessionsFilterState
function Filters.Reset(state)
    local source, sort = state.source, state.sort
    for key in pairs(state) do
        state[key] = nil
    end
    Filters.Complete(state)
    state.source, state.sort = source, sort
end

--- How many filters narrow the list (the search, the source and the order don't count).
---@param state EternityUIProfessionsFilterState
---@return integer
function Filters.ActiveCount(state)
    local n = 0
    local function count(on)
        if on then
            n = n + 1
        end
    end
    count(state.craftable)
    count((state.minCount or 0) > 0)
    local off = false
    for _, on in pairs(state.difficulty or {}) do
        if not on then
            off = true
        end
    end
    count(off)
    count(state.skillUp)
    count(state.category ~= nil)
    count(state.itemClass ~= nil)
    count(state.slot ~= nil)
    count((state.ilvlMin or 0) > 0 or (state.ilvlMax or 0) > 0)
    count((state.reqMin or 0) > 0 or (state.reqMax or 0) > 0)
    count(state.favorites)
    count(state.noCooldown)
    return n
end

local function lower(text)
    return string.lower(text or "")
end

--- The search text, trimmed and in lower case ("" when there's none).
---@param state EternityUIProfessionsFilterState
---@return string
local function needleOf(state)
    return (lower(state.search):gsub("^%s+", ""):gsub("%s+$", ""))
end

--- Which settings narrow the list now, by key (true each), for the window to mark their
--- controls: the search when it has text, searchReagents when off with a search, each difficulty
--- turned off (difficulty.<key>), and any other filter away from its default. The source and the
--- order never narrow it.
---@param state EternityUIProfessionsFilterState
---@return table<string, boolean>
function Filters.Narrowing(state)
    local on = {}
    local searching = needleOf(state) ~= ""
    on.search = searching or nil
    on.searchReagents = (searching and not state.searchReagents) or nil
    for key, value in pairs(state.difficulty or {}) do
        if value == false then
            on["difficulty." .. key] = true
            on.difficulty = true
        end
    end
    for _, key in ipairs({ "craftable", "skillUp", "favorites", "noCooldown" }) do
        on[key] = state[key] and true or nil
    end
    for _, key in ipairs({ "category", "itemClass", "slot" }) do
        on[key] = state[key] ~= nil or nil
    end
    for _, key in ipairs({ "minCount", "ilvlMin", "ilvlMax", "reqMin", "reqMax" }) do
        on[key] = (state[key] or 0) > 0 or nil
    end
    return on
end

local function contains(haystack, needle)
    return haystack ~= nil and string.find(lower(haystack), needle, 1, true) ~= nil
end

local function inRange(value, min, max)
    if (min or 0) <= 0 and (max or 0) <= 0 then
        return true
    end
    if value == nil then
        -- Unknown until the client has the item: let it through rather than hide it.
        return true
    end
    if (min or 0) > 0 and value < min then
        return false
    end
    if (max or 0) > 0 and value > max then
        return false
    end
    return true
end

--- Whether the text matches the recipe: its name, the made item's name or, with
--- searchReagents, a reagent's name.
---@param recipe EternityUIProfessionsRecipe
---@param state EternityUIProfessionsFilterState
---@param ctx EternityUIProfessionsFilterContext
---@return boolean
function Filters.MatchesSearch(recipe, state, ctx)
    local needle = needleOf(state)
    if needle == "" then
        return true
    end
    if contains(recipe.name, needle) then
        return true
    end
    if recipe.item and contains(ctx.itemName(recipe.item), needle) then
        return true
    end
    if state.searchReagents then
        for _, reagent in ipairs(recipe.reagents or {}) do
            if contains(ctx.itemName(reagent.item), needle) then
                return true
            end
        end
    end
    return false
end

--- Whether a recipe passes every filter.
---@param recipe EternityUIProfessionsRecipe
---@param state EternityUIProfessionsFilterState
---@param ctx EternityUIProfessionsFilterContext
---@return boolean
function Filters.Match(recipe, state, ctx)
    if state.difficulty and state.difficulty[recipe.diff or "trivial"] == false then
        return false
    end
    if state.skillUp and (recipe.diff == "trivial" or recipe.ups == 0) then
        return false
    end
    if state.favorites and not ctx.favorite(recipe.id) then
        return false
    end
    if state.noCooldown and recipe.cd and recipe.cd > ctx.now then
        return false
    end
    if state.category and ctx.topCategory(recipe.cat) ~= state.category then
        return false
    end
    if state.itemClass or state.slot or (state.ilvlMin or 0) > 0 or (state.ilvlMax or 0) > 0 then
        local item = ctx.item(recipe.item) or {}
        if state.itemClass and item.class ~= state.itemClass then
            return false
        end
        if state.slot and Filters.Slot(item.slot) ~= state.slot then
            return false
        end
        if not inRange(item.ilvl or recipe.ilvl, state.ilvlMin, state.ilvlMax) then
            return false
        end
    end
    if (state.reqMin or 0) > 0 or (state.reqMax or 0) > 0 then
        local item = ctx.item(recipe.item) or {}
        if not inRange(item.req, state.reqMin, state.reqMax) then
            return false
        end
    end
    if state.craftable or (state.minCount or 0) > 0 then
        local n = ctx.craftable(recipe)
        if n < math.max(state.minCount or 0, state.craftable and 1 or 0) then
            return false
        end
    end
    return Filters.MatchesSearch(recipe, state, ctx)
end

--- The recipes that pass, sorted by the state's order.
---@param recipes EternityUIProfessionsRecipe[]
---@param state EternityUIProfessionsFilterState
---@param ctx EternityUIProfessionsFilterContext
---@return EternityUIProfessionsRecipe[]
function Filters.Apply(recipes, state, ctx)
    local list = {}
    for _, recipe in ipairs(recipes or {}) do
        if Filters.Match(recipe, state, ctx) then
            list[#list + 1] = recipe
        end
    end
    Filters.Sort(list, state.sort, ctx)
    return list
end

--- Sorts recipes in place: "skill" (the profession skill they need, highest first: the level at
--- which they turn gray, as the client gives no other), "name", "difficulty" (orange first) or
--- "level" (highest item first). Recipes the skill isn't known for go last.
---@param list EternityUIProfessionsRecipe[]
---@param order string?
---@param ctx EternityUIProfessionsFilterContext?
function Filters.Sort(list, order, ctx)
    local function level(recipe)
        local item = ctx and ctx.item(recipe.item)
        return (item and item.ilvl) or recipe.ilvl or 0
    end
    table.sort(list, function(a, b)
        if order == "skill" then
            local ta, tb = a.trivial or -1, b.trivial or -1
            if ta ~= tb then
                return ta > tb
            end
        elseif order == "difficulty" then
            local ra, rb = DIFFICULTY_RANK[a.diff] or 5, DIFFICULTY_RANK[b.diff] or 5
            if ra ~= rb then
                return ra < rb
            end
        elseif order == "level" then
            local la, lb = level(a), level(b)
            if la ~= lb then
                return la > lb
            end
        end
        if a.name ~= b.name then
            return lower(a.name) < lower(b.name)
        end
        return a.id < b.id
    end)
end

--- The rows of the list. grouping:
---   * "slot": each top category (in the categories' own order) split into subgroups by the made
---     item's slot (Head, Chest...) or, for what isn't worn, its kind (Metal & Stone...). A
---     category with a single subgroup shows no subheader, and a single category no header: its
---     subgroups are the list's first level.
---   * "category": recipes under their top category.
---   * "none": just the recipes.
--- Favorites come first in a group of their own (not with "none").
--- Each row: { kind = "header", id, name, count, depth } or { kind = "recipe", recipe, depth }.
---@param recipes EternityUIProfessionsRecipe[] already filtered and sorted
---@param snapshot EternityUIProfessionsSnapshot?
---@param grouping string slot | category | none
---@param ctx EternityUIProfessionsFilterContext ctx.subgroup(recipe) -> key, name, order (for "slot");
---ctx.bySkill: subgroups go by the skill of their hardest recipe (the list is sorted by skill)
---@param collapsed table<any, boolean>? header id -> collapsed
---@param favoritesName string
---@param otherName string
---@return table[]
function Filters.Rows(recipes, snapshot, grouping, ctx, collapsed, favoritesName, otherName)
    local rows = {}
    collapsed = collapsed or {}
    if grouping ~= "slot" and grouping ~= "category" then
        for _, recipe in ipairs(recipes) do
            rows[#rows + 1] = { kind = "recipe", recipe = recipe, depth = 0 }
        end
        return rows
    end
    local favorites = {}
    local byCategory, order = {}, {}
    for _, recipe in ipairs(recipes) do
        if ctx.favorite(recipe.id) then
            favorites[#favorites + 1] = recipe
        end
        local top = ctx.topCategory(recipe.cat) or 0
        if not byCategory[top] then
            byCategory[top] = {}
            order[#order + 1] = top
        end
        local bucket = byCategory[top]
        bucket[#bucket + 1] = recipe
    end
    local categories = snapshot and snapshot.categories or {}
    table.sort(order, function(a, b)
        local ca, cb = categories[a], categories[b]
        local oa, ob = ca and ca.order or 9999, cb and cb.order or 9999
        if oa ~= ob then
            return oa < ob
        end
        local na, nb = ca and ca.name or "", cb and cb.name or ""
        if na ~= nb then
            return na < nb
        end
        return a < b
    end)
    local function recipesOf(bucket, depth)
        for _, recipe in ipairs(bucket) do
            rows[#rows + 1] = { kind = "recipe", recipe = recipe, depth = depth }
        end
    end
    -- A category's recipes split by subgroup, in the subgroups' order.
    local function subgroups(id, bucket, base)
        local groups, keys = {}, {}
        for _, recipe in ipairs(bucket) do
            local key, name, rank = ctx.subgroup(recipe)
            key = key or "other"
            if not groups[key] then
                groups[key] = { name = name or otherName, rank = rank or 9999, recipes = {}, skill = -1 }
                keys[#keys + 1] = key
            end
            local group = groups[key]
            group.recipes[#group.recipes + 1] = recipe
            group.skill = math.max(group.skill, recipe.trivial or -1)
        end
        if #keys < 2 then
            recipesOf(bucket, base)
            return
        end
        table.sort(keys, function(a, b)
            local ga, gb = groups[a], groups[b]
            -- Sorted by skill: the subgroups too, by their hardest recipe; then head to feet.
            if ctx.bySkill and ga.skill ~= gb.skill then
                return ga.skill > gb.skill
            end
            if ga.rank ~= gb.rank then
                return ga.rank < gb.rank
            end
            if ga.name ~= gb.name then
                return ga.name < gb.name
            end
            return tostring(a) < tostring(b)
        end)
        for _, key in ipairs(keys) do
            local sub = id .. ":" .. tostring(key)
            local group = groups[key]
            rows[#rows + 1] = { kind = "header", id = sub, name = group.name, count = #group.recipes, depth = base }
            if not collapsed[sub] then
                recipesOf(group.recipes, base + 1)
            end
        end
    end
    local function add(id, name, bucket, split)
        rows[#rows + 1] = { kind = "header", id = id, name = name, count = #bucket, depth = 0 }
        if collapsed[id] then
            return
        end
        if split then
            subgroups(id, bucket, 1)
        else
            recipesOf(bucket, 1)
        end
    end
    if #favorites > 0 then
        add("favorites", favoritesName, favorites, false)
    end
    if #order == 1 then
        -- A single category says nothing: its slots (or its recipes) go straight under the list.
        if grouping == "slot" then
            subgroups(order[1], byCategory[order[1]], 0)
        else
            recipesOf(byCategory[order[1]], 0)
        end
        return rows
    end
    for _, id in ipairs(order) do
        local info = categories[id]
        add(id, info and info.name or otherName, byCategory[id], grouping == "slot")
    end
    return rows
end

--- The item classes and slots the recipes make (for the filter menus): two lists of
--- { value, count }, by count.
---@param recipes EternityUIProfessionsRecipe[]
---@param item fun(itemID: integer?): table?
---@return table[] classes, table[] slots
function Filters.Facets(recipes, item)
    local classes, slots = {}, {}
    for _, recipe in ipairs(recipes or {}) do
        local info = item(recipe.item)
        if info and info.class then
            classes[info.class] = (classes[info.class] or 0) + 1
        end
        local slot = info and Filters.Slot(info.slot)
        if slot and slot ~= "INVTYPE_NON_EQUIP" and slot ~= "INVTYPE_NON_EQUIP_IGNORE" then
            slots[slot] = (slots[slot] or 0) + 1
        end
    end
    local function list(map)
        local out = {}
        for value, count in pairs(map) do
            out[#out + 1] = { value = value, count = count }
        end
        table.sort(out, function(a, b)
            if a.count ~= b.count then
                return a.count > b.count
            end
            return tostring(a.value) < tostring(b.value)
        end)
        return out
    end
    return list(classes), list(slots)
end
