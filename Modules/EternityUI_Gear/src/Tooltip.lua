-- EternityUI_Gear: an item's tooltip says which of your sets it's in (option). Copies with another
-- enchant, gems or rune count only when the tooltip can't say which copy it is.
-- It uses TooltipDataProcessor.AddTooltipPostCall: nothing of Blizzard's is replaced, and the hook
-- does nothing while the module is off (hooks can't be removed).
--
-- Ported from ItemRack Universal 4.60 (public domain) by Gello, Rottenbeer, Roadblock and Bl4ut0.

---@type string, EternityUIGearNamespace
local addonName, ns = ...
local E = EternityUI
local L = ns.L
local Items, Data = ns.Items, ns.Data

---@class EternityUIGearTooltip
---@field running boolean
---@field hooked boolean?
local Tooltip = { running = false }
ns.Tooltip = Tooltip

local function secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

--- The line for an item: "Sets: A, B", or nil when it's in none.
---@param item string|integer
---@param exact boolean
---@return string?
function Tooltip.Line(item, exact)
    local sets = Data:SetsWith(item, exact)
    if #sets == 0 then
        return nil
    end
    return L.TOOLTIP_SETS:format(table.concat(sets, ", "))
end

function Tooltip.OnItem(tip, data)
    if not Tooltip.running or not E.store:Get(addonName, "tooltip.sets") then
        return
    end
    if not tip or not tip.AddLine or (tip.IsForbidden and tip:IsForbidden()) then
        return
    end
    local id = data and data.id
    if type(id) ~= "number" or secret(id) then
        return
    end
    -- The copy shown, when the tooltip knows it.
    local item, exact = id, false
    if tip.GetItem then
        local _, link = tip:GetItem()
        local stored = type(link) == "string" and not secret(link) and Items.FromLink(link)
        if stored and Items.ID(stored) == id then
            item, exact = stored, true
        end
    end
    local line = Tooltip.Line(item, exact)
    if line then
        local c = E.Theme.accent or { 0.3, 0.75, 1 }
        tip:AddLine(line, c[1], c[2], c[3], true)
    end
end

function Tooltip:Start()
    self.running = true
    if not self.hooked and TooltipDataProcessor and Enum.TooltipDataType then
        self.hooked = true
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, Tooltip.OnItem)
    end
end

function Tooltip:Stop()
    self.running = false
end
