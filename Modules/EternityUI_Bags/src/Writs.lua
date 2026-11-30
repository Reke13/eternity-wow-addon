-- EternityUI_Bags: crafting writs ("Libranza del artesano: hacha de mitril pesado", "Craftsman's
-- Writ: ..."). Each one starts a quest that asks for the crafted item its name ends with. No API
-- gives that quest or its item before it's accepted, and C_TradeSkillUI only answers for the open
-- profession, so:
--   * src/Generated/Writs.lua (ns.WritData, from the client's DB2 tables: tools/Gen-Writs.ps1)
--     has every writ's item and the recipes that make it: profession, skill and reagents.
--   * What the table lacks (a newer writ) is learned in game: the item from the writ's name,
--     matched against the recipes saved each time a profession opens (EternityUIBagsDB.recipes,
--     by the itemID they make) and the items Inventory remembers or the client's cache. A saved
--     recipe also brings what the table can't: its link, what it needs (an anvil...) and source.
--   * The writ's tooltip gets a line with the item and, beside it like the comparison tooltips,
--     the recipe's tooltip (with its reagents, profession and skill added when it leaves them out)
--     and after it the item's own tooltip.

---@type string, EternityUIBagsNamespace
local _, ns = ...
local L = ns.L

---@class EternityUIBagsRecipe
---@field id integer the recipe's spell
---@field skill integer? the profession's skill line
---@field orange integer? the skill it can be learned (turns orange) at
---@field name string? the item's name, as the profession wrote it
---@field link string? the recipe's hyperlink (C_TradeSkillUI.GetRecipeLink)
---@field reagents { item: integer, count: integer }[]
---@field needs string[]? requirements (an anvil, a forge...)
---@field source string? where an unlearned recipe is learned

---@class EternityUIBagsWrits
---@field side GameTooltip? the recipe's tooltip beside the writ's
---@field itemSide GameTooltip? the item's tooltip, after the recipe's
---@field owner GameTooltip? the tooltip they're shown beside
---@field shownKey string? what they show: "<recipe spell or 0>:<itemID>"
---@field filling boolean? the tooltips beside are being filled by this file
---@field TS table the client's C_TradeSkillUI (tests replace its functions)
---@field data table the generated table (tests replace it)
local Writs = {}
ns.Writs = Writs
Writs.TS = C_TradeSkillUI or {}
Writs.data = ns.WritData or { writs = {}, recipes = {}, professions = {} }

local function secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local function number(value)
    if value == nil or secret(value) or type(value) ~= "number" then
        return nil
    end
    return value
end

local function text(value)
    if type(value) ~= "string" or secret(value) or value == "" then
        return nil
    end
    return value
end

-- A writ's name, by language: what follows is the crafted item.
local PATTERNS = {
    "^[Ll]ibranza[^:]*:%s*(.+)$", -- esES, esMX
    "^[^:]*[Ww]rit%s*[:%-]%s*(.+)$", -- enUS ("Craftsman's Writ: ...", "Craftsman's Writ - ...")
}

--- The crafted item a writ's name asks for ("hacha de mitril pesado"), or nil if the name isn't
--- a writ's. Sealed writs (no colon) open into a writ: they ask for nothing yet.
---@param name string?
---@return string?
function Writs.TargetName(name)
    if type(name) ~= "string" or secret(name) then
        return nil
    end
    name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    for _, pattern in ipairs(PATTERNS) do
        local target = name:match(pattern)
        if target then
            target = target:gsub("%s+$", "")
            return target ~= "" and target or nil
        end
    end
    return nil
end

-- Recipes learned in game -------------------------------------------------------------------

--- The saved recipes: itemID made -> recipe.
---@return table<integer, EternityUIBagsRecipe>
function Writs.Recipes()
    local db = ns.Inventory:Bind()
    if type(db.recipes) ~= "table" then
        db.recipes = {}
    end
    return db.recipes
end

-- Recipes already read this session (their schematic doesn't change).
local scanned = {}

local function reagentsOf(schematic)
    local list = {}
    local basic = Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
    for _, slot in ipairs(type(schematic) == "table" and schematic.reagentSlotSchematics or {}) do
        local isBasic = (basic == nil or slot.reagentType == basic) and slot.required ~= false
        local reagent = slot.reagents and slot.reagents[1]
        local item = reagent and number(reagent.itemID)
        if isBasic and item then
            list[#list + 1] = { item = item, count = number(slot.quantityRequired) or 1 }
        end
    end
    return list
end

local function needsOf(TS, recipeID)
    local list = TS.GetRecipeRequirements and TS.GetRecipeRequirements(recipeID)
    local needs = {}
    for _, need in ipairs(type(list) == "table" and list or {}) do
        local name = type(need) == "table" and text(need.name)
        if name then
            needs[#needs + 1] = name
        end
    end
    return #needs > 0 and needs or nil
end

-- Reads one recipe of the open profession into the saved ones.
local function scanRecipe(TS, recipes, recipeID)
    local info = TS.GetRecipeInfo and TS.GetRecipeInfo(recipeID)
    if type(info) ~= "table" or info.isDummyRecipe or info.isGatheringRecipe then
        return false
    end
    local schematic = TS.GetRecipeSchematic and TS.GetRecipeSchematic(recipeID, false)
    local item = type(schematic) == "table" and number(schematic.outputItemID)
    if not item and TS.GetRecipeOutputItemData then
        local output = TS.GetRecipeOutputItemData(recipeID)
        item = type(output) == "table" and number(output.itemID)
    end
    if not item then
        return false
    end
    -- The item's name: the recipe's hyperlink is the item's link ("[Hacha de mitril pesado]").
    local hyperlink = text(info.hyperlink)
    local name = hyperlink and hyperlink:match("|h%[(.-)%]|h")
    local entry = {
        id = recipeID,
        name = name or (recipes[item] and recipes[item].name),
        link = TS.GetRecipeLink and text(TS.GetRecipeLink(recipeID)),
        reagents = reagentsOf(schematic),
        needs = needsOf(TS, recipeID),
    }
    if info.learned == false and TS.GetRecipeSourceText then
        entry.source = text(TS.GetRecipeSourceText(recipeID))
    end
    recipes[item] = entry
    return true
end

--- Saves the open profession's recipes (those not read yet this session).
---@return integer saved how many were saved
function Writs.ScanRecipes()
    local TS = Writs.TS
    if not TS.GetAllRecipeIDs or (TS.IsDataSourceChanging and TS.IsDataSourceChanging()) then
        return 0
    end
    local ids = TS.GetAllRecipeIDs()
    local recipes, saved = Writs.Recipes(), 0
    for _, recipeID in ipairs(type(ids) == "table" and ids or {}) do
        recipeID = number(recipeID)
        if recipeID and not scanned[recipeID] then
            scanned[recipeID] = true
            local ok, added = pcall(scanRecipe, TS, recipes, recipeID)
            if ok and added then
                saved = saved + 1
            end
        end
    end
    return saved
end

local TRADE_EVENTS = { "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED" }

--- Follows the profession window: its recipes are saved a moment after it opens or changes.
function Writs.Install()
    if Writs.events then
        return
    end
    local events = CreateFrame("Frame")
    for _, event in ipairs(TRADE_EVENTS) do
        -- An event this client doesn't have errors on RegisterEvent: skip it.
        pcall(events.RegisterEvent, events, event)
    end
    local pending = false
    events:SetScript("OnEvent", function()
        if pending or not ns.Inventory.running then
            return
        end
        pending = true
        C_Timer.After(0.5, function()
            pending = false
            Writs.ScanRecipes()
        end)
    end)
    Writs.events = events
end

-- The writ's item ----------------------------------------------------------------------------

-- The writ's name: the tooltip's first line, or the item cache.
local function writName(itemID, data)
    local lines = type(data) == "table" and data.lines
    local first = type(lines) == "table" and type(lines[1]) == "table" and lines[1].leftText
    if text(first) then
        return first
    end
    if C_Item and C_Item.GetItemNameByID then
        return text(C_Item.GetItemNameByID(itemID))
    end
    return nil
end

-- The saved recipe whose item has that name (lowercased): its itemID.
local function recipeItemByName(key)
    for item, recipe in pairs(Writs.Recipes()) do
        local name = type(recipe) == "table" and recipe.name
        if type(name) == "string" and name:lower() == key then
            return item
        end
        local current = C_Item and C_Item.GetItemNameByID and text(C_Item.GetItemNameByID(item))
        if current and current:lower() == key then
            return item
        end
    end
    return nil
end

-- itemID -> the generated recipe spells that make it (lowest first), built the first time.
local recipesByItem, indexed

local function generatedRecipe(itemID)
    if indexed ~= Writs.data then
        indexed, recipesByItem = Writs.data, {}
        for spell, recipe in pairs(Writs.data.recipes or {}) do
            local list = recipesByItem[recipe.item] or {}
            list[#list + 1] = spell
            recipesByItem[recipe.item] = list
        end
        for _, list in pairs(recipesByItem) do
            table.sort(list)
        end
    end
    local spell = recipesByItem[itemID] and recipesByItem[itemID][1]
    if not spell then
        return nil
    end
    local row = Writs.data.recipes[spell]
    local reagents = {}
    for i = 1, #row.reagents, 2 do
        reagents[#reagents + 1] = { item = row.reagents[i], count = row.reagents[i + 1] }
    end
    return { id = spell, skill = row.skill, orange = row.orange, reagents = reagents }
end

--- The recipe that makes an item: the generated one, with what the game taught (its link, what
--- it needs, its source) when the same recipe was saved; or the saved one alone.
---@param itemID integer
---@return EternityUIBagsRecipe?
function Writs.RecipeFor(itemID)
    local saved = Writs.Recipes()[itemID]
    local recipe = generatedRecipe(itemID)
    if not recipe then
        return type(saved) == "table" and saved or nil
    end
    if type(saved) == "table" and saved.id == recipe.id then
        recipe.link, recipe.needs, recipe.source, recipe.name = saved.link, saved.needs, saved.source, saved.name
    end
    return recipe
end

--- What a writ's quest asks for. Nil if the item isn't a writ; otherwise true, the item's name as
--- the writ writes it (nil when the generated table knows the writ), its itemID when it's known,
--- and the recipe that makes it.
---@param itemID integer
---@param data table? the tooltip data
---@return boolean? isWrit
---@return string? name
---@return integer? targetID
---@return EternityUIBagsRecipe? recipe
function Writs.Target(itemID, data)
    local known = Writs.data.writs and Writs.data.writs[itemID]
    if known then
        return true, nil, known, Writs.RecipeFor(known)
    end
    local name = Writs.TargetName(writName(itemID, data))
    if not name then
        return nil
    end
    local target = recipeItemByName(name:lower()) or ns.Supplies.ItemByName(name)
    return true, name, target, target and Writs.RecipeFor(target) or nil
end

--- The profession's name in the client's language.
---@param skill integer
---@return string?
function Writs.ProfessionName(skill)
    local names = Writs.data.professions and Writs.data.professions[skill]
    if not names then
        return nil
    end
    local locale = GetLocale and GetLocale() or "enUS"
    if locale == "esES" or locale == "esMX" then
        return names.esES or names.enUS
    end
    return names.enUS
end

-- The tooltips beside -------------------------------------------------------------------------

-- Lines another addon adds once a tooltip is shown (Auctionator adds a gear item's price when its
-- data loads, without showing the tooltip again in Forever): the tooltips are sized and placed
-- again on the next frame, once for all those lines.
local relayoutPending = false

local function lateLine(tip)
    if Writs.filling or relayoutPending or not tip:IsShown() then
        return
    end
    relayoutPending = true
    C_Timer.After(0, function()
        Writs.Relayout()
    end)
end

-- "NotGameTooltip..." names: the prefix other addons (Auctionator's prices...) look for to add
-- their lines to an addon's item tooltips, as they do to GameTooltip's.
local function newTooltip(name)
    local tip = CreateFrame("GameTooltip", name, UIParent, "GameTooltipTemplate")
    tip:SetFrameStrata("TOOLTIP")
    hooksecurefunc(tip, "AddLine", lateLine)
    hooksecurefunc(tip, "AddDoubleLine", lateLine)
    return tip
end

-- The tooltips beside the writ's, made the first time.
local function sideTooltips()
    if not Writs.side then
        Writs.side = newTooltip("NotGameTooltipEternityUIBagsWrit")
        Writs.itemSide = newTooltip("NotGameTooltipEternityUIBagsWritItem")
    end
    return Writs.side, Writs.itemSide
end

--- Hides the tooltips beside.
function Writs.HideItem()
    if Writs.side then
        Writs.side:Hide()
        Writs.itemSide:Hide()
    end
    Writs.owner, Writs.shownKey = nil, nil
end

-- A plain number, or nil (geometry can be secret).
local function plain(value)
    return number(value)
end

-- One after the other beside `tip`, on the side with room for them, past the comparison tooltip
-- shown on that side.
local function place(shown, tip)
    local width = 0
    for _, side in ipairs(shown) do
        width = width + (plain(side:GetWidth()) or 0)
    end
    local right = true
    local tipRight, screenRight = plain(tip:GetRight()), plain(UIParent:GetRight())
    if tipRight and screenRight and tipRight + width > screenRight then
        right = false
    end
    local after = tip
    local compare = _G.ShoppingTooltip1
    local compareLeft, tipLeft = compare and compare:IsShown() and plain(compare:GetLeft()), plain(tip:GetLeft())
    if compareLeft and tipLeft and (compareLeft >= tipLeft) == right then
        after = compare
        local secondCompare = _G.ShoppingTooltip2
        if secondCompare and secondCompare:IsShown() then
            after = secondCompare
        end
    end
    for _, side in ipairs(shown) do
        side:ClearAllPoints()
        if right then
            side:SetPoint("TOPLEFT", after, "TOPRIGHT", 0, 0)
        else
            side:SetPoint("TOPRIGHT", after, "TOPLEFT", 0, 0)
        end
        after = side
    end
end

-- The texts the tooltip shows, lowercased, joined.
local function shownText(side)
    local name, parts = side:GetName(), {}
    for i = 1, side:NumLines() do
        local font = _G[name .. "TextLeft" .. i]
        local value = font and text(font:GetText())
        if value then
            parts[#parts + 1] = value:lower()
        end
    end
    return table.concat(parts, "\n")
end

-- The name of an item, from the cache or what Inventory remembers.
local function itemName(itemID)
    local name = C_Item and C_Item.GetItemNameByID and text(C_Item.GetItemNameByID(itemID))
    local saved = ns.Inventory:Bind().items[itemID]
    return name or (saved and saved.name)
end

-- How many of an item this character has (bags and bank).
local function have(itemID)
    local count = C_Item and C_Item.GetItemCount and number(C_Item.GetItemCount(itemID, true))
    return count or 0
end

--- Adds to the recipe's tooltip what it left out: the reagents (with how many you have), the
--- profession and skill, what it needs and where it's learned.
---@param side GameTooltip
---@param recipe EternityUIBagsRecipe
function Writs.AddRecipeLines(side, recipe)
    local shown = shownText(side)
    local reagents = recipe.reagents or {}
    local first = reagents[1] and itemName(reagents[1].item)
    if #reagents > 0 and not (first and shown:find(first:lower(), 1, true)) then
        side:AddLine(" ")
        side:AddLine(L.RECIPE_REAGENTS, 1, 0.82, 0)
        for _, reagent in ipairs(reagents) do
            local count = have(reagent.item)
            local label = reagent.count .. " × " .. ns.Supplies.MaterialText(reagent.item)
            local r, g, b = 1, 0.35, 0.35
            if count >= reagent.count then
                r, g, b = 0.25, 1, 0.25
            end
            side:AddDoubleLine(label, count .. " / " .. reagent.count, 1, 1, 1, r, g, b)
        end
    end
    local profession = recipe.skill and Writs.ProfessionName(recipe.skill)
    if profession then
        local line = L.RECIPE_PROFESSION:format(profession)
        if recipe.orange and recipe.orange > 1 then
            line = L.RECIPE_SKILL:format(profession, recipe.orange)
        end
        if not shown:find(line:lower(), 1, true) then
            side:AddLine(line, 1, 1, 1, true)
        end
    end
    local needs = recipe.needs and table.concat(recipe.needs, ", ")
    if needs and not shown:find(needs:lower(), 1, true) then
        side:AddLine(L.RECIPE_NEEDS:format(needs), 1, 1, 1, true)
    end
    if recipe.source and not shown:find(recipe.source:lower(), 1, true) then
        side:AddLine(recipe.source, 1, 1, 1, true)
    end
end

-- Fills the tooltip with the recipe: the link the game gave, a recipe link built from its spell,
-- or its spell; false if none shows.
local function setRecipe(side, recipe, tip)
    local links = {}
    local link = recipe.link or (Writs.TS.GetRecipeLink and text(Writs.TS.GetRecipeLink(recipe.id)))
    if link then
        links[#links + 1] = link
    end
    links[#links + 1] = "enchant:" .. recipe.id
    for _, each in ipairs(links) do
        side:SetOwner(tip, "ANCHOR_NONE")
        if pcall(side.SetHyperlink, side, each) and side:NumLines() > 0 then
            return true
        end
    end
    side:SetOwner(tip, "ANCHOR_NONE")
    if side.SetSpellByID and pcall(side.SetSpellByID, side, recipe.id) and side:NumLines() > 0 then
        return true
    end
    return false
end

-- The tooltips the ones beside were hooked to hide with.
local hookedTips = setmetatable({}, { __mode = "k" })

-- Writs whose lines came while their tooltip wasn't shown yet (the auction house sets the item
-- before showing GameTooltip): tooltip -> { targetID, recipe }, shown beside it once it shows.
local pending = setmetatable({}, { __mode = "k" })

-- Whether the player sees `tip`: visible and placed by an owner, unlike other addons' hidden
-- scanning tooltips (owned by WorldFrame, or never shown).
local function seen(tip)
    if not tip:IsVisible() then
        return false
    end
    local owner = tip.GetOwner and tip:GetOwner()
    return owner ~= nil and owner ~= _G.WorldFrame
end

--- Shows the tooltips beside `tip` for the writ whose lines came before it was shown, if the
--- player sees it now.
---@param tip GameTooltip
function Writs.ShowPending(tip)
    local wanted = pending[tip]
    pending[tip] = nil
    if wanted and seen(tip) then
        Writs.ShowItem(tip, wanted[1], wanted[2])
    end
end

local function hookTip(tip)
    if hookedTips[tip] or not tip.HookScript then
        return
    end
    hookedTips[tip] = true
    -- Hidden, or cleared for something else (a unit, a spell): the writ's lines come back on a
    -- refresh, and with them the tooltips beside.
    local function forget(self)
        pending[self] = nil
        if Writs.owner == self then
            Writs.HideItem()
        end
    end
    tip:HookScript("OnHide", forget)
    if tip.HasScript and tip:HasScript("OnTooltipCleared") then
        tip:HookScript("OnTooltipCleared", forget)
    end
    tip:HookScript("OnShow", Writs.ShowPending)
end

-- Fills the tooltips beside `tip` (our own lines don't count as late ones).
local function fill(tip, targetID, recipe)
    local side, itemSide = Writs.side, Writs.itemSide
    local scale = tip:GetEffectiveScale() / UIParent:GetEffectiveScale()
    side:Hide()
    if recipe then
        side:SetScale(scale)
        if setRecipe(side, recipe, tip) then
            Writs.AddRecipeLines(side, recipe)
            side:Show()
        else
            side:Hide()
        end
    end
    itemSide:SetOwner(tip, "ANCHOR_NONE")
    itemSide:SetScale(scale)
    itemSide:SetItemByID(targetID)
    itemSide:Show()
end

--- Places the tooltips beside their writ's again, sized to their lines (after another addon added
--- some once they were shown).
function Writs.Relayout()
    relayoutPending = false
    local tip, side, itemSide = Writs.owner, Writs.side, Writs.itemSide
    if not tip or not itemSide or not itemSide:IsShown() then
        return
    end
    local shown = {}
    if side:IsShown() then
        -- Show again: a tooltip is sized to its lines when shown.
        side:Show()
        shown[#shown + 1] = side
    end
    itemSide:Show()
    shown[#shown + 1] = itemSide
    place(shown, tip)
end

--- Shows beside `tip` the recipe that makes `targetID` and, after it, the item's tooltip (only
--- the item's without a recipe). A tooltip refreshes often: they're filled again only when what
--- they show changes.
---@param tip GameTooltip
---@param targetID integer
---@param recipe EternityUIBagsRecipe?
function Writs.ShowItem(tip, targetID, recipe)
    local _, itemSide = sideTooltips()
    hookTip(tip)
    local key = (recipe and recipe.id or 0) .. ":" .. targetID
    if Writs.owner ~= tip or Writs.shownKey ~= key or not itemSide:IsShown() then
        Writs.filling = true
        local ok, err = pcall(fill, tip, targetID, recipe)
        Writs.filling = false
        if not ok then
            error(err, 0)
        end
        Writs.owner, Writs.shownKey = tip, key
    end
    Writs.Relayout()
end

--- The writ's lines: the item its quest asks for, and beside the writ's tooltip that item's recipe
--- and the item's own tooltip. When the item hasn't been seen yet, its name as the writ writes it
--- and how to get it known.
---@param tip GameTooltip
---@param itemID integer
---@param data table? the tooltip data
---@return boolean added
function Writs.AddLines(tip, itemID, data)
    local isWrit, name, targetID, recipe = Writs.Target(itemID, data)
    if not isWrit then
        Writs.Forget(tip)
        return false
    end
    tip:AddLine(" ")
    tip:AddLine(L.WRIT_TITLE, 1, 0.82, 0)
    if targetID then
        tip:AddLine(ns.Supplies.MaterialText(targetID), 1, 1, 1)
        -- A writ the table doesn't know, whose recipe the game hasn't shown yet.
        if not recipe and name then
            tip:AddLine(L.WRIT_NO_RECIPE, 0.6, 0.6, 0.6, true)
        end
        Writs.Offer(tip, targetID, recipe)
    else
        tip:AddLine(name, 1, 1, 1)
        tip:AddLine(L.WRIT_UNSEEN, 0.6, 0.6, 0.6, true)
        Writs.Forget(tip)
    end
    return true
end

--- Shows the tooltips beside `tip` when the player sees it: now if it's shown, else when it shows
--- (or on the next frame, if it shows without OnShow). Only GameTooltip and ItemRefTooltip, the
--- tooltips the player looks at; never other addons' hidden scanning ones.
---@param tip GameTooltip
---@param targetID integer
---@param recipe EternityUIBagsRecipe?
function Writs.Offer(tip, targetID, recipe)
    if tip ~= _G.GameTooltip and tip ~= _G.ItemRefTooltip then
        return
    end
    if seen(tip) then
        pending[tip] = nil
        Writs.ShowItem(tip, targetID, recipe)
        return
    end
    hookTip(tip)
    pending[tip] = { targetID, recipe }
    C_Timer.After(0, function()
        Writs.ShowPending(tip)
    end)
end

--- A tooltip that moved on from a writ (or with the option off) hides the tooltips beside it.
---@param tip GameTooltip
function Writs.Forget(tip)
    if Writs.owner == tip then
        Writs.HideItem()
    end
end
