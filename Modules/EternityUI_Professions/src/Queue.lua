-- EternityUI_Professions: the crafting queue, this character's (saved in EternityUIProfessionsDB).
-- Entries can be of any profession. Crafting needs a click (C_TradeSkillUI.CraftRecipe runs from
-- the "Craft next" button) and only works for the open profession, so Plan decides what that
-- click does:
--   * craft the first entry of the open profession that can be made (as many as it can, up to
--     what's left of the entry), so a click makes a whole batch;
--   * or, when nothing of the open profession can be made, open the profession of the first entry
--     that can (C_TradeSkillUI.OpenTradeSkill); the next click crafts it;
--   * or wait while a batch is being crafted: opening another profession then might cut it short.
-- Pure functions over the entries and a context; Professions.lua runs what they decide.

---@type string, EternityUIProfessionsNamespace
local _, ns = ...

---@class EternityUIProfessionsQueueEntry
---@field recipe integer recipeID
---@field profession integer the skill line it belongs to
---@field count integer left to make
---@field name string? kept to show the entry without its snapshot

---@class EternityUIProfessionsQueueContext
---@field open integer? the skill line of the open profession
---@field crafting boolean a batch is being crafted
---@field recipe fun(recipeID: integer): EternityUIProfessionsRecipe?
---@field craftable fun(recipe: EternityUIProfessionsRecipe): integer
---@field unmet fun(recipeID: integer): string[]? unmet requirements, only for the open profession

---@class EternityUIProfessionsPlan
---@field action string craft | open | wait | none
---@field index integer? the entry it acts on
---@field count integer? how many to craft
---@field profession integer? what to open
---@field states table<integer, string> entry index -> ready | reagents | station | closed | unknown

local Queue = {}
ns.Queue = Queue

--- Adds count crafts of a recipe; an entry of the same recipe grows instead.
---@param list EternityUIProfessionsQueueEntry[]
---@param recipe EternityUIProfessionsRecipe
---@param profession integer
---@param count integer
---@return EternityUIProfessionsQueueEntry
function Queue.Add(list, recipe, profession, count)
    count = math.max(1, math.floor(count or 1))
    for _, entry in ipairs(list) do
        if entry.recipe == recipe.id then
            entry.count = entry.count + count
            entry.name = recipe.name or entry.name
            return entry
        end
    end
    local entry = { recipe = recipe.id, profession = profession, count = count, name = recipe.name }
    list[#list + 1] = entry
    return entry
end

--- Changes an entry's count (0 or less removes it).
---@param list EternityUIProfessionsQueueEntry[]
---@param index integer
---@param count integer
function Queue.SetCount(list, index, count)
    if not list[index] then
        return
    end
    if count <= 0 then
        table.remove(list, index)
    else
        list[index].count = math.floor(count)
    end
end

--- Moves an entry up (-1) or down (+1).
---@param list EternityUIProfessionsQueueEntry[]
---@param index integer
---@param delta integer
function Queue.Move(list, index, delta)
    local target = index + delta
    if list[index] and list[target] then
        list[index], list[target] = list[target], list[index]
    end
end

--- One craft of a recipe was made: the first entry of that recipe goes down by one, and is
--- removed at 0. Returns whether an entry matched.
---@param list EternityUIProfessionsQueueEntry[]
---@param recipeID integer
---@return boolean
function Queue.Consume(list, recipeID)
    for index, entry in ipairs(list) do
        if entry.recipe == recipeID then
            Queue.SetCount(list, index, entry.count - 1)
            return true
        end
    end
    return false
end

--- What the next click should do, and each entry's state.
---@param list EternityUIProfessionsQueueEntry[]
---@param ctx EternityUIProfessionsQueueContext
---@return EternityUIProfessionsPlan
function Queue.Plan(list, ctx)
    local plan = { action = "none", states = {} }
    local craftIndex, craftCount, openIndex
    for index, entry in ipairs(list) do
        local recipe = ctx.recipe(entry.recipe)
        local state
        if not recipe then
            state = "unknown"
        else
            local n = ctx.craftable(recipe)
            if n <= 0 then
                state = "reagents"
            elseif entry.profession == ctx.open then
                if ctx.unmet(entry.recipe) then
                    state = "station"
                else
                    state = "ready"
                    if not craftIndex then
                        craftIndex, craftCount = index, math.min(n, entry.count)
                    end
                end
            else
                state = "closed"
                openIndex = openIndex or index
            end
        end
        plan.states[index] = state
    end
    if #list == 0 then
        return plan
    end
    if ctx.crafting then
        plan.action = "wait"
    elseif craftIndex then
        plan.action, plan.index, plan.count = "craft", craftIndex, craftCount
    elseif openIndex then
        plan.action, plan.index, plan.profession = "open", openIndex, list[openIndex].profession
    end
    return plan
end

--- What the whole queue needs that the counted reagents don't cover: { item, need, have,
--- missing }, the most missing first. Each reagent is counted once across the entries.
---@param list EternityUIProfessionsQueueEntry[]
---@param recipeOf fun(recipeID: integer): EternityUIProfessionsRecipe?
---@param have fun(itemID: integer): integer
---@return table[] all, table[] missing
function Queue.Shopping(list, recipeOf, have)
    local need, order = {}, {}
    for _, entry in ipairs(list) do
        local recipe = recipeOf(entry.recipe)
        for _, reagent in ipairs(recipe and recipe.reagents or {}) do
            if not need[reagent.item] then
                order[#order + 1] = reagent.item
                need[reagent.item] = 0
            end
            need[reagent.item] = need[reagent.item] + reagent.count * entry.count
        end
    end
    local all, missing = {}, {}
    for _, item in ipairs(order) do
        local owned = have(item)
        local row = { item = item, need = need[item], have = owned, missing = math.max(need[item] - owned, 0) }
        all[#all + 1] = row
        if row.missing > 0 then
            missing[#missing + 1] = row
        end
    end
    table.sort(missing, function(a, b)
        return a.missing > b.missing
    end)
    return all, missing
end

--- Total crafts left in the queue.
---@param list EternityUIProfessionsQueueEntry[]
---@return integer
function Queue.Total(list)
    local total = 0
    for _, entry in ipairs(list) do
        total = total + entry.count
    end
    return total
end
