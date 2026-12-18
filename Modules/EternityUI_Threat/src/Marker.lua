-- The threat widget: a percent text, an icon and a highlight (border or tint) around a region,
-- such as a nameplate's health bar. Each colored part is a stack of four status bars, one per
-- threat status (0-3): the bar of status k fills only once the status reaches k, and bars of
-- higher status draw on top. So SetValue(status) alone shows the status's color, also while
-- the game keeps the status secret, without the addon ever comparing it.

---@type string, EternityUIThreatNamespace
local _, ns = ...
local E = EternityUI
local Secret = E.Secret
local Theme = E.Theme

local Marker = {}
ns.Marker = Marker

local FLAT = Theme.MEDIA .. "fill-0.tga"
local DOT = Theme.MEDIA .. "circle.tga"
local KINDS = { "icon", "overlay", "top", "bottom", "left", "right" }
local EDGES = { "top", "bottom", "left", "right" }
local HIDDEN = { 0, 0, 0, 0 }

Marker.KINDS = KINDS

--- The font file for a "font" option.
---@param choice string?
---@return string
function Marker.FontFile(choice)
    if choice == "blizzard" then
        return _G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
    end
    return Theme.font
end

--- SetFont's flags for an "outline" option.
---@param outline string?
---@return string
function Marker.Flags(outline)
    if outline == "OUTLINE" or outline == "THICKOUTLINE" then
        return outline
    end
    return ""
end

local function steps(m, kind)
    local bars = m.steps[kind]
    if bars then
        return bars
    end
    bars = {}
    for level = 0, 3 do
        local bar = CreateFrame("StatusBar", nil, m.frame)
        bar:SetStatusBarTexture(kind == "icon" and DOT or FLAT)
        bar:SetMinMaxValues(level - 1, level)
        bar:SetValue(level - 1)
        bar:Hide()
        bars[level] = bar
    end
    m.steps[kind] = bars
    return bars
end

--- A new marker on parent. Nothing shows until Layout and Set.
---@param parent table
---@return table
function Marker.New(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(1, 1)
    frame:Hide()
    -- The text sits on a frame of its own so it draws over the bars.
    local top = CreateFrame("Frame", nil, frame)
    top:SetAllPoints(frame)
    local text = top:CreateFontString(nil, "OVERLAY")
    text:SetFont(Theme.font, 10, "OUTLINE")
    return {
        frame = frame,
        top = top,
        text = text,
        steps = {},
        used = {},
        colors = { [0] = HIDDEN, [1] = HIDDEN, [2] = HIDDEN, [3] = HIDDEN },
        quiet = {},
        textColor = { 1, 1, 1, 1 },
    }
end

local function place(bars, fn)
    for level = 0, 3 do
        local bar = bars[level]
        bar:ClearAllPoints()
        fn(bar)
    end
end

--- Places the parts on look.anchor, which becomes the marker's parent so it follows the
--- region's scale, alpha and frame level. look: anchor, text { show, number, size, font,
--- outline, point, relativePoint, x, y }, icon { show, size, side }, highlight ("none",
--- "border", "overlay"), border (thickness), overlay (opacity 0-1).
---@param m table
---@param look table
function Marker.Layout(m, look)
    local anchor, frame = look.anchor, m.frame
    m.anchor = anchor
    if frame:GetParent() ~= anchor then
        frame:SetParent(anchor)
    end
    frame:ClearAllPoints()
    frame:SetAllPoints(anchor)
    Marker.Raise(m)

    local used = {}
    local t = look.text
    local icon = look.icon
    m.showText = t.show and true or false
    m.showValue = t.number == "value"
    local text = m.text
    text:ClearAllPoints()
    text:SetFont(Marker.FontFile(t.font), t.size or 10, Marker.Flags(t.outline))
    text:SetShown(m.showText)
    local point, relativePoint, x, y = t.point or "LEFT", t.relativePoint or "RIGHT", t.x or 0, t.y or 0
    -- The first of icon and number goes on the chosen point; the other beside it.
    local iconFirst = icon.show and (icon.side ~= "right" or not m.showText)
    if not iconFirst then
        text:SetPoint(point, anchor, relativePoint, x, y)
    end
    if icon.show then
        used.icon = true
        local size = icon.size or 12
        local bars = steps(m, "icon")
        place(bars, function(bar)
            bar:SetSize(size, size)
            if iconFirst then
                bar:SetPoint(point, anchor, relativePoint, x, y)
            else
                bar:SetPoint("LEFT", text, "RIGHT", 2, 0)
            end
        end)
        if iconFirst then
            text:SetPoint("LEFT", bars[0], "RIGHT", 2, 0)
        end
    end

    if look.highlight == "overlay" then
        used.overlay = true
        place(steps(m, "overlay"), function(bar)
            bar:SetAllPoints(anchor)
        end)
    elseif look.highlight == "border" then
        local size = look.border or 2
        for _, edge in ipairs(EDGES) do
            used[edge] = true
        end
        place(steps(m, "top"), function(bar)
            bar:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", -size, 0)
            bar:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", size, 0)
            bar:SetHeight(size)
        end)
        place(steps(m, "bottom"), function(bar)
            bar:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -size, 0)
            bar:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", size, 0)
            bar:SetHeight(size)
        end)
        place(steps(m, "left"), function(bar)
            bar:SetPoint("TOPRIGHT", anchor, "TOPLEFT", 0, 0)
            bar:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMLEFT", 0, 0)
            bar:SetWidth(size)
        end)
        place(steps(m, "right"), function(bar)
            bar:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 0, 0)
            bar:SetPoint("BOTTOMLEFT", anchor, "BOTTOMRIGHT", 0, 0)
            bar:SetWidth(size)
        end)
    end
    m.used = used
    m.overlayAlpha = look.overlay or 0.35
    for kind, bars in pairs(m.steps) do
        for level = 0, 3 do
            bars[level]:SetShown(used[kind] == true)
        end
    end
    Marker.Raise(m)
    Marker.Paint(m, m.colors, m.quiet, m.textColor, m.textByThreat)
