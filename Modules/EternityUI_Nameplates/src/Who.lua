-- The name of whom each enemy is attacking (its target), on its nameplate's health bar: red if
-- it's you, green for a friend, orange for an enemy player and white for a creature; players can
-- go in their class color instead. Secret-safe: the name goes straight to SetText, and whether
-- it's you picks between two texts with SetAlphaFromBoolean, so nothing is compared.

---@type string, EternityUINameplatesNamespace
local _, ns = ...
local E = EternityUI
local Secret = E.Secret
local Marker = ns.Marker

local Who = {}
ns.Who = Who

-- Positions below the bar held inside its width, and the side the name lines up on.
local SIDES = { bottomLeft = "LEFT", bottomRight = "RIGHT" }

-- The API, so tests can stand in for it without touching the game's globals.
Who.api = {
    exists = _G.UnitExists,
    name = _G.UnitName,
    isUnit = _G.UnitIsUnit,
    isPlayer = _G.UnitIsPlayer,
    isEnemy = _G.UnitIsEnemy,
    class = _G.UnitClass,
}

--- Who's labels on parent: one for you, one for anyone else, both on the same point.
---@param parent table
---@return table
function Who.New(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(1, 1)
    frame:Hide()
    return {
        frame = frame,
        you = frame:CreateFontString(nil, "OVERLAY"),
        other = frame:CreateFontString(nil, "OVERLAY"),
    }
end

--- Puts the labels on look.anchor. look: anchor, size, font, outline, position, gap, y,
--- colors { you, ally, enemy, npc } ({ r, g, b }), classColors.
---@param w table
---@param look table
function Who.Layout(w, look)
    local anchor, frame = look.anchor, w.frame
    w.anchor = anchor
    w.look = look
    if frame:GetParent() ~= anchor then
        frame:SetParent(anchor)
    end
    frame:ClearAllPoints()
    frame:SetAllPoints(anchor)
    frame:SetFrameLevel(anchor:GetFrameLevel() + 12)
    local point, relativePoint, x, y = Marker.Position(look.position, look.gap, look.y)
    -- Below the bar on one side: the text spans the bar's width, lined up on that side, so a long
    -- name is cut at the bar's edge instead of running past it.
    local side = SIDES[look.position]
    for _, text in ipairs({ w.you, w.other }) do
        text:SetFont(Marker.FontFile(look.font), look.size or 9, Marker.Flags(look.outline))
        text:ClearAllPoints()
        if side then
            local below = -(look.gap or 0) + (look.y or 0)
            text:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, below)
            text:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, below)
            text:SetJustifyH(side)
            text:SetWordWrap(false)
        else
            text:SetJustifyH("CENTER")
            text:SetPoint(point, anchor, relativePoint, x, y)
        end
    end
    local c = look.colors.you
    w.you:SetTextColor(c[1], c[2], c[3], 1)
end

-- A plain answer of fn(...), or nil if it's secret or fails.
local function plain(fn, ...)
    if not fn then
        return nil
    end
    local ok, value = pcall(fn, ...)
    if not ok or Secret.Is(value) then
        return nil
    end
    return value
end

-- The color of someone other than you: ally, enemy player (or class color) or creature.
local function colorOf(token, look)
    local api, colors = Who.api, look.colors
    if not plain(api.isPlayer, token) then
        return colors.npc
    end
    if look.classColors then
        local ok, _, class = pcall(api.class, token)
        local color = ok and not Secret.Is(class) and class and _G.RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
        if color then
            return { color.r, color.g, color.b }
        end
    end
    if plain(api.isEnemy, token, "player") then
        return colors.enemy
    end
    return colors.ally
end

--- Shows the name of unit's target, or nothing if it has none.
---@param w table
---@param unit string? a nameplate unit
function Who.Update(w, unit)
    local look = w.look
    local api = Who.api
    local token = unit and unit .. "target"
    if not look or not token or not plain(api.exists, token) then
        w.frame:Hide()
        return
    end
    local name = api.name(token)
    if not Secret.Is(name) and not name then
        w.frame:Hide()
        return
    end
    w.you:SetText(name)
    w.other:SetText(name)
    local isYou = api.isUnit(token, "player")
    if Secret.Is(isYou) then
        w.you:SetAlphaFromBoolean(isYou, 1, 0)
        w.other:SetAlphaFromBoolean(isYou, 0, 1)
    else
        w.you:SetAlpha(isYou and 1 or 0)
        w.other:SetAlpha(isYou and 0 or 1)
    end
    local c = colorOf(token, look)
    w.other:SetTextColor(c[1], c[2], c[3], 1)
    w.frame:Show()
end

--- Shows a sample name as kind ("you", "ally", "enemy", "npc"), for the options' preview.
---@param w table
---@param name string
---@param kind string
---@param class string? a class token, for "Players in their class color"
function Who.Sample(w, name, kind, class)
    local you = kind == "you"
    w.you:SetText(name)
    w.other:SetText(name)
    w.you:SetAlpha(you and 1 or 0)
    w.other:SetAlpha(you and 0 or 1)
    local c = w.look.colors[kind] or w.look.colors.npc
    local classColor = class and w.look.classColors and _G.RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if classColor then
        c = { classColor.r, classColor.g, classColor.b }
    end
    w.other:SetTextColor(c[1], c[2], c[3], 1)
    w.frame:Show()
end

--- Hides the labels.
---@param w table
function Who.Clear(w)
    w.frame:Hide()
end
