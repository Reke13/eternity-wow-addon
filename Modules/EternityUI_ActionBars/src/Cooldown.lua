-- Cooldown numbers: the time left on each action button (bars 1-8) while its spell or item cools
-- down, in our own FontString on our own child frame (nothing is written on the secure buttons).
-- The text follows the button's main cooldown (LibActionButton's `cooldown`): charges and loss of
-- control have their own Cooldown frames and keep their own look.
--
-- The times are read from the Cooldown frame each time it's set. They can be secret (often in
-- combat): then nothing is compared or computed, our text hides and Blizzard's own countdown
-- shows in its place, with our font, place and minimum duration, since the game can draw a
-- secret time (with our seconds-only formatter when the option asks for it). One shared ticker
-- updates the texts, and runs only while some button counts down.

---@type string, EternityUIActionBarsNamespace
local addonName, ns = ...
local E = EternityUI
local Theme = E.Theme

---@class EternityUIActionBarsCooldownState
---@field button table
---@field bar table bar definition (Bars.LIST)
---@field cooldown table the button's main Cooldown frame
---@field holder table our frame over the cooldown
---@field text table our FontString
---@field start number? seconds, when counting down
---@field duration number?
---@field set boolean? a cooldown was set and not cleared since
---@field secret boolean? the running cooldown's times are secret: Blizzard's countdown shows
---@field shown string? text on screen now
---@field band string? color band on screen now
---@field original table Blizzard countdown's font, points, minimum and formatter before we touched them
---@field styled boolean? Blizzard's countdown has our look now

---@class EternityUIActionBarsCooldown
---@field states table<table, EternityUIActionBarsCooldownState> by button
---@field running table<EternityUIActionBarsCooldownState, boolean> counting down now
---@field cfg table options, read by Refresh
---@field ticker table? the shared ticker, while some text counts down
local Cooldown = {
    states = {},
    running = {},
    cfg = {},
}
ns.Cooldown = Cooldown

-- The button size the text size option is given for.
Cooldown.REFERENCE = 36
-- Seconds between two updates of the texts.
Cooldown.INTERVAL = 0.1

local MINUTE, HOUR = 60, 3600

local issecret = issecretvalue or function()
    return false
end

local function opt(path)
    return E.store:Get(addonName, path)
end

-- Formatting ---------------------------------------------------------------------------------------

--- The text for a time left: tenths below `decimals` seconds (0 = never), whole seconds up to a
--- minute, then minutes ("2m") and hours ("1h"), rounded up so it never reads 0 while running.
--- With `secondsOnly`, whole seconds all the way up ("90", "125").
---@param remaining number seconds
---@param decimals number?
---@param secondsOnly boolean?
---@return string
function Cooldown.Format(remaining, decimals, secondsOnly)
    if remaining < (decimals or 0) then
        -- Floor to a tenth: 2.96 reads 2.9, never 3.0 below a threshold of 3.
        return string.format("%.1f", math.floor(remaining * 10) / 10)
    end
    local seconds = math.ceil(remaining)
    if seconds < MINUTE or secondsOnly then
        return tostring(seconds)
    end
    local minutes = math.ceil(remaining / MINUTE)
    if minutes < MINUTE then
        return minutes .. "m"
    end
    return math.ceil(remaining / HOUR) .. "h"
end

--- The color band of a time left: "expiring" below `expiring` seconds, "seconds" up to a minute,
--- "minutes" above.
---@param remaining number
---@param expiring number?
---@return string
function Cooldown.Band(remaining, expiring)
    if remaining < (expiring or 0) then
        return "expiring"
    elseif remaining <= MINUTE then
        return "seconds"
    end
    return "minutes"
end

local BAND_OPTION = { expiring = "colorExpiring", seconds = "colorSeconds", minutes = "colorMinutes" }

