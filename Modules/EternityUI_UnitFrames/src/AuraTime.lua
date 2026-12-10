-- EternityUI_UnitFrames: the time left inside each buff and debuff icon. The same way as the
-- Auras module's number (EternityUI_Auras/src/Time.lua, whose formatter and curve helpers are
-- copied here: modules don't depend on each other), with the colors of the Action Bars'
-- cooldown numbers (over a minute, under a minute, about to end).
-- Nothing here reads a time in Lua: in combat, battlegrounds and arenas aura durations are
-- secret. The aura container's duration text binding draws the number with our rule formatter
-- and takes its color from a step curve over the time left; the game evaluates both, so they
-- work with secret durations too. Buttons the container locks while auras are secret are left
-- alone (AuraBox.WhenFree) and styled once they're free.

---@type string, EternityUIUnitFramesNamespace
local _, ns = ...
local E = EternityUI
local Theme = E.Theme
local Style = ns.Style
local U, Opt = Style.U, Style.Opt

---@class EternityUIUnitFramesAuraTime
local AuraTime = {}
ns.AuraTime = AuraTime

local MINUTE = 60

local function rounding(name)
    local modes = Enum and Enum.NumericRuleFormatRounding
    return modes and modes[name] or nil
end

-- In the "seconds" format, where whole seconds give way to minutes: it's for short timers, and
-- a long aura's 4-digit seconds (5051) don't fit in an icon, 3 digits (599) do.
local SECONDS_ONLY_UP_TO = 10 * MINUTE
AuraTime.SECONDS_ONLY_UP_TO = SECONDS_ONLY_UP_TO

