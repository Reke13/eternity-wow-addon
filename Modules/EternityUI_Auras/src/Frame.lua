-- One of the module's frames (the target's debuffs, the player's buffs), placed with the Mover.
-- The icons live in Blizzard's custom aura container (CreateFrame("AuraContainer", ...,
-- "CustomAuraContainerTemplate")): it reads, filters, sorts and draws the auras itself, so it
-- keeps working in combat, when aura data is secret to addons. This file only configures it:
--   * Three aura groups (Filters.lua): the frame's list of spells (Spells.lua, edited in the
--     "Spells" tab) first, whoever cast them or only when mine, then the rest.
--   * The buttons get our regions (icon, time shadow and text, stacks, dispel border) through
--     the container's initializer and setters; the container fills them.
--   * The time left (Time.lua): the container's duration text, styled and placed by the frame's
--     "<key>Time" options, with our formatter and color curve. Blizzard's own countdown numbers on
--     the shadow stay hidden, so two numbers never overlap.
--   * The warning before it ends ("<key>Mark"): the number's color (in the curve), and a border or
--     glow over the icon. The border follows the button's duration object, which we get through a
--     hidden duration bar handed to the container; one shared ticker evaluates it with a step
--     curve while some frame shows warnings. Listed spells with their own seconds have groups of
--     their own (Filters.lua), so each button knows its threshold from its group.
--   * In combat the auras are secret and the game can make the buttons forbidden: we never touch
--     a forbidden button (it's styled again once it's free), and never read a time in Lua.
-- Blizzard's own frames are never touched: the target frame's auras and the buff frame keep
-- showing.
-- The container can't be anchored to (it resizes itself), so the Mover moves a holder of our own
-- and the container hangs from one of its corners.
-- A frame's options are the groups "<key>" (what to show), "<key>Frame" and "<key>Look".

---@type string, EternityUIAurasNamespace
local addonName, ns = ...
local E = EternityUI
local Shape, Theme = E.Shape, E.Theme
local L, Filters, Spells, Time, opt = ns.L, ns.Filters, ns.Spells, ns.Time, ns.opt

local SAMPLE_ICONS = { target = 136118, player = 136051 } -- generic icons for the Mover's samples
local SAMPLE_ROWS = 2
local TICK = 0.1 -- seconds between the warnings' updates
local GLOW = "Interface\\Buttons\\UI-ActionButton-Border"
local WHITE = "Interface\\Buttons\\WHITE8X8"

---@class EternityUIAurasFrame
---@field kind EternityUIAurasKind
---@field list EternityUIAurasSpellList
---@field holder table? our frame, moved by the Mover
---@field container table? Blizzard's aura container, once created
---@field buttons table[] aura buttons the container created
---@field groupKeys string[] the container's aura groups, in the order they were added
---@field groupSeconds table<string, number> warning seconds of the groups of spells with their own
---@field cache table formatter and curves, rebuilt when the options change
---@field samples table[]
---@field running boolean? the module runs and this frame is switched on
---@field moverOpen boolean?
local Frame = {}
Frame.__index = Frame
ns.Frame = Frame

