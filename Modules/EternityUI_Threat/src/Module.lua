-- EternityUI_Threat: the player's threat on enemies, on their nameplates (Plates) and for the
-- target in a display of its own (placed with the Mover or on the target frame). Threat
-- events redraw at once; a light timer catches what they miss (a percent creeping up).
-- Disabling the module hides everything; nothing of Blizzard's or Plater's is touched.

---@type string, EternityUIThreatNamespace
local addonName, ns = ...
local E = EternityUI
local L, Threat, Marker, Plates = ns.L, ns.Threat, ns.Marker, ns.Plates
local Secret, Theme = E.Secret, E.Theme

local KEY = addonName .. ".target"
local INTERVAL = 0.25
local MAX_PLATES = 40

---@class EternityUIThreatModule: EternityUIModuleDefinition
---@field running boolean?
---@field target table? the target display: holder frame, marker and bar
---@field ticker table?
---@field previewing boolean?
---@field tank boolean?
local Module = { schema = ns.OptionsSchema, Threat = Threat, Marker = Marker, Plates = Plates }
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

-- A nameplate marker's look for its anchor (Plater's or Blizzard's health bar).
local function plateLook(anchor, plater)
    local highlight = opt("plates.highlight")
    if highlight == "overlay" and plater and opt("plates.platerColors") and Plates.PlaterColorsHealth() then
        highlight = "none"
    end
    return {
        anchor = anchor,
        text = {
            show = opt("plates.showText"),
            size = opt("plates.size"),
            font = opt("plates.font"),
            outline = opt("plates.outline"),
            point = opt("plates.point"),
            relativePoint = opt("plates.relativePoint"),
            x = opt("plates.x"),
            y = opt("plates.y"),
        },
        icon = { show = opt("plates.showIcon"), size = opt("plates.iconSize"), side = opt("plates.iconSide") },
        highlight = highlight,
        border = opt("plates.borderSize"),
        overlay = opt("plates.overlayOpacity") / 100,
    }
end
Module.PlateLook = plateLook

local function paint(marker, colors, quiet)
    Marker.Paint(marker, colors, quiet, Theme.RGBA(opt("colors.text")), opt("colors.textByThreat"))
end

--- Redraws one nameplate's marker.
---@param marker table
function Module:UpdatePlate(marker)
    Plates.Update(marker, self.tank, opt("general.solo"))
end

--- Adds the marker of a nameplate unit and draws it.
---@param unit string
function Module:AddPlate(unit)
    if not opt("plates.enabled") then
        return
    end
    local marker = Plates.Attach(unit, plateLook)
    if marker then
        paint(marker, palette(self.tank))
        self:UpdatePlate(marker)
    end
end

-- The target display ------------------------------------------------------------------------

local function createTarget(self)
    local holder = CreateFrame("Frame", "EternityUIThreatTarget", UIParent)
    holder:SetFrameStrata("MEDIUM")
    holder:SetSize(120, 6)
    local bar = CreateFrame("StatusBar", nil, holder)
    bar:SetAllPoints(holder)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetMinMaxValues(0, 100)
    bar:SetValue(0)
    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints(bar)
    bar.bg:SetColorTexture(0, 0, 0, 0.5)
    holder:Hide()
    self.target = { holder = holder, bar = bar, marker = Marker.New(holder) }
end

-- The frame the display goes on with "On the target frame": Eternity's target frame while its
-- module runs, else Blizzard's.
local function targetFrame()
    local unitFrames = E:GetModule("EternityUI_UnitFrames")
    local eternity = _G.EternityUIUnitFrames_targetButton
    if unitFrames and unitFrames.active and eternity then
        return eternity
    end
    return _G.TargetFrame
end

--- Places the target display: with the Mover, or on the target frame.
function Module:PlaceTarget()
    local holder = self.target.holder
    if opt("target.anchor") == "unitframe" then
        E.Mover.Unregister(KEY)
        local frame = targetFrame()
        if frame then
            holder:ClearAllPoints()
            holder:SetPoint(opt("target.point"), frame, opt("target.relativePoint"), opt("target.x"), opt("target.y"))
            return
        end
    end
    E.Mover.Register({
        key = KEY,
        owner = addonName,
        label = L.MOVER,
        frame = holder,
        point = "CENTER",
        x = 0,
        y = -160,
    })
end

--- Lays out the target display.
function Module:StyleTarget()
    local t = self.target
    local showBar = opt("target.showBar")
    t.holder:SetSize(showBar and opt("target.barWidth") or 40, showBar and opt("target.barHeight") or 2)
    t.bar:SetShown(showBar and true or false)
    Marker.Layout(t.marker, {
        anchor = t.holder,
        text = {
            show = opt("target.showText"),
            size = opt("target.size"),
            font = opt("target.font"),
            outline = opt("target.outline"),
            point = "BOTTOM",
            relativePoint = "TOP",
            x = 0,
            y = 2,
        },
        icon = { show = opt("target.showIcon"), size = opt("target.iconSize"), side = "left" },
        highlight = "none",
    })
    paint(t.marker, palette(self.tank))
    self:PlaceTarget()
end

--- Redraws the target display.
function Module:UpdateTarget()
    local t = self.target
    if not t then
        return
    end
    if self.previewing then
        t.holder:Show()
        Marker.Set(t.marker, 1, 85)
        t.bar:SetValue(85)
        local c = t.marker.colors[1]
        t.bar:SetStatusBarColor(c[1], c[2], c[3], 1)
        return
    end
    local unit = "target"
    if not opt("target.enabled") or not Threat.Allowed(opt("general.solo")) or not Threat.IsEnemy(unit) then
        t.holder:Hide()
        return
    end
    local found, status, percent = Threat.Read(unit, self.tank)
    if not found then
        t.holder:Hide()
        return
    end
    Marker.Set(t.marker, status, percent)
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
    if opt("plates.enabled") then
        Plates.Each(function(marker)
            Plates.Style(marker, plateLook)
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
        createTarget(self)
    end
    E.Events.On("NAME_PLATE_UNIT_ADDED", self, function(_, unit)
        self:AddPlate(unit)
    end)
    E.Events.On("NAME_PLATE_UNIT_REMOVED", self, function(_, unit)
        Plates.Detach(unit)
    end)
    for _, event in ipairs({ "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE" }) do
        E.Events.On(event, self, function(_, unit)
            onThreat(self, unit)
        end)
    end
    E.Events.On("PLAYER_TARGET_CHANGED", self, function()
        self:UpdateTarget()
    end)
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
            if elapsed >= INTERVAL then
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
