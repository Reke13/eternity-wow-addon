-- EternityUI_Professions: auction prices, when an auction addon is loaded: what a recipe's reagents
-- cost, what it makes is worth at the auction house and the profit, as Auctionator shows them in
-- Blizzard's crafting view (on Forever it shows them only in tooltips, so this is the one place).
-- Only the addons' public APIs are read; nothing of theirs is hooked or moved:
--   * Auctionator: Auctionator.API.v1 (GetAuctionPriceByItemID, GetVendorPriceByItemID,
--     GetAuctionAgeByItemID), with the caller's name as its first argument.
--   * TradeSkillMaster: TSM_API.GetCustomPriceValue("DBMinBuyout" / "VendorBuy", "i:<id>").
-- A reagent costs what a vendor sells it for when one does, else its auction price (Auctionator's
-- rule). The made item is worth its auction price after the auction house's cut, times the
-- average it makes.

---@type string, EternityUIProfessionsNamespace
local addonName, ns = ...

---@class EternityUIProfessionsPrices
local Prices = {}
ns.Prices = Prices

local AH_CUT = 0.95 -- what's left of a sale after the auction house's 5%

---@class EternityUIProfessionsPriceSource
---@field name string shown to the player
---@field auction fun(itemID: integer): number? copper, the lowest buyout seen
---@field vendor fun(itemID: integer): number? copper a vendor sells it for
---@field age (fun(itemID: integer): number?)? days since the auction price was seen

--- A stand-in source for tests (nil: the loaded addons decide).
---@type EternityUIProfessionsPriceSource?
Prices.override = nil

local function number(value)
    if type(value) ~= "number" or (issecretvalue and issecretvalue(value)) then
        return nil
    end
    return value
end

-- Calls an addon's API without letting its errors (data not ready, a changed API) reach ours.
local function ask(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, value = pcall(fn, ...)
    return ok and number(value) or nil
end

local function auctionator()
    local addon = rawget(_G, "Auctionator")
    local api = type(addon) == "table" and type(addon.API) == "table" and addon.API.v1
    if type(api) ~= "table" or type(api.GetAuctionPriceByItemID) ~= "function" then
        return nil
    end
    return {
        name = "Auctionator",
        auction = function(itemID)
            return ask(api.GetAuctionPriceByItemID, addonName, itemID)
        end,
        vendor = function(itemID)
            return ask(api.GetVendorPriceByItemID, addonName, itemID)
        end,
        age = function(itemID)
            return ask(api.GetAuctionAgeByItemID, addonName, itemID)
        end,
    }
end

local function tsm()
    local api = rawget(_G, "TSM_API")
    if type(api) ~= "table" or type(api.GetCustomPriceValue) ~= "function" then
        return nil
    end
    return {
        name = "TradeSkillMaster",
        auction = function(itemID)
            return ask(api.GetCustomPriceValue, "DBMinBuyout", "i:" .. itemID)
        end,
        vendor = function(itemID)
            return ask(api.GetCustomPriceValue, "VendorBuy", "i:" .. itemID)
        end,
    }
end

--- Where prices come from now: Auctionator, else TradeSkillMaster, else nil.
---@return EternityUIProfessionsPriceSource?
function Prices.Source()
    return Prices.override or auctionator() or tsm()
end

---@class EternityUIProfessionsRecipePrices
---@field source string
---@field cost number copper for one craft's reagents (those with a price)
---@field missing integer reagents with no price at all
---@field value number? copper the made items fetch after the auction house's cut
---@field profit number? value - cost
---@field age number? days since the made item's price was seen

--- One craft's prices, or nil without an auction addon.
---@param recipe EternityUIProfessionsRecipe
---@param source EternityUIProfessionsPriceSource?
---@return EternityUIProfessionsRecipePrices?
function Prices.Recipe(recipe, source)
    source = source or Prices.Source()
    if not source or not recipe then
        return nil
    end
    local cost, missing = 0, 0
    for _, reagent in ipairs(recipe.reagents or {}) do
        local unit = source.vendor(reagent.item) or source.auction(reagent.item)
        if unit then
            cost = cost + unit * reagent.count
        else
            missing = missing + 1
        end
    end
    local result = { source = source.name, cost = math.floor(cost + 0.5), missing = missing }
    local sell = recipe.item and source.auction(recipe.item)
    if sell then
        local made = ((recipe.min or 1) + (recipe.max or recipe.min or 1)) / 2
        result.value = math.floor(sell * made * AH_CUT + 0.5)
        result.profit = result.value - result.cost
        result.age = source.age and source.age(recipe.item) or nil
    end
    return result
end

--- An amount of money with coin icons ("-" in front when negative).
---@param copper number
---@return string
function Prices.Money(copper)
    local sign = copper < 0 and "-" or ""
    copper = math.abs(math.floor(copper + 0.5))
    local text
    if GetMoneyString then
        text = GetMoneyString(copper, true)
    elseif C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then
        text = C_CurrencyInfo.GetCoinTextureString(copper)
    else
        text = copper .. "c"
    end
    return sign .. text
end

--- The lines to show for one craft's prices: { text, color } with color a Theme color name.
---@param prices EternityUIProfessionsRecipePrices
---@param L table
---@return { text: string, color: string }[]
function Prices.Lines(prices, L)
    local lines = {}
    local cost = L.PRICE_COST:format(Prices.Money(prices.cost))
    if prices.missing > 0 then
        cost = cost .. " " .. L.PRICE_MISSING:format(prices.missing)
    end
    lines[#lines + 1] = { text = cost, color = "text" }
    if prices.value then
        lines[#lines + 1] = { text = L.PRICE_VALUE:format(Prices.Money(prices.value)), color = "text" }
        local profit = L.PRICE_PROFIT:format(Prices.Money(prices.profit))
        if prices.age and prices.age > 10 then
            profit = profit .. " " .. L.PRICE_OLD:format(prices.age)
        end
        lines[#lines + 1] = { text = profit, color = prices.profit >= 0 and "success" or "danger" }
    else
        lines[#lines + 1] = { text = L.PRICE_NO_VALUE, color = "textMuted" }
    end
    return lines
end