---@param kind EternityUIAurasKind
---@return EternityUIAurasFrame
function Frame.New(kind)
    local self = setmetatable({
        kind = kind,
        list = Spells.New(kind),
        buttons = {},
        samples = {},
        groupKeys = {},
        groupSeconds = {},
        cache = {},
    }, Frame)
    Frame.all[#Frame.all + 1] = self
    return self
end

function Frame:Opt(group, option)
    return opt(self.kind.key .. group .. "." .. option)
end

function Frame:Show(option)
    return self:Opt("", option)
end

function Frame:Look(option)
    return self:Opt("Look", option)
end

function Frame:FrameOpt(option)
    return self:Opt("Frame", option)
end

function Frame:TimeOpt(option)
    return self:Opt("Time", option)
end

function Frame:Mark(option)
    return self:Opt("Mark", option)
end

--- The Mover's key of this frame.
function Frame:MoverKey()
    return addonName .. "_" .. self.kind.key
end

-- The "Order" option -> Blizzard's AuraContainerSortMethod (name, value when the enum is missing).
-- The container sorts in secure code, so every order also works in combat with secret auras.
-- The plain ones (name, expiration, default) put the player's own auras first; the "Only" ones
-- don't. "applied" is the order the auras came (aura instance ID).
local SORT_METHODS = {
    expiration = { "Expiration", 4 },
    default = { "Default", 0 },
    name = { "Name", 6 },
    expirationOnly = { "ExpirationOnly", 5 },
    nameOnly = { "NameOnly", 7 },
    applied = { "AuraInstanceIDOnly", 8 },
    important = { "ImportantOnly", 3 },
}

local function sortMethod(key)
    local methods = AuraContainerSortMethod or {}
    local method = SORT_METHODS[key] or SORT_METHODS.expiration
    return methods[method[1]] or method[2]
end

local function sortDirection(reverse)
    local directions = AuraContainerSortDirection or {}
    if reverse then
        return directions.Reverse or 1
    end
    return directions.Normal or 0
end

Frame.SortMethod, Frame.SortDirection = sortMethod, sortDirection

--- What Filters.Groups needs, from this frame's options and list.
function Frame:FilterOptions()
    local always, mine, seconds = self.list:Sets()
    local helpful = self.kind.filter == "HELPFUL"
    return {
        filter = self.kind.filter,
        onlyList = self:Show("onlyList"),
        origin = self:Show("origin"),
        crowdControl = not helpful and self:Show("crowdControl") or nil,
        dispellable = not helpful and self:Show("dispellable") or nil,
        duration = helpful and self:Show("duration") or nil,
        maxMinutes = helpful and self:Show("maxMinutes") or nil,
        max = self:Show("max"),
        always = always,
        mine = mine,
        seconds = seconds,
    }
end

function Frame:RowWidth()
    local size, spacing, perRow = self:Look("size"), self:Look("spacing"), self:Look("perRow")
    return perRow * size + (perRow - 1) * spacing
end

-- The corner the icons start from, from where they grow.
function Frame:Corner()
    local vertical = self:Look("wrap") == "up" and "BOTTOM" or "TOP"
    local horizontal = self:Look("growth") == "left" and "RIGHT" or "LEFT"
    return vertical .. horizontal
end

function Frame:GroupLayout()
    local size, spacing = self:Look("size"), self:Look("spacing")
    return { elementWidth = size, elementHeight = size, elementSpacing = spacing, lineSpacing = spacing }
end

-- Buttons ---------------------------------------------------------------------------------------

local function paintBack(button)
    local field, line = Theme.colors.field or { 0, 0, 0, 0.5 }, Theme.colors.lineStrong or { 0, 0, 0, 1 }
    Shape.Paint(button.etBack, math.min(Theme.radius or 0, 4), field, line)
end

local function forbidden(object)
    return object ~= nil and object.IsForbidden ~= nil and object:IsForbidden()
end
Frame.Forbidden = forbidden

-- While aura data is secret (in Forever, any combat) the container's buttons deny addon code,
-- and so does everything on them (our overlay and bar too), though IsForbidden still says no.
local function aurasSecret()
    return C_Secrets ~= nil and C_Secrets.ShouldAurasBeSecret ~= nil and C_Secrets.ShouldAurasBeSecret() == true
end
Frame.AurasSecret = aurasSecret

-- Whether a container button (and what hangs from it) is off-limits now.
local function locked(button)
    return forbidden(button) or aurasSecret()
end
Frame.Locked = locked

-- The frames made, for the shared ticker and the retries.
Frame.all = {}

-- In combat (and battlegrounds, arenas) the game can make the container's buttons forbidden, as
-- their auras are secret: addon code can't touch them. They wait here and are styled once free.
local waiting = {}
Frame.waiting = waiting
local retry

local function retryWaiting()
    for button, frame in pairs(waiting) do
        if not locked(button) then
            waiting[button] = nil
            frame:StyleButton(button)
        end
    end
    for _, frame in ipairs(Frame.all) do
        if frame.filtersLater and frame.running then
            frame:ApplyFilters()
        end
    end
end
Frame.RetryWaiting = retryWaiting

local function watchRetries()
    if not retry then
        retry = CreateFrame("Frame")
        retry:SetScript("OnEvent", retryWaiting)
        retry:RegisterEvent("PLAYER_REGEN_ENABLED")
        retry:RegisterEvent("PLAYER_ENTERING_WORLD")
    end
end

--- The number's look from the options, for a font string over an icon of `size`.
function Frame:StyleTimeText(text, anchor, size)
    local font, percent, outline = self:TimeOpt("font"), self:TimeOpt("size"), self:TimeOpt("outline")
    text:SetFont(Time.FontFile(font, Theme.font), Time.FontSize(size, percent), Time.Flags(outline))
    local position, offsetX, offsetY = self:TimeOpt("position"), self:TimeOpt("offsetX"), self:TimeOpt("offsetY")
    local point, relative, x, y = Time.Anchor(position, offsetX, offsetY)
    text:ClearAllPoints()
    text:SetPoint(point, anchor, relative, x, y)
    text:SetJustifyH(point:find("LEFT") and "LEFT" or point:find("RIGHT") and "RIGHT" or "CENTER")
end

--- The warning's seconds of a button: its group's (spells with their own), or the frame's. Nil
--- when the warning is off.
function Frame:MarkSeconds(button)
    if not self:Mark("enabled") then
        return nil
    end
    return button and self.groupSeconds[button.etGroup] or self:Mark("seconds")
end

--- The number's color steps for a warning of `seconds` (nil: none).
function Frame:ColorSteps(seconds)
    local RGBA = Theme.RGBA
    return Time.ColorSteps({
        color = RGBA(self:TimeOpt("color")),
        colorByTime = self:TimeOpt("colorByTime"),
        soonSeconds = self:TimeOpt("soonSeconds"),
        soonColor = RGBA(self:TimeOpt("soonColor")),
        mark = seconds and self:Mark("textColor") and seconds or nil,
        markColor = RGBA(self:Mark("color")),
    })
end

-- Formatter and curves are made once per options change and shared by the buttons.
function Frame:Cached(key, make)
    local value = self.cache[key]
    if value == nil then
        value = make() or false
        self.cache[key] = value
    end
    return value or nil
end

--- What the container's duration text gets: our formatter and the color curve over the time left.
function Frame:DurationTextOptions(seconds)
    local decimals = self:TimeOpt("decimals") or 0
    local secondsOnly = self:TimeOpt("secondsOnly") and true or false
    local formatter = self:Cached("formatter", function()
        return Time.Formatter(decimals, secondsOnly)
    end)
    local curve = self:Cached("text:" .. tostring(seconds), function()
        return Time.ColorCurve(self:ColorSteps(seconds))
    end)
    local options = {}
    if formatter then
        options.textFormatter = formatter
        -- Tenths need a quicker update than whole seconds.
        options.binding = self:Cached("binding", function()
            if not (C_DurationUtil and C_DurationUtil.CreateDurationTextBinding) then
                return nil
            end
            local ok, binding = pcall(C_DurationUtil.CreateDurationTextBinding)
            if not ok or not binding then
                return nil
            end
            pcall(binding.SetFormatter, binding, formatter)
            pcall(binding.SetUpdateInterval, binding, decimals > 0 and 0.1 or 0.25)
            return binding
        end)
    end
    local property = Enum.DurationTextBindingProperty and Enum.DurationTextBindingProperty.RemainingDuration
    if curve and property then
        options.textColor = { curve = curve, property = property }
    end
    return options
end

--- The warning's border or glow over a button (or a sample): look and pulse.
function Frame:StyleMark(mark, size)
    local style = self:Mark("enabled") and self:Mark("border") or "none"
    local r, g, b = Theme.Color(self:Mark("color"))
    local edge = self:Mark("borderSize") or 2
    for _, line in ipairs(mark.edges) do
        line:SetShown(style == "border")
        line:SetVertexColor(r, g, b, 1)
    end
    mark.edges[1]:SetHeight(edge)
    mark.edges[2]:SetHeight(edge)
    mark.edges[3]:SetWidth(edge)
    mark.edges[4]:SetWidth(edge)
    mark.glow:SetShown(style == "glow")
    mark.glow:SetVertexColor(r, g, b, 1)
    mark.glow:SetSize(size * 1.8, size * 1.8)
    mark.style = style
    if style ~= "none" and self:Mark("pulse") then
        if not mark.pulse:IsPlaying() then
            mark.pulse:Play()
        end
    else
        mark.pulse:Stop()
    end
end

--- A warning overlay: a child frame of the button (the game refuses anchoring a frame of ours to
--- the container's buttons from outside: "would inherit forbidden aspects") holding the border's
--- four lines and a glow; the pulse fades an inner frame, and the warning's own alpha (maybe
--- secret) goes on the outer one. While the button is forbidden it isn't touched.
function Frame:NewMark(parent)
    local mark = CreateFrame("Frame", nil, parent)
    mark:SetAlpha(0)
    mark.inner = CreateFrame("Frame", nil, mark)
    mark.inner:SetAllPoints()
    local function line()
        local texture = mark.inner:CreateTexture(nil, "OVERLAY")
        texture:SetTexture(WHITE)
        return texture
    end
    mark.edges = { line(), line(), line(), line() }
    local top, bottom, left, right = mark.edges[1], mark.edges[2], mark.edges[3], mark.edges[4]
    top:SetPoint("TOPLEFT")
    top:SetPoint("TOPRIGHT")
    bottom:SetPoint("BOTTOMLEFT")
    bottom:SetPoint("BOTTOMRIGHT")
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMLEFT")
    right:SetPoint("TOPRIGHT")
    right:SetPoint("BOTTOMRIGHT")
    mark.glow = mark.inner:CreateTexture(nil, "ARTWORK")
    mark.glow:SetTexture(GLOW)
    mark.glow:SetBlendMode("ADD")
    mark.glow:SetPoint("CENTER")
    mark.pulse = mark.inner:CreateAnimationGroup()
    mark.pulse:SetLooping("BOUNCE")
    local fade = mark.pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.25)
    fade:SetDuration(0.45)
    return mark