--- The breakpoints of the number's rule formatter: tenths under `decimals` seconds (0: never),
--- whole seconds (rounded up, like Blizzard's) up to a minute, then minutes (2m), hours and
--- days. With `secondsOnly` (the "seconds" format), whole seconds up to 10 minutes (90 reads 90,
--- never 2m), then minutes (5051 reads 85m), hours and days as usual.
---@param decimals number
---@param secondsOnly boolean?
---@return table[]
function AuraTime.Breakpoints(decimals, secondsOnly)
    local up, down = rounding("Up"), rounding("Down")
    local points = {}
    if decimals and decimals > 0 then
        points[#points + 1] = { threshold = 0, format = "%.1f", step = 0.1, rounding = down }
    end
    points[#points + 1] =
        { threshold = decimals and decimals > 0 and decimals or 0, format = "%d", step = 1, rounding = up }
    local minutes = secondsOnly and SECONDS_ONLY_UP_TO or MINUTE
    points[#points + 1] =
        { threshold = minutes, format = "%dm", components = { { div = 60, step = 1, rounding = up } } }
    points[#points + 1] =
        { threshold = 90 * 60, format = "%dh", components = { { div = 3600, step = 1, rounding = up } } }
    points[#points + 1] =
        { threshold = 36 * 3600, format = "%dd", components = { { div = 86400, step = 1, rounding = up } } }
    return points
end

--- A new rule formatter (NumericRuleFormatter) for the number, nil when the client has none.
---@param decimals number
---@param secondsOnly boolean?
---@return table?
function AuraTime.NewFormatter(decimals, secondsOnly)
    if not (C_StringUtil and C_StringUtil.CreateNumericRuleFormatter) then
        return nil
    end
    local ok, formatter = pcall(C_StringUtil.CreateNumericRuleFormatter)
    if not ok or not formatter then
        return nil
    end
    if not pcall(formatter.SetBreakpoints, formatter, AuraTime.Breakpoints(decimals, secondsOnly)) then
        return nil
    end
    return formatter
end

--- The number's colors as steps over the time left, from 0 up: { { from = seconds, color } }.
--- About to end under `expiring` seconds (0: never), under a minute, then over a minute. With
--- `showBelow` (seconds, 0: never), clear from there up: the number only shows under it. The
--- game evaluates the curve, so this works with secret times too.
---@param colors table { expiring, seconds, minutes } as {r, g, b}
---@param expiring number
---@param showBelow number?
---@return table[]
function AuraTime.ColorSteps(colors, expiring, showBelow)
    local steps = {}
    if expiring and expiring > 0 then
        steps[#steps + 1] = { from = 0, color = colors.expiring }
    end
    steps[#steps + 1] = { from = math.min(expiring or 0, MINUTE), color = colors.seconds }
    steps[#steps + 1] = { from = MINUTE, color = colors.minutes }
    if steps[1].from == steps[2].from then
        table.remove(steps, 1)
    end
    if showBelow and showBelow > 0 then
        local kept = {}
        for _, step in ipairs(steps) do
            if step.from < showBelow then
                kept[#kept + 1] = step
            end
        end
        kept[#kept + 1] = { from = showBelow, color = AuraTime.CLEAR }
        steps = kept
    end
    return steps
end

-- The number's color above "Only under": fully clear.
AuraTime.CLEAR = { 0, 0, 0, 0 }

--- The color of a time left by the steps (for the tests and the preview; the game evaluates the
--- real one).
---@param steps table[]
---@param seconds number
---@return table
function AuraTime.ColorAt(steps, seconds)
    local color = steps[1].color
    for _, step in ipairs(steps) do
        if seconds >= step.from then
            color = step.color
        end
    end
    return color
end

--- The color curve the duration text binding evaluates over the time left. Nil without curves.
---@param steps table[]
---@return table?
function AuraTime.ColorCurve(steps)
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then
        return nil
    end
    local ok, curve = pcall(function()
        local curve = C_CurveUtil.CreateColorCurve()
        if Enum.LuaCurveType and curve.SetType then
            curve:SetType(Enum.LuaCurveType.Step)
        end
        for _, step in ipairs(steps) do
            local c = step.color
            curve:AddPoint(step.from, CreateColor(c[1], c[2], c[3], c[4] or 1))
        end
        return curve
    end)
    return ok and curve or nil
end

-- Where the number goes: point on the number, point on the icon, and a pixel in from the edge.
local ANCHORS = {
    center = { "CENTER", "CENTER", 0, 0 },
    top = { "TOP", "TOP", 0, -1 },
    bottom = { "BOTTOM", "BOTTOM", 0, 1 },
    topleft = { "TOPLEFT", "TOPLEFT", 1, -1 },
    topright = { "TOPRIGHT", "TOPRIGHT", -1, -1 },
    bottomleft = { "BOTTOMLEFT", "BOTTOMLEFT", 1, 1 },
    bottomright = { "BOTTOMRIGHT", "BOTTOMRIGHT", -1, 1 },
    below = { "TOP", "BOTTOM", 0, -1 },
    above = { "BOTTOM", "TOP", 0, 1 },
}
AuraTime.ANCHORS = ANCHORS

--- The number's anchor: point, the icon's point, x, y.
---@param position string
---@return string point
---@return string relativePoint
---@return number x
---@return number y
function AuraTime.Anchor(position)
    local a = ANCHORS[position] or ANCHORS.center
    return a[1], a[2], a[3], a[4]
end

--- The number's font size for an icon size and a percentage of it (never under 6).
---@param iconSize number
---@param percent number?
---@return number
function AuraTime.FontSize(iconSize, percent)
    return math.max(6, math.floor(iconSize * (percent or 50) / 100 + 0.5))
end

--- SetFont's flags for the "outline" option.
---@param outline string?
---@return string
function AuraTime.Flags(outline)
    if outline == "OUTLINE" or outline == "THICKOUTLINE" then
        return outline
    end
    return ""
end

-- Formatters, curves and bindings, made once per set of options and shared by every button.
local cache = {}

local function cached(key, make)
    local value = cache[key]
    if value == nil then
        value = make() or false
        cache[key] = value
    end
    return value or nil
end

--- The shared options of the number, read from the store.
---@return table
function AuraTime.Config()
    local RGBA = Theme.RGBA
    return {
        decimals = Opt("auraTime.decimals") or 0,
        enabled = Opt("auraTime.enabled") and true or false,
        secondsOnly = Opt("auraTime.format") ~= "minutes",
        expiring = Opt("auraTime.expiring") or 0,
        showBelow = Opt("auraTime.showBelow") or 0,
        outline = Opt("auraTime.outline"),
        hideBlizzard = Opt("auraTime.hideBlizzard") and true or false,
        colors = {
            minutes = RGBA(Opt("auraTime.colorMinutes")),
            seconds = RGBA(Opt("auraTime.colorSeconds")),
            expiring = RGBA(Opt("auraTime.colorExpiring")),
        },
    }
end

local function colorKey(colors, expiring, showBelow)
    local parts = { tostring(expiring), tostring(showBelow) }
    for _, name in ipairs({ "minutes", "seconds", "expiring" }) do
        local c = colors[name]
        parts[#parts + 1] = string.format("%.3f,%.3f,%.3f", c[1], c[2], c[3])
    end
    return table.concat(parts, "|")
end

--- What the container's duration text gets: our formatter (in a binding that updates fast enough
--- for tenths) and the color curve over the time left.
---@param cfg table? AuraTime.Config()
---@return table
function AuraTime.DurationTextOptions(cfg)
    cfg = cfg or AuraTime.Config()
    local decimals, secondsOnly = cfg.decimals, cfg.secondsOnly
    local formatKey = "format:" .. decimals .. ":" .. tostring(secondsOnly)
    local formatter = cached(formatKey, function()
        return AuraTime.NewFormatter(decimals, secondsOnly)
    end)
    local options = {}
    if formatter then
        options.textFormatter = formatter
        options.binding = cached("binding:" .. formatKey, function()
            if not (C_DurationUtil and C_DurationUtil.CreateDurationTextBinding) then
                return nil
            end
            local ok, binding = pcall(C_DurationUtil.CreateDurationTextBinding)
            if not ok or not binding then
                return nil
            end
            pcall(binding.SetFormatter, binding, formatter)
            -- Tenths need a quicker update than whole seconds.
            pcall(binding.SetUpdateInterval, binding, decimals > 0 and 0.1 or 0.25)
            return binding
        end)
    end
    local curve = cached("color:" .. colorKey(cfg.colors, cfg.expiring, cfg.showBelow), function()
        return AuraTime.ColorCurve(AuraTime.ColorSteps(cfg.colors, cfg.expiring, cfg.showBelow))
    end)
    local property = Enum.DurationTextBindingProperty and Enum.DurationTextBindingProperty.RemainingDuration
    if curve and property then
        options.textColor = { curve = curve, property = property }
    end
    return options
end

--- Our number's look on a button's font string: the frames' font at a share of the icon's size,
--- the outline, and its place.
---@param text table FontString
---@param anchor table the icon
---@param key string the frame's options key
---@param size number the icon's size
---@param cfg table AuraTime.Config()
function AuraTime.StyleText(text, anchor, key, size, cfg)
    local file, scale = Style.FontFile()
    local px = AuraTime.FontSize(size, U(key, "Auras", "timeSize"))
    local flags = AuraTime.Flags(cfg.outline)
    if not text:SetFont(file, px * scale, flags) then
        text:SetFont(Theme.font, px * Theme.fontScale, flags)
    end
    text:SetShadowOffset(1, -1)
    text:SetShadowColor(0, 0, 0, flags == "" and 0.9 or 0)
    local point, relative, x, y = AuraTime.Anchor(U(key, "Auras", "timePosition"))
    text:ClearAllPoints()
    text:SetPoint(point, anchor, relative, x, y)
    text:SetJustifyH(point:find("LEFT") and "LEFT" or point:find("RIGHT") and "RIGHT" or "CENTER")
end

--- The number on one of the container's buttons, from the frame's options: attached to the
--- container's duration text, or detached. Blizzard's countdown on our shadow only shows when
--- our number is off and the player wants it: never two numbers. Call only while the button
--- can be touched (AuraBox.WhenFree).
---@param button table
---@param key string the frame's options key
---@param size number the icon's size
function AuraTime.Apply(button, key, size)
    local text = button.etTime
    if not text then
        return
    end
    local cfg = AuraTime.Config()
    local on = cfg.enabled and U(key, "Auras", "timeText") and true or false
    button.etCooldown:SetHideCountdownNumbers(on or cfg.hideBlizzard)
    AuraTime.StyleText(text, button.etIcon, key, size, cfg)
    if on then
        local options = AuraTime.DurationTextOptions(cfg)
        if not pcall(button.SetDurationText, button, text, options) then
            pcall(button.SetDurationText, button, text, {})
        end
        text:Show()
        button.etTimeOn = true
    elseif button.etTimeOn ~= false then
        if button.ClearDurationText then
            pcall(button.ClearDurationText, button)
        end
        text:SetText("")
        text:Hide()
        button.etTimeOn = false
    end
end