--- The options, read once per Refresh (the ticker doesn't touch the store).
---@return table
function Cooldown.ReadConfig()
    local cfg = {
        enabled = opt("cooldown.enabled"),
        hideBlizzard = opt("cooldown.hideBlizzard"),
        minDuration = opt("cooldown.minDuration"),
        decimals = opt("cooldown.decimals"),
        secondsOnly = opt("cooldown.secondsOnly") and true or false,
        expiring = opt("cooldown.expiring"),
        size = opt("cooldown.size"),
        scale = opt("cooldown.scale"),
        font = opt("cooldown.font"),
        outline = opt("cooldown.outline"),
        point = ns.Style.POINTS[opt("cooldown.position")] or "CENTER",
        x = opt("cooldown.offsetX"),
        y = opt("cooldown.offsetY"),
        colors = {},
    }
    for band, key in pairs(BAND_OPTION) do
        cfg.colors[band] = { Theme.Color(opt("cooldown." .. key)) }
    end
    -- One formatter for every button, made again only when the decimals change.
    if cfg.secondsOnly then
        local cached = Cooldown.formatters or {}
        Cooldown.formatters = cached
        local key = cfg.decimals or 0
        if cached[key] == nil then
            cached[key] = Cooldown.SecondsFormatter(cfg.decimals) or false
        end
        cfg.formatter = cached[key] or nil
    end
    return cfg
end

--- Whether a bar's buttons hide Blizzard's numbers (read straight from the options: LibActionButton
--- asks before the first Refresh).
---@param id string
---@return boolean
function Cooldown.HidesBlizzard(id)
    return opt("cooldown.enabled") and opt("cooldown.hideBlizzard") and opt(id .. ".cooldownText") == true or false
end

--- Whether a bar (or option group, for the preview) shows the numbers.
---@param id string
---@return boolean
function Cooldown.WantedFor(id)
    return Cooldown.cfg.enabled and opt(id .. ".cooldownText") == true or false
end

--- Font file, size and flags for a button of `size` (the bar's size option).
---@param size number?
---@return string file, number size, string flags
function Cooldown.Font(size)
    local cfg = Cooldown.cfg
    local file, fontScale = Theme.Font(cfg.font)
    local factor = cfg.scale and (size or Cooldown.REFERENCE) / Cooldown.REFERENCE or 1
    local flags = cfg.outline ~= "NONE" and cfg.outline or ""
    return file, math.max(6, math.floor(cfg.size * fontScale * factor + 0.5)), flags, factor
end

--- Places a FontString like the options ask, over `anchor`.
---@param text table
---@param anchor table
---@param size number? the button's size
function Cooldown.Style(text, anchor, size)
    local cfg = Cooldown.cfg
    local file, fontSize, flags, factor = Cooldown.Font(size)
    text:SetFont(file, fontSize, flags)
    text:ClearAllPoints()
    text:SetPoint(cfg.point, anchor, cfg.point, cfg.x * factor, cfg.y * factor)
end

--- Puts the text and color of a time left on a FontString (the preview uses it too).
---@param text table
---@param remaining number
---@return string shown, string band
function Cooldown.Paint(text, remaining)
    local cfg = Cooldown.cfg
    local shown = Cooldown.Format(remaining, cfg.decimals, cfg.secondsOnly)
    local band = Cooldown.Band(remaining, cfg.expiring)
    text:SetText(shown)
    text:SetTextColor(unpack(cfg.colors[band]))
    return shown, band
end

-- Ticker -------------------------------------------------------------------------------------------

-- The shared ticker (C_Timer.NewTicker): created when the first text starts counting, cancelled
-- when the last one stops.
local function startTicker()
    if not Cooldown.ticker then
        Cooldown.ticker = C_Timer.NewTicker(Cooldown.INTERVAL, function()
            Cooldown.Tick()
        end)
    end
end

local function stopTicker()
    if Cooldown.ticker then
        Cooldown.ticker:Cancel()
        Cooldown.ticker = nil
    end
end

local function stop(state)
    Cooldown.running[state] = nil
    state.start, state.duration, state.shown, state.band = nil, nil, nil, nil
    state.text:Hide()
    if not next(Cooldown.running) then
        stopTicker()
    end
end

-- Shows the time left of a counting state (or stops it when it's over).
local function tick(state, now)
    local remaining = state.start + state.duration - now
    if remaining <= 0 then
        stop(state)
        return
    end
    local cfg = Cooldown.cfg
    local shown = Cooldown.Format(remaining, cfg.decimals, cfg.secondsOnly)
    if shown ~= state.shown then
        state.shown = shown
        state.text:SetText(shown)
    end
    local band = Cooldown.Band(remaining, cfg.expiring)
    if band ~= state.band then
        state.band = band
        state.text:SetTextColor(unpack(cfg.colors[band]))
    end
    state.text:Show()
end

--- Updates every counting text now (the ticker calls it every INTERVAL).
function Cooldown.Tick()
    local now = GetTime()
    for state in pairs(Cooldown.running) do
        tick(state, now)
    end
end

-- Blizzard's countdown ------------------------------------------------------------------------------

local function rounding(name)
    local modes = Enum and Enum.NumericRuleFormatRounding
    return modes and modes[name] or nil
end

--- A rule formatter for Blizzard's countdown when the times are secret (the game formats them):
--- tenths below `decimals` seconds, then whole seconds rounded up, with no minutes or hours. Nil
--- when the client has no rule formatters.
---@param decimals number?
---@return table?
function Cooldown.SecondsFormatter(decimals)
    if not (C_StringUtil and C_StringUtil.CreateNumericRuleFormatter) then
        return nil
    end
    local ok, formatter = pcall(C_StringUtil.CreateNumericRuleFormatter)
    if not ok or not formatter then
        return nil
    end
    local points = {}
    if decimals and decimals > 0 then
        points[1] = { threshold = 0, format = "%.1f", step = 0.1, rounding = rounding("Down") }
    end
    points[#points + 1] =
        { threshold = decimals and decimals > 0 and decimals or 0, format = "%d", step = 1, rounding = rounding("Up") }
    if not pcall(formatter.SetBreakpoints, formatter, points) then
        return nil
    end
    return formatter
end

-- Hands Blizzard's countdown our seconds-only formatter, or gives it back the one it had.
local function setFormatter(cooldown, formatter)
    if cooldown.SetCountdownFormatter then
        pcall(cooldown.SetCountdownFormatter, cooldown, formatter)
    end
end

local function call(object, method, ...)
    local fn = object[method]
    if fn then
        return fn(object, ...)
    end
end

-- Blizzard's countdown as it was, given back when our numbers are off for the button.
local function snapshot(cooldown)
    local original = {}
    local ok, minimum = pcall(call, cooldown, "GetMinimumCountdownDuration")
    original.minimum = ok and not issecret(minimum) and minimum or 0
    local hasFormatter, formatter = pcall(call, cooldown, "GetCountdownFormatter")
    original.formatter = hasFormatter and formatter or nil
    local text = call(cooldown, "GetCountdownFontString")
    if text then
        original.text = text
        original.font = { text:GetFont() }
        original.points = {}
        for i = 1, text:GetNumPoints() do
            original.points[i] = { text:GetPoint(i) }
        end
    end
    return original
end

-- What LibActionButton would do with Blizzard's numbers: the game option.
local function blizzardDefaultHidden()
    return not C_CVar.GetCVarBool("countdownForCooldowns")
end

-- Blizzard's countdown for a state: hidden while our text counts, shown (with our look) while the
-- times are secret, or back to how it was when our numbers are off for the button.
local function applyBlizzard(state, wanted)
    local cooldown, original = state.cooldown, state.original
    if not wanted then
        cooldown:SetHideCountdownNumbers(blizzardDefaultHidden())
        if state.styled then
            state.styled = false
            setFormatter(cooldown, original.formatter)
            call(cooldown, "SetMinimumCountdownDuration", original.minimum)
            local text = original.text
            if text and original.font[1] then
                text:SetFont(original.font[1], original.font[2], original.font[3])
                text:ClearAllPoints()
                for _, point in ipairs(original.points) do
                    text:SetPoint(unpack(point))
                end
            end
        end
        return
    end
    local cfg = Cooldown.cfg
    state.styled = true
    setFormatter(cooldown, cfg.formatter or original.formatter)
    -- In milliseconds, on the whole duration: the game hides the global cooldown too.
    call(cooldown, "SetMinimumCountdownDuration", math.floor(cfg.minDuration * 1000 + 0.5))
    if original.text then
        Cooldown.Style(original.text, cooldown, opt(state.bar.id .. ".size"))
        original.text:SetTextColor(unpack(cfg.colors.seconds))
    end
    if state.secret then
        cooldown:SetHideCountdownNumbers(false)
    else
        cooldown:SetHideCountdownNumbers(cfg.hideBlizzard or blizzardDefaultHidden())
    end
end

-- Buttons ------------------------------------------------------------------------------------------

--- Reads the button's cooldown again (after the button set or cleared it) and starts, stops or
--- hands the text over to Blizzard.
---@param state EternityUIActionBarsCooldownState
function Cooldown.Update(state)
    local wanted = Cooldown.active and Cooldown.WantedFor(state.bar.id)
    local cooldown = state.cooldown
    local start, duration
    -- A cleared Cooldown keeps returning its last times: read them only while one is set.
    if wanted and state.set then
        start, duration = cooldown:GetCooldownTimes()
    end
    state.secret = issecret(start) or issecret(duration)
    if state.secret then
        stop(state)
    elseif start and duration and duration > 0 and duration >= Cooldown.cfg.minDuration * 1000 then
        state.start, state.duration = start / 1000, duration / 1000
        state.shown, state.band = nil, nil
        Cooldown.running[state] = true
        startTicker()
        tick(state, GetTime())
    else
        stop(state)
    end
    applyBlizzard(state, wanted)
end

local function onCleared(state)
    state.set, state.secret = false, false
    stop(state)
end

--- Gives an action button its text (once, out of combat: it creates a child frame).
---@param button table
---@param bar table
function Cooldown.Attach(button, bar)
    local cooldown = button.cooldown
    if Cooldown.states[button] or not cooldown then
        return
    end
    local holder = CreateFrame("Frame", nil, button)
    holder:SetAllPoints(button)
    holder:SetFrameLevel(cooldown:GetFrameLevel() + 2)
    local text = holder:CreateFontString(nil, "OVERLAY")
    local state = {
        button = button,
        bar = bar,
        cooldown = cooldown,
        holder = holder,
        text = text,
        original = snapshot(cooldown),
    }
    Cooldown.states[button] = state
    text:Hide()
    local function update()
        state.set = true
        Cooldown.Update(state)
    end
    -- Post-hooks on our own Cooldown frame's methods: the frame keeps working as it was.
    for _, method in ipairs({ "SetCooldown", "SetCooldownFromDurationObject", "SetCooldownDuration" }) do
        if cooldown[method] then
            hooksecurefunc(cooldown, method, update)
        end
    end
    for _, method in ipairs({ "Clear", "Hide" }) do
        hooksecurefunc(cooldown, method, function()
            onCleared(state)
        end)
    end
end

--- Applies the options to every text: font, place, colors, which bars show them. Safe in combat
--- (only our frames and the Cooldown frames' countdown settings).
function Cooldown:Refresh()
    self.active = ns.Bars.running and true or false
    self.cfg = self.ReadConfig()
    for button, state in pairs(self.states) do
        self.Style(state.text, button, opt(state.bar.id .. ".size"))
        state.shown, state.band = nil, nil
        self.Update(state)
    end
end

--- Whether an option path is one of the numbers' (they apply without rebuilding the bars).
---@param path string?
---@return boolean
function Cooldown.Owns(path)
    return path ~= nil and (path:find("^cooldown%.") ~= nil or path:find("%.cooldownText$") ~= nil)
end