end

--- The duration object the container keeps for a button, from our hidden duration bar. The
--- container keeps one per button for its whole life (Blizzard_AuraButton.lua: "the identity of
--- the duration object [is] stable"), so the one read while the button is free stays good while
--- it's forbidden. Nil when it can't be read.
function Frame:ReadDuration(button)
    local bar = button.etBar
    if not bar or locked(button) or forbidden(bar) or not bar.GetTimerDuration then
        return nil
    end
    local ok, duration = pcall(bar.GetTimerDuration, bar)
    return ok and duration or nil
end

--- Our look on one of the container's buttons: size, fonts and which parts show. A forbidden
--- button waits until it's free.
function Frame:StyleButton(button)
    if locked(button) then
        waiting[button] = self
        watchRetries()
        return
    end
    waiting[button] = nil
    local size = self:Look("size")
    button:SetSize(size, size)
    button.etIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button.etCount:SetFont(Theme.font, self:Look("countSize"), "OUTLINE")
    self:StyleTimeText(button.etTime, button.etIcon, size)
    button.etCooldown:SetDrawSwipe(self:FrameOpt("swipe"))
    -- Our own number replaces Blizzard's countdown on the shadow: never both.
    button.etCooldown:SetHideCountdownNumbers(true)
    paintBack(button)
    -- Parts the container fills are attached or detached: it owns what they show.
    pcall(function()
        if self:FrameOpt("durationText") then
            local options = self:DurationTextOptions(self:MarkSeconds(button))
            if not pcall(button.SetDurationText, button, button.etTime, options) then
                button:SetDurationText(button.etTime, {})
            end
        else
            button:ClearDurationText()
            button.etTime:Hide()
        end
    end)
    pcall(function()
        local wanted = self:FrameOpt("dispelBorder")
        if wanted and not button.etDispelOn then
            button:AddDispelTypeTexture(button.etDispel, {
                style = Enum.CustomAuraButtonDispelTypeTextureStyle and Enum.CustomAuraButtonDispelTypeTextureStyle.Border,
            })
            button.etDispelOn = true
        elseif not wanted and button.etDispelOn then
            button:RemoveDispelTypeTexture(button.etDispel)
            button.etDispel:Hide()
            button.etDispelOn = false
        end
    end)
    local mark = button.etMark
    if mark then
        mark:SetFrameLevel(button:GetFrameLevel() + 6)
        self:StyleMark(mark, size)
    end
    button.etDuration = self:ReadDuration(button) or button.etDuration
end

--- Called by the container for every button it creates, in the group `groupKey`.
function Frame:InitializeButton(button, groupKey)
    button.etGroup = groupKey
    button.etBack = Shape.New(button, "BACKGROUND", -8)
    button.etIcon = button:CreateTexture(nil, "ARTWORK")
    button.etIcon:SetPoint("TOPLEFT", 1, -1)
    button.etIcon:SetPoint("BOTTOMRIGHT", -1, 1)
    button.etCooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    button.etCooldown:SetAllPoints(button.etIcon)
    button.etCooldown:SetReverse(true)
    button.etCooldown:SetDrawEdge(false)
    button.etCooldown:SetHideCountdownNumbers(true)
    -- Texts over the shadow.
    local texts = CreateFrame("Frame", nil, button)
    texts:SetAllPoints()
    texts:SetFrameLevel(button.etCooldown:GetFrameLevel() + 2)
    button.etCount = texts:CreateFontString(nil, "OVERLAY")
    button.etCount:SetPoint("BOTTOMRIGHT", -1, 2)
    button.etTime = texts:CreateFontString(nil, "OVERLAY")
    button.etTime:SetPoint("CENTER", button.etIcon, "CENTER")
    button.etDispel = button:CreateTexture(nil, "OVERLAY")
    button.etDispel:SetAllPoints()
    button.etCount:SetFont(Theme.font, 12, "OUTLINE")
    button.etTime:SetFont(Theme.font, 11, "OUTLINE")

    button:SetIcon(button.etIcon)
    button:SetDurationCooldown(button.etCooldown)
    button:SetApplicationCount(button.etCount)
    -- The warning's parts, apart: if the game refuses any of them, the icon still shows without
    -- the warning's border.
    pcall(function()
        -- Only there to receive the aura's duration object (ReadDuration); never shown.
        local bar = CreateFrame("StatusBar", nil, button)
        bar:SetSize(1, 1)
        bar:SetPoint("CENTER")
        bar:Hide()
        button:SetDurationBar(bar, {})
        button.etBar = bar
    end)
    pcall(function()
        local mark = self:NewMark(button)
        mark:SetAllPoints()
        button.etMark = mark
    end)
    self.buttons[#self.buttons + 1] = button
    self:StyleButton(button)
end

-- The warning: one ticker for every frame ---------------------------------------------------------

local ticking = {}
local ticker

--- Whether this frame's warnings need the ticker: it shows, the warning is on with a border or a
--- sound, and its unit is there.
function Frame:NeedsTicker()
    if not (self.running and self.holder and self.holder:IsShown() and self:Mark("enabled")) then
        return false
    end
    if self:Mark("border") == "none" and self:Mark("sound") == "none" then
        return false
    end
    return UnitExists(self.kind.unit) and true or false
end

-- Whether aura data was secret at the last tick.
local wasSecret = false

local function tick()
    -- While aura data is secret the buttons can't be touched: nothing to do until it isn't. When
    -- it turns secret, one quiet try at hiding the warnings, so none is left up for an aura that
    -- may change meanwhile.
    if aurasSecret() then
        if not wasSecret then
            wasSecret = true
            for frame in pairs(ticking) do
                frame:LetGoMarks()
            end
        end
        return
    end
    wasSecret = false
    local sound
    for frame in pairs(ticking) do
        sound = frame:UpdateMarks() or sound
    end
    local kit = sound and SOUNDKIT and SOUNDKIT[Time.SOUNDS[sound] or ""]
    if kit then
        PlaySound(kit, "Master")
    end
end
Frame.Tick = tick

--- Starts or stops this frame's part of the shared ticker (and the ticker with the last one).
function Frame:UpdateTicker()
    local wanted = self:NeedsTicker()
    ticking[self] = wanted or nil
    if not wanted then
        self:HideMarks()
    end
    if next(ticking) and not ticker then
        ticker = C_Timer.NewTicker(TICK, tick)
    elseif not next(ticking) and ticker then
        ticker:Cancel()
        ticker = nil
    end
end

--- Whether the shared ticker runs (for the tests).
function Frame.Ticking()
    return ticker ~= nil
end

-- The overlay of a button we may touch now (none while the button is off-limits).
local function markOf(button)
    local mark = button.etMark
    if not mark or locked(button) or forbidden(mark) then
        return nil
    end
    return mark
end

function Frame:HideMarks()
    for _, button in ipairs(self.buttons) do
        local mark = markOf(button)
        if mark then
            mark:SetAlpha(0)
            button.etMarked = nil
        end
    end
end

--- Tries once, quietly, to hide every warning as aura data turns secret (the game may already
--- refuse it; then they stay as they were until it's plain again).
function Frame:LetGoMarks()
    for _, button in ipairs(self.buttons) do
        local mark = button.etMark
        if mark and not forbidden(button) and not forbidden(mark) then
            pcall(mark.SetAlpha, mark, 0)
        end
        button.etMarked = nil
    end
end

--- One update of the warnings: each button's duration through its threshold's curve, onto the
--- overlay's alpha. Only while aura data is plain (out of combat in Forever): when it's secret the
--- buttons deny us, so none is touched. Returns the sound to play when an aura just crossed its
--- mark.
---@return string?
function Frame:UpdateMarks()
    -- The options once per update, not per button: it runs ten times a second.
    if aurasSecret() then
        return nil
    end
    local sound = self:Mark("sound")
    local enabled, frameSeconds = self:Mark("enabled"), self:Mark("seconds")
    local play
    for _, button in ipairs(self.buttons) do
        local mark = markOf(button)
        if mark then
            local duration = self:ReadDuration(button) or button.etDuration
            button.etDuration = duration
            local seconds = enabled and (self.groupSeconds[button.etGroup] or frameSeconds) or nil
            local curve = seconds
                and self:Cached("mark:" .. tostring(seconds), function()
                    return Time.MarkCurve(seconds)
                end)
            local value = Time.MarkValue(duration, curve)
            if value == nil then
                mark:SetAlpha(0)
                button.etMarked = nil
            elseif Time.IsSecret(value) then
                -- Secret (combat): the game shows it or not; we can't know which, so no sound.
                mark:SetAlpha(value)
            else
                mark:SetAlpha(value)
                local marked = value > 0.5
                if marked and not button.etMarked and sound ~= "none" then
                    play = sound
                end
                button.etMarked = marked
            end
        end
    end
    return play
end

-- Container ---------------------------------------------------------------------------------------

function Frame:GroupOptions(group, layoutIndex, key)
    local layout = self:GroupLayout()
    layout.layoutIndex = layoutIndex
    return {
        maxFrameCount = group.max,
        candidateFilters = group.candidate,
        sortMethod = sortMethod(self:Show("sort")),
        sortDirection = sortDirection(self:Show("sortReverse") == true),
        initializeFrame = function(button)
            self:InitializeButton(button, key)
        end,
        layout = layout,
    }
end

--- Creates the holder (once).
function Frame:CreateHolder()
    if self.holder then
        return
    end
    self.holder = CreateFrame("Frame", self.kind.frameName, UIParent)
    self.holder:SetFrameStrata("MEDIUM")
    self.holder:SetClampedToScreen(true)
    self.holder:Hide()
end

--- Creates the container with its groups (once). False when the client has none.
---@return boolean
function Frame:CreateContainer()
    if self.container then
        return true
    end
    if self.noContainer then
        return false
    end
    if C_AddOns and C_AddOns.LoadAddOn and not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then
        pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer")
    end
    local ok, container = pcall(CreateFrame, "AuraContainer", nil, self.holder, "CustomAuraContainerTemplate")
    if not ok or not container or not container.AddAuraGroup then
        self.noContainer = true
        return false
    end
    self.container = container
    container:SetUnit(self.kind.unit)
    self:ApplyFilters()
    return true
end

--- Filters, order and counts of the groups from the options. A group the list needs and the
--- container doesn't have yet is added (groups can't be taken out: one no longer needed is
--- switched off). If the container refuses it (combat), it's tried again once out of combat.
function Frame:ApplyFilters()
    local container = self.container
    if not container then
        return
    end
    local groups = Filters.Groups(self:FilterOptions())
    local method, direction = sortMethod(self:Show("sort")), sortDirection(self:Show("sortReverse") == true)
    self.filtersLater = nil
    local known = {}
    for _, key in ipairs(self.groupKeys) do
        known[key] = true
    end
    for index, key in ipairs(groups.order) do
        local group = groups[key]
        self.groupSeconds[key] = group.seconds
        if not known[key] then
            if pcall(container.AddAuraGroup, container, key, group.filter, self:GroupOptions(group, index, key)) then
                self.groupKeys[#self.groupKeys + 1] = key
                known[key] = true
            else
                self.filtersLater = true
            end
        end
    end
    for _, key in ipairs(self.groupKeys) do
        local group = groups[key]
        if group then
            container:SetAuraGroupFilterString(key, group.filter)
            container:SetAuraGroupCandidateFilters(key, group.candidate)
            container:SetAuraGroupMaxFrameCount(key, group.max)
            container:SetAuraGroupSortMethod(key, method, direction)
            container:SetAuraGroupEnabled(key, group.enabled)
        else
            container:SetAuraGroupEnabled(key, false)
        end
    end
    self.groupOrder = groups.order
    self:LayoutGroups()
    if self.filtersLater then
        watchRetries()
    end
end

--- Each group's size and place in the order.
function Frame:LayoutGroups()
    local container = self.container
    if not container then
        return
    end
    local index = {}
    for i, key in ipairs(self.groupOrder or {}) do
        index[key] = i
    end
    local last = #(self.groupOrder or {})
    for _, key in ipairs(self.groupKeys) do
        local layout = self:GroupLayout()
        if not index[key] then
            last = last + 1
        end
        layout.layoutIndex = index[key] or last
        container:SetAuraGroupLayout(key, layout)
    end
end

--- Sizes, growth and the holder the Mover moves.
function Frame:ApplyLayout()
    local holder = self.holder
    if not holder then
        return
    end
    self.cache = {}
    -- Zoom on top of the Mover's own scale (the Mover multiplies the frame's scale).
    holder:SetScale(self:FrameOpt("scale"))
    local size, spacing = self:Look("size"), self:Look("spacing")
    local width = self:RowWidth()
    holder:SetSize(width, SAMPLE_ROWS * size + (SAMPLE_ROWS - 1) * spacing)
    local container = self.container
    if container then
        local point = self:Corner()
        container:ClearAllPoints()
        container:SetPoint(point, holder, point)
        local flow = AnchorUtil and AnchorUtil.FlowDirection
        if container.SetFlowLayoutAnchorPoint then
            container:SetFlowLayoutAnchorPoint(point)
        end
        if flow and container.SetFlowLayoutGrowthDirection then
            container:SetFlowLayoutGrowthDirection(
                self:Look("growth") == "left" and flow.Left or flow.Right,
                self:Look("wrap") == "up" and flow.Up or flow.Down
            )
        end
        if container.SetFlowLayoutMaximumLineSize then
            container:SetFlowLayoutMaximumLineSize(width)
        end
        self:LayoutGroups()
    end
    for _, button in ipairs(self.buttons) do
        self:StyleButton(button)
    end
    self:ShowSamples()
    self:UpdateTicker()
end

--- Shown while it runs, in combat only if the option says so; always while moving.
function Frame:UpdateVisibility()
    if not self.holder then
        return
    end
    local show = self.running and (self.moverOpen or not self:Show("inCombatOnly") or InCombatLockdown())
    self.holder:SetShown(show and true or false)
    self:UpdateTicker()
end

-- Samples: fake icons over the holder while the Mover is open, to see the size, the rows, the
-- number and the warning (on the first one).
local SAMPLE_TIME = 12

function Frame:SampleTime(sample, first)
    local seconds = self:MarkSeconds(nil)
    local shown = first and seconds and math.max(seconds - 1, 1) or SAMPLE_TIME
    local text = sample.time
    if not self:FrameOpt("durationText") then
        text:Hide()
        return
    end
    self:StyleTimeText(text, sample.icon, self:Look("size"))
    text:SetText(tostring(shown))
    local color = Time.ColorAt(self:ColorSteps(seconds), shown)
    text:SetTextColor(color[1], color[2], color[3], 1)
    text:Show()
    self:StyleMark(sample.mark, self:Look("size"))
    sample.mark:SetAlpha((first and seconds) and 1 or 0)
end

function Frame:ShowSamples()
    local holder = self.holder
    if not holder then
        return
    end
    local size, spacing, perRow = self:Look("size"), self:Look("spacing"), self:Look("perRow")
    local count = (self.running and self.moverOpen) and perRow * SAMPLE_ROWS or 0
    local point = self:Corner()
    local dx = self:Look("growth") == "left" and -1 or 1
    local dy = self:Look("wrap") == "up" and 1 or -1
    for i = 1, math.max(count, #self.samples) do
        local sample = self.samples[i]
        if i <= count then
            if not sample then
                sample = CreateFrame("Frame", nil, holder)
                sample.etBack = Shape.New(sample, "BACKGROUND", -8)
                sample.icon = sample:CreateTexture(nil, "ARTWORK")
                sample.icon:SetPoint("TOPLEFT", 1, -1)
                sample.icon:SetPoint("BOTTOMRIGHT", -1, 1)
                sample.icon:SetTexture(SAMPLE_ICONS[self.kind.key])
                sample.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                sample.time = sample:CreateFontString(nil, "OVERLAY")
                sample.mark = self:NewMark(sample)
                sample.mark:SetAllPoints()
                self.samples[i] = sample
            end
            local col, row = (i - 1) % perRow, math.floor((i - 1) / perRow)
            sample:SetSize(size, size)
            sample:ClearAllPoints()
            sample:SetPoint(point, holder, point, dx * col * (size + spacing), dy * row * (size + spacing))
            sample:SetAlpha(0.6)
            paintBack(sample)
            self:SampleTime(sample, i == 1)
            sample:Show()
        elseif sample then
            sample:Hide()
        end
    end
end

-- Running ------------------------------------------------------------------------------------------

--- Starts the frame: Mover, container, filters and layout. False when the client has no
--- container.
---@return boolean
function Frame:Start()
    self:CreateHolder()
    self.running = true
    E.Mover.Register({
        key = self:MoverKey(),
        owner = addonName,
        label = self.kind.frameLabel,
        frame = self.holder,
        point = "CENTER",
        x = 0,
        y = self.kind.y,
        openOptions = function()
            E:OpenOptions(addonName)
        end,
    })
    self.list:ResumeSearches()
    local ok = self:CreateContainer()
    if ok then
        self.container:SetEnabled(true)
        self:ApplyFilters()
        self.container:UpdateAllAuras()
    end
    self:ApplyLayout()
    self:UpdateVisibility()
    return ok
end

--- Stops the frame: out of the Mover, the container off, hidden.
function Frame:Stop()
    if not self.running then
        return
    end
    self.running = false
    E.Mover.Unregister(self:MoverKey())
    if self.container then
        self.container:SetEnabled(false)
    end
    self:ShowSamples()
    self:UpdateVisibility()
end

--- The unit changed (a new target): the container follows the token, not the unit.
function Frame:Refresh()
    if self.running and self.container then
        self.container:UpdateAllAuras()
    end
    self:UpdateTicker()
end