end

--- Puts the marker's frames above its anchor. The anchor's frame level can change after the
--- marker is laid out (Plater sets its plates' levels as they show), so this runs again on
--- updates when needed.
---@param m table
function Marker.Raise(m)
    local base = m.anchor:GetFrameLevel() + 2
    m.frame:SetFrameLevel(base)
    for _, bars in pairs(m.steps) do
        for level = 0, 3 do
            bars[level]:SetFrameLevel(base + 1 + level)
        end
    end
    m.top:SetFrameLevel(base + 10)
end

--- True if the marker sits below or at its anchor's frame level.
---@param m table
---@return boolean
function Marker.Sunk(m)
    return m.anchor ~= nil and m.frame:GetFrameLevel() <= m.anchor:GetFrameLevel()
end

--- Sets the colors. colors[status] is { r, g, b, a } for each status 0-3; quiet[status] is
--- true for a status that shows nothing (the "all well" one when it's off). textColor is the
--- text's color when it doesn't follow the threat (textByThreat false, or a secret status).
---@param m table
---@param colors table
---@param quiet table
---@param textColor table
---@param textByThreat boolean?
function Marker.Paint(m, colors, quiet, textColor, textByThreat)
    m.colors, m.quiet, m.textColor, m.textByThreat = colors, quiet, textColor, textByThreat
    for kind, bars in pairs(m.steps) do
        for level = 0, 3 do
            local c = colors[level] or HIDDEN
            local alpha = c[4] or 1
            if kind == "overlay" then
                alpha = alpha * (m.overlayAlpha or 0.35)
            end
            -- Only the lowest status can go clear: a clear bar on top would show the color of
            -- the one below it. A quiet top status (a tank's "all well") is hidden by Set when
            -- the status can be read, and shows its color while it's secret.
            if quiet[level] and level == 0 then
                alpha = 0
            end
            bars[level]:SetStatusBarColor(c[1], c[2], c[3], alpha)
        end
    end
end

--- Shows status (0-3) and percent (0-100+), either of them possibly secret. With "Threat value"
--- chosen, value (the raw threat) shows instead of the percent while it can be read.
---@param m table
---@param status any
---@param percent any
---@param value any
function Marker.Set(m, status, percent, value)
    local plain = not Secret.Is(status)
    if plain and m.quiet[status] then
        m.frame:Hide()
        return
    end
    for kind, bars in pairs(m.steps) do
        if m.used[kind] then
            for level = 0, 3 do
                bars[level]:SetValue(status)
            end
        end
    end
    if m.showText then
        local shown = m.showValue and ns.Threat.FormatValue(value)
        if shown then
            m.text:SetText(shown)
        else
            m.text:SetFormattedText("%.0f%%", percent)
        end
        local c = (plain and m.textByThreat) and m.colors[status] or m.textColor
        m.text:SetTextColor(c[1], c[2], c[3], 1)
    end
    m.status = status
    m.frame:Show()
end

--- Hides the marker.
---@param m table
function Marker.Clear(m)
    m.status = nil
    m.frame:Hide()
end
