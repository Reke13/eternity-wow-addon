-- The time left on an aura: how its number looks and the warning before it ends. Pure helpers
-- (no frames), used by Frame.lua and the tests.
-- The container hands every button's time to the game, not to us: in combat aura durations are
-- secret (in Forever, in any combat), so nothing here ever reads a time in Lua. Instead:
--   * The number is drawn by the container's duration text binding, with our rule formatter
--     (decimals under N seconds, then whole seconds, minutes, hours; or only seconds) and a step color curve
--     over the time left (normal, "running out", the warning's color). The game evaluates both
--     itself, so they work in combat too.
--   * The warning's border (Frame.lua) takes its alpha from the button's duration object
--     evaluated through a step curve: 1 under the threshold, 0 otherwise. The result is secret in
--     combat, and is only handed to SetAlpha, which takes secret values; it's never compared.

---@type string, EternityUIAurasNamespace
local _, ns = ...

---@class EternityUIAurasTime
local Time = {}
ns.Time = Time

-- Shortest time a "live" aura can have left: below it the duration is zero (no aura on the button,
-- or one that doesn't run out) and the warning stays off.
Time.LIVE = 0.05

local function rounding(name)
    local modes = Enum and Enum.NumericRuleFormatRounding
    return modes and modes[name] or nil
end

--- The breakpoints of the number's rule formatter: tenths under `decimals` seconds (0: never),
--- whole seconds (rounded up, like Blizzard's) up to 90, then minutes, hours and days. With
--- `secondsOnly`, whole seconds all the way up (90 reads 90, never 2m).
---@param decimals number
---@param secondsOnly boolean?
---@return table[]
function Time.Breakpoints(decimals, secondsOnly)
    local up, down = rounding("Up"), rounding("Down")
    local points = {}
    if decimals and decimals > 0 then
        points[#points + 1] = { threshold = 0, format = "%.1f", step = 0.1, rounding = down }
    end
    points[#points + 1] =
        { threshold = decimals and decimals > 0 and decimals or 0, format = "%d", step = 1, rounding = up }
    if secondsOnly then
        return points
    end
    points[#points + 1] = { threshold = 90, format = "%dm", components = { { div = 60, step = 1, rounding = up } } }
    points[#points + 1] =
        { threshold = 90 * 60, format = "%dh", components = { { div = 3600, step = 1, rounding = up } } }
    points[#points + 1] =
        { threshold = 36 * 3600, format = "%dd", components = { { div = 86400, step = 1, rounding = up } } }
    return points
end

--- The number's formatter (a NumericRuleFormatter), nil when the client has none.
---@param decimals number
---@param secondsOnly boolean?
---@return table?
function Time.Formatter(decimals, secondsOnly)
    if not (C_StringUtil and C_StringUtil.CreateNumericRuleFormatter) then
        return nil
    end
    local ok, formatter = pcall(C_StringUtil.CreateNumericRuleFormatter)
    if not ok or not formatter then
        return nil
    end
    if not pcall(formatter.SetBreakpoints, formatter, Time.Breakpoints(decimals, secondsOnly)) then
        return nil
    end
    return formatter
end

--- The number's colors as steps over the time left: { { from = seconds, color = {r,g,b} } },
--- from 0 up. `o`: color, colorByTime, soonSeconds, soonColor, mark (seconds or nil), markColor.
---@param o table
---@return table[]
function Time.ColorSteps(o)
    local cuts = {}
    if o.colorByTime and o.soonSeconds and o.soonSeconds > 0 then
        cuts[#cuts + 1] = { below = o.soonSeconds, color = o.soonColor }
    end
    if o.mark and o.mark > 0 and o.markColor then
        cuts[#cuts + 1] = { below = o.mark, color = o.markColor }
    end
    -- The lowest threshold wins under it: the warning under its seconds, even when "running out"
    -- starts later.
    table.sort(cuts, function(a, b)
        return a.below < b.below
    end)
    local steps = {}
    local from = 0
    for _, cut in ipairs(cuts) do
        if cut.below > from then
            steps[#steps + 1] = { from = from, color = cut.color }
            from = cut.below
        end
    end
    steps[#steps + 1] = { from = from, color = o.color }
    return steps
end

--- The color of a time left by the steps (for the tests and the Mover's samples; the game
--- evaluates the real one).
---@param steps table[]
---@param seconds number
---@return table
function Time.ColorAt(steps, seconds)
    local color = steps[1].color
    for _, step in ipairs(steps) do
        if seconds >= step.from then
            color = step.color
        end
    end
    return color
end

local function stepCurve()
    local curve = C_CurveUtil.CreateColorCurve()
    if Enum.LuaCurveType and curve.SetType then
        curve:SetType(Enum.LuaCurveType.Step)
    end
    return curve
end

--- The color curve the duration text binding evaluates over the time left. Nil without curves.
---@param steps table[]
---@return table?
function Time.ColorCurve(steps)
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then
        return nil
    end
    local ok, curve = pcall(function()
        local curve = stepCurve()
        for _, step in ipairs(steps) do
            local c = step.color
            curve:AddPoint(step.from, CreateColor(c[1], c[2], c[3], 1))
        end
        return curve
    end)
    return ok and curve or nil
end

--- The warning's curve: 1 while a live aura has less than `seconds` left, else 0.
---@param seconds number
---@return table?
function Time.MarkCurve(seconds)
    if not (C_CurveUtil and C_CurveUtil.CreateCurve) then
        return nil
    end
    local ok, curve = pcall(function()
        local curve = C_CurveUtil.CreateCurve()
        if Enum.LuaCurveType and curve.SetType then
            curve:SetType(Enum.LuaCurveType.Step)
        end
        curve:AddPoint(0, 0)
        curve:AddPoint(Time.LIVE, 1)
        curve:AddPoint(math.max(seconds, Time.LIVE * 2), 0)
        return curve
    end)
    return ok and curve or nil
end

local function secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end
Time.IsSecret = secret

--- The warning's alpha for a duration object: 0 or 1, or a secret value in combat (only to be
--- handed to SetAlpha). Nil when there's nothing to evaluate.
---@param duration table? a duration object
---@param curve table? Time.MarkCurve's
---@return any
function Time.MarkValue(duration, curve)
    if not duration or not curve or not duration.EvaluateRemainingDuration then
        return nil
    end
    local ok, value = pcall(duration.EvaluateRemainingDuration, duration, curve)
    if not ok then
        return nil
    end
    return value
end

-- Where the number goes: point on the number, point on the icon, and which way the offsets
-- push it in from the edge.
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
Time.ANCHORS = ANCHORS

--- The number's anchor: point, the icon's point, x, y.
---@param position string
---@param offsetX number?
---@param offsetY number?
---@return string point
---@return string relativePoint
---@return number x
---@return number y
function Time.Anchor(position, offsetX, offsetY)
    local a = ANCHORS[position] or ANCHORS.center
    -- One pixel off the edge, so the outline doesn't touch the border.
    return a[1], a[2], a[3] + (offsetX or 0), a[4] + (offsetY or 0)
end

--- The number's font size for an icon size and a percentage of it (never under 6).
---@param iconSize number
---@param percent number
---@return number
function Time.FontSize(iconSize, percent)
    return math.max(6, math.floor(iconSize * (percent or 40) / 100 + 0.5))
end

--- The font file for the "font" option.
---@param choice string
---@param themeFont string
---@return string
function Time.FontFile(choice, themeFont)
    if choice == "blizzard" then
        return _G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
    end
    return themeFont
end

--- SetFont's flags for the "outline" option.
---@param outline string?
---@return string
function Time.Flags(outline)
    if outline == "OUTLINE" or outline == "THICKOUTLINE" then
        return outline
    end
    return ""
end

-- Sounds the warning can play: option value -> SOUNDKIT name (the ones Alerts uses).
Time.SOUNDS = { ready = "READY_CHECK", raid = "RAID_WARNING", tell = "TELL_MESSAGE", ping = "MAP_PING" }
