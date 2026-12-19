-- EternityUI_Nameplates (Nameplates): the player's threat on enemies, on their nameplates (Plates) and for the
-- target in a display of its own (placed with the Mover or on the target frame). Threat
-- events redraw at once; a light timer catches what they miss (a percent creeping up).
-- Disabling the module hides everything; nothing of Blizzard's or Plater's is touched.

---@type string, EternityUINameplatesNamespace
local addonName, ns = ...
local E = EternityUI
local L, Threat, Marker, Plates = ns.L, ns.Threat, ns.Marker, ns.Plates
local Secret, Theme = E.Secret, E.Theme

local KEY = addonName .. ".target"
local INTERVAL = 0.25
local MAX_PLATES = 40

---@class EternityUINameplatesModule: EternityUIModuleDefinition
---@field running boolean?
---@field target table? the target display: holder frame, marker and bar
---@field ticker table?
---@field previewing boolean?
---@field tank boolean?
-- The stored paths of a group's options ("plates.enabled"...), in order.
local function pathsOf(id)
    local paths = {}
    for _, group in ipairs(ns.OptionsSchema.groups) do
        if group.id == id then
            for _, option in ipairs(group.options) do
                paths[#paths + 1] = id .. "." .. option.id
            end
        end
    end
    return paths
end

local Module = {
    schema = ns.OptionsSchema,
    -- Two tabs, each with the preview (Preview.lua): Threat, with the threat options in one list
    -- (general and nameplates together, the target display and the colors), and Enemy's target.
    tabs = {
        {
            key = "threat",
            text = L.TAB_THREAT,
            views = {
                {
                    id = "threat",
                    text = L.TAB_THREAT,
                    sections = {
                        { group = "general", paths = pathsOf("plates") },
                        { group = "target" },
                        { group = "colors" },
                    },
                },
            },
            preview = ns.Preview.Build,
        },
        {
            key = "who",
            text = L.TAB_WHO,
            views = { { id = "who", text = L.TAB_WHO, sections = { { group = "who" } } } },
            preview = ns.Preview.Build,
        },
    },
    Threat = Threat,
    Marker = Marker,
    Plates = Plates,
    Who = ns.Who,
    Preview = ns.Preview,
    Probe = ns.Probe,
}
ns.Module = Module

local function opt(path)
    return E.store:Get(addonName, path)
end

-- Colors by status (0-3) for the role, and which statuses show nothing.
local function palette(tank)
    local slots = Threat.Palette(tank)
    local colors, quiet = {}, {}
    local showGood = opt("general.showGood")
    local hideGood = showGood == "never" or (showGood == "tank" and not tank)
    for status = 0, 3 do
        local slot = slots[status]
        colors[status] = Theme.RGBA(opt("colors." .. slot))
        quiet[status] = hideGood and slot == "good" or nil
    end
    return colors, quiet
end
Module.Palette = palette

-- A nameplate marker's look for its anchor (Plater's or Blizzard's health bar). platerColors
-- says whether Plater colors its health bars by threat (asked of Plater when nil).
local function plateLook(anchor, plater, platerColors)
    local highlight = opt("plates.highlight")
    if platerColors == nil then
        platerColors = Plates.PlaterColorsHealth()
    end
    if highlight == "overlay" and plater and opt("plates.platerColors") and platerColors then
        highlight = "none"
    end
    return {
        anchor = anchor,
        text = {
            show = opt("plates.showText"),
            number = opt("general.number"),
            showGap = opt("general.showGap"),
            size = opt("plates.size"),
            font = opt("plates.font"),
            outline = opt("plates.outline"),
            position = opt("plates.position"),
            gap = opt("plates.gap"),
            y = opt("plates.y"),
        },
        icon = { show = opt("plates.showIcon"), size = opt("plates.iconSize"), side = opt("plates.iconSide") },
        highlight = highlight,
        border = opt("plates.borderSize"),
        overlay = opt("plates.overlayOpacity") / 100,
    }
end
Module.PlateLook = plateLook

-- The look of an enemy's target name on anchor, nil while it's off.
local function whoLook(anchor)
    if not opt("who.enabled") then
        return nil
    end
    return {
        anchor = anchor,
        size = opt("who.size"),
        font = opt("who.font"),
        outline = opt("who.outline"),
        position = opt("who.position"),
        gap = opt("who.gap"),
        y = opt("who.y"),
        classColors = opt("who.classColors"),
        colors = {
            you = Theme.RGBA(opt("who.you")),
            ally = Theme.RGBA(opt("who.ally")),
            enemy = Theme.RGBA(opt("who.enemy")),
            npc = Theme.RGBA(opt("who.npc")),
        },
    }
end
Module.WhoLook = whoLook

local function paint(marker, colors, quiet)
    Marker.Paint(marker, colors, quiet, Theme.RGBA(opt("colors.text")), opt("colors.textByThreat"))
end
Module.Paint = paint

--- Redraws one nameplate's marker.
---@param marker table
function Module:UpdatePlate(marker)
    if opt("plates.enabled") then
        Plates.Update(marker, self.tank, opt("general.solo"))
    else
        -- Only the enemy's target name.
        Marker.Clear(marker)
        ns.Who.Update(marker.who, marker.unit)
    end
end

-- True if nameplates get anything: the threat or the enemy's target name.
local function platesUsed()
    return opt("plates.enabled") or opt("who.enabled")
end

--- Adds the marker of a nameplate unit and draws it.
---@param unit string
function Module:AddPlate(unit)
    if not platesUsed() then
        return
    end
    local marker = Plates.Attach(unit, plateLook, whoLook)
    if marker then
        paint(marker, palette(self.tank))
        self:UpdatePlate(marker)
    end
end

-- The target display ------------------------------------------------------------------------

--- A target display: a holder (the threat bar) with a marker for the percent and the icon.
--- name is the global name (nil for the options' preview).
---@param name string?
---@param parent table
---@return table
function Module.NewDisplay(name, parent)
    local holder = CreateFrame("Frame", name, parent)
    holder:SetSize(120, 6)
    local bar = CreateFrame("StatusBar", nil, holder)
    bar:SetAllPoints(holder)
    bar:SetStatusBarTexture(Theme.MEDIA .. "fill-0.tga")
    bar:SetMinMaxValues(0, 100)
    bar:SetValue(0)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(bar)
    bg:SetColorTexture(0, 0, 0, 0.5)
    holder:Hide()
    return { holder = holder, bar = bar, marker = Marker.New(holder) }
end

--- Lays out a target display with the options and the role's colors.
---@param t table
---@param tank boolean
function Module.StyleDisplay(t, tank)
    local showBar = opt("target.showBar")
    t.holder:SetSize(showBar and opt("target.barWidth") or 40, showBar and opt("target.barHeight") or 2)
    t.bar:SetShown(showBar and true or false)
    Marker.Layout(t.marker, {
        anchor = t.holder,
        text = {
            show = opt("target.showText"),
            number = opt("general.number"),
            showGap = opt("general.showGap"),
            size = opt("target.size"),
            font = opt("target.font"),
            outline = opt("target.outline"),
            position = "top",
            gap = 2,
        },
        icon = { show = opt("target.showIcon"), size = opt("target.iconSize"), side = "left" },
        highlight = "none",
    })
    paint(t.marker, palette(tank))
end

--- Shows status and percent (either possibly secret) on a target display.
---@param t table
---@param status any
---@param percent any
---@param value any
function Module.ShowDisplay(t, status, percent, value, gap, lead)
    Marker.Set(t.marker, status, percent, value, gap, lead)
    -- The quiet "all well" status hides the marker; the display goes with it.
    if not t.marker.frame:IsShown() then
        t.holder:Hide()
        return
    end
    t.bar:SetValue(percent)
    local c = Secret.Is(status) and Theme.RGBA(opt("colors.text")) or t.marker.colors[status]
    t.bar:SetStatusBarColor(c[1], c[2], c[3], 1)
    t.holder:Show()
end

--- Puts a target display on a health bar where "Where the display goes" and its distance say.
---@param t table
---@param healthBar table
function Module.PinDisplay(t, healthBar)
    t.holder:ClearAllPoints()
    local point, relativePoint, x, y = Marker.Position(opt("target.position"), opt("target.gap"), opt("target.y"))
    t.holder:SetPoint(point, healthBar, relativePoint, x, y)
end

--- The target's health bar the display goes on: that of Eternity's target frame while its module
--- runs, else that of Blizzard's (the frame itself if its bar can't be found).
---@return table?
function Module.TargetHealthBar()
    local unitFrames = E:GetModule("EternityUI_UnitFrames")
    local eternity = _G.EternityUIUnitFrames_targetButton
    if unitFrames and unitFrames.active and eternity then
        return type(eternity.health) == "table" and eternity.health or eternity
    end
    local blizzard = _G.TargetFrame
    if not blizzard then
        return nil
    end
    if type(blizzard.healthbar) == "table" then
        return blizzard.healthbar
    end
    local content = blizzard.TargetFrameContent
    local main = content and content.TargetFrameContentMain
    local container = main and main.HealthBarsContainer
    return container and container.HealthBar or blizzard
end

--- Places the target display: with the Mover, or on the target's health bar.
function Module:PlaceTarget()
    if opt("target.anchor") == "unitframe" then
        local healthBar = Module.TargetHealthBar()
        if healthBar then
            E.Mover.Unregister(KEY)
            Module.PinDisplay(self.target, healthBar)
            return
        end
    end
    E.Mover.Register({
        key = KEY,
        owner = addonName,
        label = L.MOVER,
        frame = self.target.holder,
        point = "CENTER",
        x = 0,
        y = -160,
    })
end

--- Lays out the target display.
function Module:StyleTarget()
    Module.StyleDisplay(self.target, self.tank)
    self:PlaceTarget()
end

--- Redraws the target display.
function Module:UpdateTarget()
    local t = self.target
    if not t then
        return
    end
    if self.previewing then
        Module.ShowDisplay(t, 1, 85, 12500, -2200)
        return
    end
    local unit = "target"
    if not opt("target.enabled") or not Threat.Allowed(opt("general.solo")) or not Threat.IsEnemy(unit) then
        t.holder:Hide()
        return
    end
    local found, status, percent, value, gap, lead = Threat.Read(unit, self.tank)
    if not found then
        t.holder:Hide()
        return
    end
    Module.ShowDisplay(t, status, percent, value, gap, lead)
end

-- Updates ------------------------------------------------------------------------------------

--- Redraws every marker and the target display.
function Module:UpdateAll()
    Plates.Each(function(marker)
        self:UpdatePlate(marker)
    end)
    self:UpdateTarget()
end

--- Lays out and repaints everything (options, theme or role changed).
function Module:Restyle()
    self.tank = Threat.IsTank(opt("general.role"))
    local colors, quiet = palette(self.tank)
    if platesUsed() then
        Plates.Each(function(marker)
            Plates.Style(marker, plateLook, whoLook)
            paint(marker, colors, quiet)
        end)
        -- Plates already on screen when the module starts or the option turns on.
        for i = 1, MAX_PLATES do
            local unit = "nameplate" .. i
            if not Plates.byUnit[unit] and UnitExists(unit) then
                self:AddPlate(unit)
            end
        end
    else
        Plates.ClearAll()
    end
    self:StyleTarget()
    self:UpdateAll()
end

local function onThreat(self, unit)
    -- The player's own threat situation changed: every mob may show it.
    if unit == "player" then
        self:UpdateAll()
        return
    end
    if unit == "target" then
        self:UpdateTarget()
        return
    end
    local marker = unit and Plates.byUnit[unit]
    if marker then
        self:UpdatePlate(marker)
    elseif unit == nil then
        self:UpdateAll()
    end
end

function Module:OnEnable()
    self.running = true
    if not self.target then
        self.target = Module.NewDisplay("EternityUINameplatesTarget", UIParent)
        self.target.holder:SetFrameStrata("MEDIUM")
    end
    E.Events.On("NAME_PLATE_UNIT_ADDED", self, function(_, unit)
        self:AddPlate(unit)
    end)
    E.Events.On("NAME_PLATE_UNIT_REMOVED", self, function(_, unit)
        Plates.Detach(unit)
    end)
    -- An enemy that changes target: its target name.
    E.Events.On("UNIT_TARGET", self, function(_, unit)
        Plates.ForgetAliases()
        local marker = unit and Plates.byUnit[unit]
        if marker then
            ns.Who.Update(marker.who, unit)
        end
    end)
    for _, event in ipairs({ "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE" }) do
        E.Events.On(event, self, function(_, unit)
            ns.Probe.Note(event, unit)
            onThreat(self, unit)
        end)
    end
    -- Eternity's target frame can start after this module: place the display again as targets
    -- change and once the world is in.
    for _, event in ipairs({ "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "PLAYER_ENTERING_WORLD" }) do
        E.Events.On(event, self, function()
            Plates.ForgetAliases()
            if opt("target.anchor") == "unitframe" then
                self:PlaceTarget()
            end
            self:UpdateTarget()
        end)
    end
    -- The role can change with the group, a specialization, or a stance or form out of combat.
    for _, event in ipairs({
        "GROUP_ROSTER_UPDATE",
        "PLAYER_ROLES_ASSIGNED",
        "PLAYER_SPECIALIZATION_CHANGED",
        "UPDATE_SHAPESHIFT_FORM",
        "PLAYER_REGEN_DISABLED",
        "PLAYER_REGEN_ENABLED",
    }) do
        E.Events.On(event, self, function()
            if event == "PLAYER_REGEN_ENABLED" and ns.Probe.on then
                ns.Probe.Summary()
            end
            local tank = self.tank
            self.tank = Threat.IsTank(opt("general.role"))
            if tank ~= self.tank then
                self:Restyle()
            else
                self:UpdateAll()
            end
        end)
    end
    E.Events.Listen(E.Mover.TOGGLED, self, function(_, open)
        self.previewing = open
        self:UpdateTarget()
    end)
    E.Events.Listen(E.Theme.CHANGED, self, function()
        self:Restyle()
    end)
    if not self.ticker then
        local ticker = CreateFrame("Frame")
        local elapsed = 0
        ticker:SetScript("OnUpdate", function(_, delta)
            elapsed = elapsed + delta
            if elapsed >= (opt("general.interval") or INTERVAL) then
                elapsed = 0
                -- Out of combat the threat events are enough.
                if self.running and (InCombatLockdown() or self.previewing) then
                    self:UpdateAll()
                end
            end
        end)
        self.ticker = ticker
    end
    self.ticker:Show()
    self.previewing = E.MoverSession ~= nil and E.MoverSession.active or false
    self:Restyle()
end

function Module:OnDisable()
    self.running = false
    if self.ticker then
        self.ticker:Hide()
    end
    Plates.ClearAll()
    if self.target then
        self.target.holder:Hide()
    end
end

function Module:OnConfigChanged()
    if self.running then
        self:Restyle()
    end
end

E:RegisterModule(addonName, Module)
