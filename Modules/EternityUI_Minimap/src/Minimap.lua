-- EternityUI_Minimap: the minimap with the Eternity look.
--   * Shape (round, rounded square or square), border, shadow, glow, opacity, scale and,
--     in Forever (no Edit Mode for the minimap), position.
--   * Its own information (zone, time and coordinates) inside or outside the map.
--   * Each Blizzard element (header, calendar, clock, tracking...) can be hidden.
--   * Collector: the buttons addons place around the minimap (LibDBIcon and any other named
--     button that is a child of Minimap or MinimapBackdrop) move to a panel opened from our own
--     button on the edge. Other addons' map pins stay where they are.
-- No taint: it replaces no Blizzard method and touches no protected frame. Hidden elements are
-- moved to a hidden frame (so it doesn't matter if Blizzard calls Show on them) and go back to their parent.
-- When disabled everything goes back to how it was, without /reload. Hooks can't be removed: they're
-- installed once and do nothing while `running` is false.

---The module's private table.
---@class EternityUIMinimapNamespace
---@field OptionsSchema table schema generated from options.json (src/Generated/Options.lua)

---@type string, EternityUIMinimapNamespace
local addonName, ns = ...
local E = EternityUI
local Shape, Theme, Widgets = E.Shape, E.Theme, E.Widgets

local strings = {
    enUS = {
        COLLECTOR = "Addon buttons",
        EMPTY = "No addon buttons",
        HINT_CLICK = "Click: open · Right-click: options · Drag: move",
        HINT_HOVER = "Right-click: options · Drag: move",
        MOVER = "Minimap",
        TAB_BUTTONS = "Buttons",
        TAB_BUTTONS_HINT = "The addon buttons the panel has found."
            .. " Switch one off to leave it on the minimap, where its addon puts it; switch it on to bring it back to the panel.",
        LIST_EMPTY = "No addon buttons found yet.",
        BY_FILTER = 'left out by "Leave on the minimap"',
        NOT_LOADED = "not found now",
    },
    esES = {
        COLLECTOR = "Botones de addons",
        EMPTY = "No hay botones de addons",
        HINT_CLICK = "Clic: abrir · Clic derecho: opciones · Arrastrar: mover",
        HINT_HOVER = "Clic derecho: opciones · Arrastrar: mover",
        MOVER = "Minimapa",
        TAB_BUTTONS = "Botones",
        TAB_BUTTONS_HINT = "Los botones de addons que ha encontrado el panel."
            .. " Desactiva uno para dejarlo en el minimapa, donde lo pone su addon; actívalo para devolverlo al panel.",
        LIST_EMPTY = "Aún no se ha encontrado ningún botón de addon.",
        BY_FILTER = "fuera por «Dejar en el minimapa»",
        NOT_LOADED = "no está ahora",
    },
}
local L = E.NewLocale(strings.enUS, strings.esES)

local WHITE = "Interface\\Buttons\\WHITE8X8"
-- Round mask in Retail (in Forever MinimapCluster:UpdateMinimapConfig sets it). Blizzard's
-- can't be requested by path ("Textures\\MinimapMask" leaves the map undrawn, seen
-- in Retail 12.1.5 on 2026-10-30): Eternity's circle is used instead.
local ROUND_MASK = Theme.MEDIA .. "circle.tga"
-- Mask and background (border) of each shape. The round one uses Blizzard's mask (ROUND_MASK in Retail).
local SHAPES = {
    round = { back = Theme.MEDIA .. "circle.tga" },
    rounded = { mask = Theme.MEDIA .. "rounded.tga", back = Theme.MEDIA .. "rounded.tga" },
    square = { mask = WHITE },
}
-- Radius of the glow.tga circle relative to half the texture (44 of 64 texels).
local GLOW_RATIO = 64 / 44
-- Blizzard's zone colors (Minimap_Update).
local ZONE_COLORS = {
    sanctuary = { 0.41, 0.8, 0.94 },
    arena = { 1, 0.1, 0.1 },
    combat = { 1, 0.1, 0.1 },
    hostile = { 1, 0.1, 0.1 },
    friendly = { 0.1, 1, 0.1 },
    contested = { 1, 0.7, 0 },
}
local TEXT_SIZES = { caption = 11, small = 12, body = 14, heading = 15 }
local GAP, PAD, MARGIN = 4, 8, 12
local INFO_ITEMS = { "zone", "clock", "coords" }
local INFO_SLOTS = { "above", "top", "bottom", "below" }

-- Reading another frame's children, safely. Other addons replace GetChildren on Minimap (Zygor
-- hides its waypoints behind a Lua wrapper), and a frame with thousands of children (Zygor's route
-- dots) overflows the Lua stack when the client returns them all at once. So the method comes
-- from the frame's metatable (not the replaced one), it's only called when the child count fits,
-- and any error gives nil instead of breaking the caller.
local childLimit = { max = 2000 }

local function originalMethod(frame, method)
    local mt = getmetatable(frame)
    local index = type(mt) == "table" and rawget(mt, "__index")
    local fn = type(index) == "table" and rawget(index, method)
    if type(fn) == "function" then
        return fn
    end
    fn = frame[method]
    return type(fn) == "function" and fn or nil
end

local function packChildren(getChildren, frame)
    return { getChildren(frame) }
end

--- The children of `frame` as a list, or nil if they can't be read (errors, too many of them).
local function readChildren(frame)
    local ok, getNum, getChildren = pcall(function()
        return originalMethod(frame, "GetNumChildren"), originalMethod(frame, "GetChildren")
    end)
    if not ok or not getChildren then
        return nil
    end
    if getNum then
        local okNum, count = pcall(getNum, frame)
        if not okNum or type(count) ~= "number" or (issecretvalue and issecretvalue(count)) then
            return nil
        end
        if count > childLimit.max then
            return nil
        end
    end
    local okList, list = pcall(packChildren, getChildren, frame)
    if okList and type(list) == "table" then
        return list
    end
    return nil
end

-- Blizzard elements that can be hidden: option → frames (those that exist on this client).
local function cluster()
    return _G.MinimapCluster
end
-- Forever's day and night cycle (the sun and moon on the map's ring) has no name: it's the frame
-- in MinimapContainer that holds the "UI-HUD-Minimap-Frame-Cycle" texture (Blizzard_Minimap,
-- Camelot/Diel.lua). Searched once, two levels down.
local CYCLE_ATLAS = "UI-HUD-Minimap-Frame-Cycle"
local dayNightFrame

local function hasCycleAtlas(frame, depth)
    for _, region in ipairs({ frame:GetRegions() }) do
        if region.GetAtlas and region:GetAtlas() == CYCLE_ATLAS then
            return true
        end
    end
    if depth > 0 then
        for _, child in ipairs(readChildren(frame) or {}) do
            if hasCycleAtlas(child, depth - 1) then
                return true
            end
        end
    end
    return false
end

local function findDayNight()
    if dayNightFrame then
        return dayNightFrame
    end
    local c = _G.MinimapCluster
    local container = c and c.MinimapContainer
    if not container then
        return nil
    end
    for _, child in ipairs(readChildren(container) or {}) do
        if child ~= Minimap and hasCycleAtlas(child, 1) then
            dayNightFrame = child
            return child
        end
    end
    return nil
end

local BLIZZARD = {
    dayNight = function()
        return findDayNight()
    end,
    zoneText = function()
        -- BorderTop: the header background in Retail.
        local c = cluster()
        if c then
            return c.ZoneTextButton, c.BorderTop
        end
    end,
    calendar = function()
        return _G.GameTimeFrame
    end,
    clock = function()
        return _G.TimeManagerClockButton
    end,
    tracking = function()
        return cluster() and cluster().Tracking
    end,
    mail = function()
        return cluster() and cluster().IndicatorFrame
    end,
    compartment = function()
        return _G.AddonCompartmentFrame
    end,
    zoom = function()
        return Minimap.ZoomIn, Minimap.ZoomOut
    end,
    difficulty = function()
        return cluster() and cluster().InstanceDifficulty
    end,
    coords = function()
        return Minimap:GetParent().PlayerCoords
    end,
    expansion = function()
        return _G.ExpansionLandingPageMinimapButton
    end,
}

-- Collector: named frames inside the minimap that belong to Blizzard.
local BLIZZARD_NAMES = {
    MinimapBackdrop = true,
    ExpansionLandingPageMinimapButton = true,
    GameTimeFrame = true,
    AddonCompartmentFrame = true,
    TimeManagerClockButton = true,
    MiniMapMailFrame = true,
    MiniMapTracking = true,
    MinimapZoomIn = true,
    MinimapZoomOut = true,
    QueueStatusButton = true,
    GarrisonLandingPageMinimapButton = true,
}
-- Other addons' map pins: they must stay on the map.
local PIN_PATTERNS = { "^HereBeDragons", "^HandyNotes", "^GatherMate", "^TomTom", "^Questie", "^ZGVMarker", "Pin%d*$" }
local MIN_BUTTON, MAX_BUTTON = 14, 48
local CLOSE_DELAY = 1

---@class EternityMinimapCapture
---@field parent table
---@field points table[]
---@field scale number
---@field alpha number
---@field strata string
---@field level integer
---@field onDragStart function?
---@field onDragStop function?

---@class EternityMinimapModule: EternityUIModuleDefinition
---@field running boolean?
---@field hooked boolean?
---@field hidden table<table, table> hidden Blizzard frame -> { parent, level }
---@field captured table<table, EternityMinimapCapture> addon button -> its original state
---@field buttonHooks table<table, boolean>
---@field original table? the minimap's original scale, alpha, points and wheel
---@field layingOut boolean?
---@field childLimit { max: integer } how many children a frame may have before the collector stops asking for them all at once
---@field found table<table, boolean> every addon button the collector has seen, collected or not
local Module = {
    schema = ns.OptionsSchema,
    childLimit = childLimit,
    captured = {},
    found = {},
    buttonHooks = {},
    placed = {}, -- Blizzard button -> { points, scale } while it sits on the edge
    raised = {}, -- Blizzard button -> { strata, level } while it's drawn above the map
    placeHooks = {},
}

local function opt(path)
    return E.store:Get(addonName, path)
end

local function secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local function hexToRGB(hex)
    local r, g, b = Theme.Color(hex)
    return r, g, b
end

-- Blizzard elements ------------------------------------------------------------------------------

function Module:HideFrame(frame)
    E.Hider.Hide(frame, addonName)
end

function Module:RestoreFrame(frame)
    E.Hider.Restore(frame, addonName)
end

--- Hides or restores each element according to the options (all visible if the module isn't running).
--- Blizzard's coordinates also hide while ours are shown: both sit inside the map and would overlap.
function Module:ApplyBlizzard()
    for key, frames in pairs(BLIZZARD) do
        local show = not self.running or opt("blizzard." .. key)
        if key == "coords" and self.running and opt("info.coords") then
            show = false
        end
        for _, frame in ipairs({ frames() }) do
            if show then
                self:RestoreFrame(frame)
            else
                self:HideFrame(frame)
            end
        end
    end
end

-- Shape, border and effects ---------------------------------------------------------------------

local function shapeName()
    return Module.running and opt("map.shape") or "round"
end

--- Shape for LibDBIcon and others (GetMinimapShape protocol).
local function minimapShape()
    return shapeName() == "round" and "ROUND" or "SQUARE"
end

local function createDecor(self)
    -- Behind the map: child of Minimap's container, one level below.
    local container = Minimap:GetParent()
    local decor = CreateFrame("Frame", nil, container)
    decor:SetFrameStrata(Minimap:GetFrameStrata())
    decor:SetFrameLevel(math.max(Minimap:GetFrameLevel() - 1, 0))
    decor:SetAllPoints(Minimap)
    decor.border = decor:CreateTexture(nil, "BACKGROUND", nil, 0)
    decor.shadow = decor:CreateTexture(nil, "BACKGROUND", nil, -8)
    decor.glow = decor:CreateTexture(nil, "BACKGROUND", nil, -7)
    decor.glow:SetBlendMode("ADD")
    self.decor = decor
    return decor
end

-- Border color for the style: r, g, b and, for the theme one, the gradient's top color.
local function borderColors(style)
    if style == "accent" then
        return { Theme.Color("accent") }
    elseif style == "custom" then
        return { hexToRGB(opt("border.color")) }
    end
    return { Theme.Color("window") }, Theme.surface == "glass" and { Theme.Color("windowTop") } or nil
end

--- Draws a shape texture (circle or rounded square) or a flat color around the map.
local function placeShape(texture, file, inset)
    texture:ClearAllPoints()
    texture:SetPoint("TOPLEFT", Minimap, "TOPLEFT", -inset, inset)
    texture:SetPoint("BOTTOMRIGHT", Minimap, "BOTTOMRIGHT", inset, -inset)
    texture:SetTextureSliceMargins(0, 0, 0, 0)
    if file then
        texture:SetTexture(file)
    else
        texture:SetColorTexture(1, 1, 1, 1)
    end
end

--- Shadow or glow: a glow.tga halo on the round shape, a 9-slice shadow.tga on the others.
local function placeHalo(texture, shape, size)
    texture:ClearAllPoints()
    if shape == "round" then
        local extra = ((Minimap:GetWidth() / 2 + size) * GLOW_RATIO) - Minimap:GetWidth() / 2
        texture:SetTexture(Theme.MEDIA .. "glow.tga")
        texture:SetTextureSliceMargins(0, 0, 0, 0)
        texture:SetPoint("TOPLEFT", Minimap, "TOPLEFT", -extra, extra)
        texture:SetPoint("BOTTOMRIGHT", Minimap, "BOTTOMRIGHT", extra, -extra)
    else
        texture:SetTexture(Theme.MEDIA .. "shadow.tga")
        texture:SetTextureSliceMargins(32, 32, 32, 32)
        texture:SetTextureSliceMode(Enum.UITextureSliceMode.Stretched)
        texture:SetPoint("TOPLEFT", Minimap, "TOPLEFT", -size - 24, size + 24)
        texture:SetPoint("BOTTOMRIGHT", Minimap, "BOTTOMRIGHT", size + 24, -size - 24)
    end
end

--- The map mask and Blizzard's ring according to the shape.
function Module:ApplyShape()
    local shape = shapeName()
    local def = SHAPES[shape]
    self.applyingShape = true
    if def.mask then
        Minimap:SetMaskTexture(def.mask)
    elseif cluster() and cluster().UpdateMinimapConfig then
        -- Blizzard's round mask depends on rotateMinimap: let Blizzard set it.
        cluster():UpdateMinimapConfig()
    else
        Minimap:SetMaskTexture(ROUND_MASK)
    end
    self.applyingShape = false
    local blizzardRing = shape == "round" and (not self.running or opt("border.style") == "blizzard")
    for _, name in ipairs({ "MinimapCompassTexture", "MinimapCompassTextureUnderlay" }) do
        local ring = _G[name]
        if ring then
            ring:SetAlpha(blizzardRing and 1 or 0)
        end
    end
end

--- Border, shadow, glow and opacity.
function Module:ApplyLook()
    self:ApplyShape()
    local decor = self.decor or createDecor(self)
    decor:SetShown(self.running and true or false)
    if not self.running then
        return
    end
    local shape = opt("map.shape")
    local style = opt("border.style")
    local size = opt("border.size")
    if style == "blizzard" and shape ~= "round" then
        style = "theme"
    end
    local hasBorder = style ~= "none" and style ~= "blizzard"

    local border = decor.border
    if hasBorder then
        placeShape(border, SHAPES[shape].back, size)
        local bottom, top = borderColors(style)
        top = top or bottom
        -- SetGradient paints the four corners: it also works for a flat color.
        border:SetGradient(
            "VERTICAL",
            CreateColor(bottom[1], bottom[2], bottom[3], 1),
            CreateColor(top[1], top[2], top[3], 1)
        )
    end
    border:SetShown(hasBorder)

    local edge = hasBorder and size or 0
    decor.shadow:SetShown(opt("effects.shadow"))
    if opt("effects.shadow") then
        placeHalo(decor.shadow, shape, edge)
        decor.shadow:SetVertexColor(Theme.Color("shadow"))
    end
    decor.glow:SetShown(opt("effects.glow"))
    if opt("effects.glow") then
        placeHalo(decor.glow, shape, edge)
        local r, g, b = Theme.Color("accent")
        decor.glow:SetVertexColor(r, g, b, 0.9)
    end
end

-- Placement of Blizzard's buttons on the map's edge ----------------------------------------------
-- Each button keeps its parent; only its point (and scale) change, and both come back as they were.
-- Blizzard's layout code may place a button again: it goes back to the edge on the next frame.
-- While the module runs every one of these buttons is drawn above the map and our decor (border,
-- glow, texts): otherwise the map, raised by its skin, covers them.

local ABOVE_MAP = 10 -- frame levels over the map

local PLACEABLE = { "dayNight", "calendar", "tracking", "mail", "difficulty", "compartment", "expansion", "clock" }

--- A point on the map's edge for an angle (0 = right, 90 = up), in the map's units from its center.
---@param angle number degrees
---@param outward number? distance past the edge
---@return number, number
function Module:EdgePoint(angle, outward)
    local rad = math.rad(angle)
    local x, y = math.cos(rad), math.sin(rad)
    if minimapShape() == "SQUARE" then
        local m = math.max(math.abs(x), math.abs(y))
        x, y = x / m, y / m
    end
    local radius = Minimap:GetWidth() / 2 + (outward or 0)
    return x * radius, y * radius
end

function Module:PlaceButton(key, frame)
    local placed = self.placed[frame]
    if not placed then
        local points = {}
        for i = 1, frame:GetNumPoints() do
            points[i] = { frame:GetPoint(i) }
        end
        placed = { points = points, scale = frame:GetScale() }
        self.placed[frame] = placed
    end
    if not self.placeHooks[frame] then
        self.placeHooks[frame] = true
        hooksecurefunc(frame, "SetPoint", function(button)
            if not self.placing and self.placed[button] then
                self:SchedulePlacement()
            end
        end)
    end
    self.placing = true
    frame:SetScale(placed.scale * opt("placement.size"))
    local x, y = self:EdgePoint(opt("placement." .. key .. "Angle"), opt("placement.offset"))
    -- Offsets go in the button's units: its scale may not be the map's.
    local ratio = Minimap:GetEffectiveScale() / frame:GetEffectiveScale()
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", Minimap, "CENTER", x * ratio, y * ratio)
    self.placing = false
end

function Module:RestoreButton(frame)
    local placed = self.placed[frame]
    if not placed then
        return
    end
    self.placed[frame] = nil
    self.placing = true
    frame:SetScale(placed.scale)
    frame:ClearAllPoints()
    for _, p in ipairs(placed.points) do
        frame:SetPoint(unpack(p))
    end
    self.placing = false
end

--- Above the map while the module runs; its own strata and level again otherwise.
function Module:RaiseButton(frame)
    local saved = self.raised[frame]
    if not self.running then
        if saved then
            frame:SetFrameStrata(saved.strata)
            frame:SetFrameLevel(saved.level)
            self.raised[frame] = nil
        end
        return
    end
    if not saved then
        self.raised[frame] = { strata = frame:GetFrameStrata(), level = frame:GetFrameLevel() }
    end
    if frame:GetFrameStrata() ~= Minimap:GetFrameStrata() then
        frame:SetFrameStrata(Minimap:GetFrameStrata())
    end
    local level = Minimap:GetFrameLevel() + ABOVE_MAP
    if frame:GetFrameLevel() < level then
        frame:SetFrameLevel(level)
    end
end

--- Puts each Blizzard button on the edge or back where it was, and above the map.
function Module:ApplyPlacement()
    E.Combat.Run(self.placed, function()
        for _, key in ipairs(PLACEABLE) do
            local frame = (BLIZZARD[key]())
            if frame and not (frame.IsForbidden and frame:IsForbidden()) then
                if self.running and opt("placement." .. key) == "edge" then
                    self:PlaceButton(key, frame)
                else
                    self:RestoreButton(frame)
                end
                self:RaiseButton(frame)
            end
        end
    end)
end

function Module:SchedulePlacement()
    if self.placementPending then
        return
    end
    self.placementPending = true
    C_Timer.After(0, function()
        self.placementPending = false
        if self.running then
            self:ApplyPlacement()
        end
    end)
end

-- Information (zone, time, coordinates) -----------------------------------------------------------

local function createInfo(self)
    self.info = {}
    for _, key in ipairs(INFO_ITEMS) do
        local item = CreateFrame("Frame", nil, Minimap)
        item:SetFrameLevel(Minimap:GetFrameLevel() + 6)
        item.shape = Shape.New(item)
        item.text = Widgets.Text(item, TEXT_SIZES.small, "text")
        item.text:SetPoint("CENTER")
        item:Hide()
        self.info[key] = item
    end
end

local function zoneText()
    local text = GetMinimapZoneText()
    if not text or secret(text) then
        return ""
    end
    return text
end

local function clockText()
    local h, m
    if opt("info.clockSource") == "realm" then
        h, m = GetGameTime()
    else
        h, m = tonumber(date("%H")), tonumber(date("%M"))
    end
    if opt("info.clockFormat") == "12h" then
        local suffix = h < 12 and "AM" or "PM"
        h = h % 12
        return string.format("%d:%02d %s", h == 0 and 12 or h, m, suffix)
    end
    return string.format("%02d:%02d", h, m)
end

local function coordsText()
    if not C_Map then
        return ""
    end
    local mapID = C_Map.GetBestMapForUnit("player")
    if not mapID or secret(mapID) then
        return ""
    end
    local position = C_Map.GetPlayerMapPosition(mapID, "player")
    if not position then
        return ""
    end
    local x, y = position:GetXY()
    if not x or secret(x) or secret(y) or (x == 0 and y == 0) then
        return ""
    end
    if opt("info.coordsDecimals") then
        return string.format("%.1f, %.1f", x * 100, y * 100)
    end
    return string.format("%d, %d", math.floor(x * 100 + 0.5), math.floor(y * 100 + 0.5))
end

local TEXTS = { zone = zoneText, clock = clockText, coords = coordsText }

--- Fills the texts and puts each one in its slot (those in the same slot, stacked).
function Module:UpdateInfo()
    if not self.info then
        createInfo(self)
    end
    local style = opt("text.style")
    local background = opt("text.background")
    local stacks = { above = {}, top = {}, bottom = {}, below = {} }
    local texts = {}
    for _, key in ipairs(INFO_ITEMS) do
        texts[key] = self.running and opt("info." .. key) and TEXTS[key]() or ""
    end
    -- Time and coordinates in one box, in the time's slot.
    if opt("text.joinClockCoords") and texts.clock ~= "" and texts.coords ~= "" then
        texts.clock = texts.clock .. "  ·  " .. texts.coords
        texts.coords = ""
    end
    for _, key in ipairs(INFO_ITEMS) do
        local item = self.info[key]
        local text = texts[key]
        Widgets.SetTextSize(item.text, TEXT_SIZES[style] or TEXT_SIZES.small)
        item.text:SetTextColor(Theme.Color("text"))
        item.text:SetText(text)
        if key == "zone" and text ~= "" and opt("info.zoneColor") then
            local pvpType = C_PvP and C_PvP.GetZonePVPInfo()
            local color = not secret(pvpType) and ZONE_COLORS[pvpType]
            if color then
                item.text:SetTextColor(color[1], color[2], color[3])
            end
        end
        local shown = text ~= ""
        item:SetShown(shown)
        if shown then
            local padX, padY = background and PAD or 0, background and 3 or 0
            local height = item.text:GetStringHeight() + 2 * padY
            item:SetSize(item.text:GetStringWidth() + 2 * padX, height)
            if background then
                local fill = Theme.RGBA("window")
                fill[4] = Theme.opacity
                Shape.Paint(item.shape, math.min(Theme.radius, math.floor(height / 2)), fill, Theme.colors.lineStrong)
            else
                Shape.Paint(item.shape, 0, nil, nil)
            end
            local slot = stacks[opt("text." .. key)]
            slot[#slot + 1] = item
        end
    end
    local gap = GAP
    local edge = (opt("border.style") ~= "none" and opt("border.size") or 0) + gap
    for _, slot in ipairs(INFO_SLOTS) do
        local previous
        for _, item in ipairs(stacks[slot]) do
            item:ClearAllPoints()
            if slot == "above" then
                item:SetPoint("BOTTOM", previous or Minimap, "TOP", 0, previous and 2 or edge)
            elseif slot == "top" then
                item:SetPoint(
                    "TOP",
                    previous or Minimap,
                    previous and "BOTTOM" or "TOP",
                    0,
                    previous and -2 or -gap * 2
                )
            elseif slot == "bottom" then
                item:SetPoint(
                    "BOTTOM",
                    previous or Minimap,
                    previous and "TOP" or "BOTTOM",
                    0,
                    previous and 2 or gap * 2
                )
            else
                item:SetPoint("TOP", previous or Minimap, "BOTTOM", 0, previous and -2 or -edge)
            end
            previous = item
        end
    end
end

-- Map: scale, position, opacity and zoom ---------------------------------------------------------

function Module:SaveOriginal()
    if self.original then
        return
    end
    local c = cluster()
    local points = {}
    for i = 1, c:GetNumPoints() do
        points[i] = { c:GetPoint(i) }
    end
    self.original = {
        scale = c:GetScale(),
        alpha = c:GetAlpha(),
        points = points,
        wheel = Minimap:IsMouseWheelEnabled(),
        clamped = c:IsClampedToScreen(),
        width = Minimap:GetWidth(),
        height = Minimap:GetHeight(),
    }
end

--- Resizes only the map (its children, our texts, keep their scale and follow its edges). The map
--- draws its terrain again for the new size after a zoom nudge.
function Module:SetMapSize(width, height)
    if math.abs(Minimap:GetWidth() - width) < 0.5 and math.abs(Minimap:GetHeight() - height) < 0.5 then
        return
    end
    Minimap:SetSize(width, height)
    local zoom = Minimap:GetZoom()
    self.resizing = true
    Minimap:SetZoom(zoom > 0 and zoom - 1 or zoom + 1)
    Minimap:SetZoom(zoom)
    self.resizing = false
end

-- The Mover doesn't move MinimapCluster itself: the cluster is much bigger than the map (room for
-- Blizzard's header and buttons), so its handle covered empty space. It moves a holder the size of
-- the map, and the cluster follows it so the map sits exactly on the holder, with its scale.

--- Anchors the cluster so the map lands on the holder, at the holder's scale.
function Module:FollowHolder()
    local c, holder = cluster(), self.holder
    if not (self.running and c and holder and holder:IsShown()) then
        return
    end
    E.Combat.Run(holder, function()
        if not self.running then
            return
        end
        -- The cluster has empty room around the map: clamped to the screen, it would be pushed off
        -- the holder near the edges. The holder (the map's size) is what stays on screen.
        self.following = true
        c:SetClampedToScreen(false)
        c:SetScale(holder:GetScale())
        local left, top = Minimap:GetLeft(), Minimap:GetTop()
        local cLeft, cTop = c:GetLeft(), c:GetTop()
        if not (left and top and cLeft and cTop) then
            self.following = false
            return
        end
        -- The map's top left corner inside the cluster, in the cluster's units.
        local ratio = Minimap:GetEffectiveScale() / c:GetEffectiveScale()
        local dx, dy = left * ratio - cLeft, top * ratio - cTop
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", holder, "TOPLEFT", -dx, -dy)
        self.following = false
    end)
end

-- Blizzard places the cluster again on its own (a level up, a layout update): it goes back to the
-- holder on the next frame, once for a burst of calls.
function Module:ScheduleFollow()
    if self.followPending then
        return
    end
    self.followPending = true
    C_Timer.After(0, function()
        self.followPending = false
        self:FollowHolder()
    end)
end

function Module:ApplyMap()
    local c = cluster()
    if not c then
        return
    end
    self:SaveOriginal()
    local original = self.original
    if not self.running then
        E.Mover.Unregister(addonName)
        if self.holder then
            self.holder:Hide()
        end
        c:SetScale(original.scale)
        c:SetAlpha(original.alpha)
        c:SetClampedToScreen(original.clamped)
        self:SetMapSize(original.width, original.height)
        if self.moved then
            c:ClearAllPoints()
            for _, p in ipairs(original.points) do
                c:SetPoint(unpack(p))
            end
            self.moved = false
        end
        Minimap:EnableMouseWheel(original.wheel)
        return
    end
    if not self.holder then
        self.holder = CreateFrame("Frame", nil, UIParent)
        -- The Mover's scale factor lands on the holder: the cluster takes it from there.
        hooksecurefunc(self.holder, "SetScale", function()
            self:FollowHolder()
        end)
        for _, method in ipairs({ "SetPoint", "SetScale" }) do
            hooksecurefunc(c, method, function()
                if self.running and not self.following then
                    self:ScheduleFollow()
                end
            end)
        end
    end
    local holder = self.holder
    holder:Show()
    local size = opt("map.size")
    self:SetMapSize(original.width * size, original.height * size)
    local ratio = Minimap:GetEffectiveScale() / c:GetEffectiveScale()
    holder:SetSize(Minimap:GetWidth() * ratio, Minimap:GetHeight() * ratio)
    holder:SetScale(original.scale * opt("map.scale"))
    local inCombat = self.inCombat or InCombatLockdown()
    c:SetAlpha(inCombat and opt("effects.combatAlpha") or opt("effects.alpha"))
    -- Forever has no Edit Mode for the minimap: the Mover places it, top right by default.
    if not E.Mover.elements[addonName] then
        E.Mover.Register({
            key = addonName,
            owner = addonName,
            label = L.MOVER,
            frame = holder,
            point = "TOPRIGHT",
            x = -16,
            y = -16,
            openOptions = function()
                E:OpenOptions(addonName)
            end,
        })
        self.moved = true
    end
    self:FollowHolder()
    Minimap:EnableMouseWheel(opt("behavior.wheelZoom"))
end

--- After a zoom change, schedules going back to zoom 0 (if the option asks for it).
function Module:OnZoom()
    local delay = self.running and opt("behavior.resetZoom") or 0
    if delay <= 0 or Minimap:GetZoom() == 0 then
        return
    end
    self.zoomToken = (self.zoomToken or 0) + 1
    local token = self.zoomToken
    C_Timer.After(delay, function()
        if self.running and token == self.zoomToken then
            Minimap:SetZoom(0)
        end
    end)
end

-- Button collector -------------------------------------------------------------------------------

local function excludedTokens()
    local list = {}
    for token in opt("buttons.exclude"):gmatch("[^,]+") do
        token = strtrim(token):lower()
        if token ~= "" then
            list[#list + 1] = token
        end
    end
    return list
end

local function isExcluded(name, tokens)
    local lower = name:lower()
    for _, token in ipairs(tokens) do
        if lower:find(token, 1, true) then
            return true
        end
    end
    return false
end

local function isCandidate(frame)
    local name = frame:GetName()
    if not name or secret(name) or BLIZZARD_NAMES[name] or name:find("^EternityMinimap") then
        return false
    end
    if (frame.IsForbidden and frame:IsForbidden()) or frame:IsProtected() then
        return false
    end
    for _, pattern in ipairs(PIN_PATTERNS) do
        if name:find(pattern) then
            return false
        end
    end
    if name:find("^LibDBIcon10_") then
        return true
    end
    if not frame:IsObjectType("Button") then
        return false
    end
    local w, h = frame:GetSize()
    return w >= MIN_BUTTON and w <= MAX_BUTTON and h >= MIN_BUTTON and h <= MAX_BUTTON
end

-- Buttons the player left out of the panel from the Buttons tab, by frame name: { [name] = true }
-- in the profile's data for this module ({ leftOut = ... }), so each profile has its own.
local function leftOutNames()
    local data = E.store:GetData(addonName)
    local names = type(data) == "table" and data.leftOut
    return type(names) == "table" and names or {}
end

--- Whether a button stays on the minimap: left out by name in the list, or by the text option.
local function leftAside(name, tokens, leftOut)
    return leftOut[name] == true or isExcluded(name, tokens)
end

--- When a parent's children can't be read: the named frames in _G whose parent it is (the
--- collector only takes named buttons, so none is missed).
local function namedChildren(parent)
    local list = {}
    if not parent then
        return list
    end
    for name, value in pairs(_G) do
        if type(name) == "string" and type(value) == "table" then
            local ok, isChild = pcall(function()
                local getParent = originalMethod(value, "GetParent")
                return getParent ~= nil and getParent(value) == parent and value:GetName() == name
            end)
            if ok and isChild then
                list[#list + 1] = value
            end
        end
    end
    return list
end

--- Display name (without the LibDBIcon prefix).
local function shortName(name)
    return (name:gsub("^LibDBIcon10_", ""))
end

local function displayName(button)
    return shortName(button:GetName())
end

function Module:Capture(button)
    local points = {}
    for i = 1, button:GetNumPoints() do
        points[i] = { button:GetPoint(i) }
    end
    self.found[button] = true
    self.captured[button] = {
        parent = button:GetParent(),
        points = points,
        scale = button:GetScale(),
        alpha = button:GetAlpha(),
        strata = button:GetFrameStrata(),
        level = button:GetFrameLevel(),
        fixedStrata = button:HasFixedFrameStrata(),
        fixedLevel = button:HasFixedFrameLevel(),
        onDragStart = button:GetScript("OnDragStart"),
        onDragStop = button:GetScript("OnDragStop"),
    }
    -- LibDBIcon fixes its buttons at MEDIUM, which would leave them under the panel, HIGH.
    button:SetFixedFrameStrata(false)
    button:SetFixedFrameLevel(false)
    if not self.buttonHooks[button] then
        self.buttonHooks[button] = true
        -- If its addon repositions it (LibDBIcon when the saved position changes) or shows or
        -- hides it, the grid is rebuilt.
        local function relayout(b)
            if self.captured[b] and not self.layingOut then
                self:Layout()
            end
        end
        hooksecurefunc(button, "SetPoint", relayout)
        hooksecurefunc(button, "Show", relayout)
        hooksecurefunc(button, "Hide", relayout)
        hooksecurefunc(button, "SetShown", relayout)
    end
    button:SetScript("OnDragStart", nil)
    button:SetScript("OnDragStop", nil)
    button:SetParent(self.panel)
    button:SetAlpha(1)
end

function Module:Release(button)
    local saved = self.captured[button]
    self.captured[button] = nil
    button:SetParent(saved.parent)
    button:SetScale(saved.scale)
    button:SetAlpha(saved.alpha)
    button:SetFrameStrata(saved.strata)
    button:SetFrameLevel(saved.level)
    button:SetFixedFrameStrata(saved.fixedStrata)
    button:SetFixedFrameLevel(saved.fixedLevel)
    button:ClearAllPoints()
    for _, p in ipairs(saved.points) do
        button:SetPoint(unpack(p))
    end
    button:SetScript("OnDragStart", saved.onDragStart)
    button:SetScript("OnDragStop", saved.onDragStop)
end

function Module:ReleaseAll()
    for button in pairs(self.captured) do
        self:Release(button)
    end
end

--- Looks for new buttons, releases excluded ones and rebuilds the grid.
function Module:Scan()
    if not self.running or not opt("buttons.collect") then
        self:ReleaseAll()
        self:Layout()
        return
    end
    local tokens, leftOut = excludedTokens(), leftOutNames()
    for button in pairs(self.captured) do
        if leftAside(button:GetName(), tokens, leftOut) then
            self:Release(button)
        end
    end
    -- One level only, each frame once; a frame that errors is skipped, never the whole scan.
    local seen = {}
    for _, parent in ipairs({ Minimap, _G.MinimapBackdrop }) do
        for _, child in ipairs(readChildren(parent) or namedChildren(parent)) do
            if not seen[child] then
                seen[child] = true
                self:TryCapture(child, tokens, leftOut)
            end
        end
    end
    self:Layout()
end

--- Captures `child` if it's a button to collect and the player didn't leave it out (it's still
--- remembered as found, for the Buttons tab). Another addon's frame that errors is ignored.
function Module:TryCapture(child, tokens, leftOut)
    if self.captured[child] then
        return
    end
    local ok, candidate = pcall(isCandidate, child)
    if not ok or not candidate then
        return
    end
    self.found[child] = true
    if leftAside(child:GetName(), tokens, leftOut or {}) then
        return
    end
    if not pcall(self.Capture, self, child) and self.captured[child] then
        pcall(self.Release, self, child)
    end
end

--- Leaves a button out of the panel (true) or puts it back in (false), by its frame name. Saved in
--- the profile; out of combat the button moves at once (back to its own parent, points, scale and
--- alpha, shown or hidden as its addon has it), in combat when the fight ends.
---@param name string
---@param leftOut boolean
function Module:SetLeftOut(name, leftOut)
    local data = E.store:GetData(addonName)
    data = type(data) == "table" and data or {}
    local names = type(data.leftOut) == "table" and data.leftOut or {}
    names[name] = leftOut and true or nil
    data.leftOut = next(names) and names or nil
    E.store:SetData(addonName, next(data) and data or nil)
    E.Combat.Run(self.found, function()
        self:Scan()
    end)
end

---@class EternityMinimapListEntry
---@field name string the frame's name
---@field label string what the list shows (without the LibDBIcon prefix)
---@field leftOut boolean left out from the list
---@field byFilter boolean left out by the "Leave on the minimap" text
---@field missing boolean left out, but not found in this session

--- Every addon button the collector has seen, plus the ones left out that aren't here now (their
--- addon is off), sorted by label.
---@return EternityMinimapListEntry[]
function Module:ButtonList()
    local tokens, leftOut = excludedTokens(), leftOutNames()
    local list, listed = {}, {}
    local function add(name, missing)
        if listed[name] then
            return
        end
        listed[name] = true
        list[#list + 1] = {
            name = name,
            label = shortName(name),
            leftOut = leftOut[name] == true,
            byFilter = isExcluded(name, tokens),
            missing = missing,
        }
    end
    for button in pairs(self.found) do
        local ok, name = pcall(button.GetName, button)
        if ok and type(name) == "string" and not secret(name) then
            add(name, false)
        end
    end
    for name in pairs(leftOut) do
        if type(name) == "string" then
            add(name, true)
        end
    end
    table.sort(list, function(a, b)
        return a.label:lower() < b.label:lower()
    end)
    return list
end

--- Searches on the next frame (addons create their buttons on their ADDON_LOADED or later).
function Module:ScheduleScan()
    if self.scanPending then
        return
    end
    self.scanPending = true
    C_Timer.After(0, function()
        self.scanPending = false
        self:Scan()
    end)
end

--- Collected, visible buttons, by name.
function Module:VisibleButtons()
    local buttons = {}
    for button in pairs(self.captured) do
        if button:IsShown() then
            buttons[#buttons + 1] = button
        end
    end
    table.sort(buttons, function(a, b)
        return a:GetName() < b:GetName()
    end)
    return buttons
end

function Module:Layout()
    local panel = self.panel
    if not panel then
        return
    end
    local buttons = self:VisibleButtons()
    local size, gap, pad = opt("collector.iconSize"), GAP, PAD
    local columns = math.min(opt("collector.columns"), math.max(#buttons, 1))
    local rows = math.max(math.ceil(#buttons / columns), 1)
    self.layingOut = true
    for i, button in ipairs(buttons) do
        local col, row = (i - 1) % columns, math.floor((i - 1) / columns)
        local scale = size / math.max(button:GetWidth(), button:GetHeight(), 1)
        button:SetScale(scale)
        button:SetFrameStrata(panel:GetFrameStrata())
        button:SetFrameLevel(panel:GetFrameLevel() + 2)
        button:ClearAllPoints()
        -- Offsets are in the button's scale.
        button:SetPoint(
            "TOPLEFT",
            panel,
            "TOPLEFT",
            (pad + col * (size + gap)) / scale,
            -(pad + row * (size + gap)) / scale
        )
    end
    self.layingOut = false
    panel.empty:SetShown(#buttons == 0)
    if #buttons == 0 then
        panel:SetSize(panel.empty:GetStringWidth() + 2 * MARGIN, size + 2 * pad)
    else
        panel:SetSize(2 * pad + columns * size + (columns - 1) * gap, 2 * pad + rows * size + (rows - 1) * gap)
    end
    self:UpdateToggle()
end

-- Collector button and panel

local function anchorPanel(self)
    local panel, toggle = self.panel, self.toggle
    local grow = opt("collector.grow")
    local x, y = toggle:GetCenter()
    local cx, cy = UIParent:GetCenter()
    local scale = toggle:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local right = x and (x * scale > cx) -- the button is on the right: the panel opens to the left
    local top = y and (y * scale > cy)
    local gap = GAP
    panel:ClearAllPoints()
    if grow == "left" then
        panel:SetPoint("TOPRIGHT", toggle, "TOPLEFT", -gap, 0)
    elseif grow == "right" then
        panel:SetPoint("TOPLEFT", toggle, "TOPRIGHT", gap, 0)
    else
        local down = grow == "down" or (grow == "auto" and top)
        local side = right and "RIGHT" or "LEFT"
        if down then
            panel:SetPoint("TOP" .. side, toggle, "BOTTOM" .. side, 0, -gap)
        else
            panel:SetPoint("BOTTOM" .. side, toggle, "TOP" .. side, 0, gap)
        end
    end
end

function Module:ShowPanel()
    if not self.running then
        return
    end
    self:Scan()
    anchorPanel(self)
    Widgets.HideTooltip()
    self.closeTimer = 0
    self.panel:Show()
end

function Module:HidePanel()
    if self.panel then
        self.panel:Hide()
    end
end

function Module:TogglePanel()
    if self.panel:IsShown() then
        self:HidePanel()
    else
        self:ShowPanel()
    end
end

--- Auto-close: after CLOSE_DELAY s with the mouse outside the panel and the button.
function Module:CheckAutoClose(elapsed)
    if not opt("buttons.autoClose") and opt("buttons.open") ~= "hover" then
        return
    end
    if self.panel:IsMouseOver() or self.toggle:IsMouseOver() then
        self.closeTimer = 0
        return
    end
    self.closeTimer = (self.closeTimer or 0) + elapsed
    if self.closeTimer >= CLOSE_DELAY then
        self:HidePanel()
    end
end

local function createPanel(self)
    local panel = CreateFrame("Frame", "EternityMinimapPanel", UIParent)
    panel:SetFrameStrata("HIGH")
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    panel.shape = Shape.New(panel)
    function panel.Paint(frame)
        Theme.PaintWindow(frame.shape)
    end
    Widgets.Track(panel)
    panel.empty = Widgets.Text(panel, TEXT_SIZES.small, "muted")
    panel.empty:SetText(L.EMPTY)
    panel.empty:SetPoint("CENTER")
    panel:Hide()
    panel:SetScript("OnUpdate", function(_, elapsed)
        self:CheckAutoClose(elapsed)
    end)
    -- Esc closes it, through keyboard input: UISpecialFrames taints. Other keys go on to the game.
    panel:EnableKeyboard(true)
    panel:SetScript("OnShow", function(frame)
        E.Combat.Run(frame, function()
            frame:SetPropagateKeyboardInput(true)
        end)
    end)
    panel:SetScript("OnKeyDown", function(frame, key)
        if key == "ESCAPE" and not InCombatLockdown() then
            frame:SetPropagateKeyboardInput(false)
            frame:Hide()
        end
    end)
    self.panel = panel
end

--- Button position on the edge: angle in degrees (0 = right, 90 = up).
function Module:PlaceToggle(angle)
    local x, y = self:EdgePoint(angle or opt("collector.angle"))
    self.toggle:ClearAllPoints()
    self.toggle:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

function Module:DragUpdate()
    local mx, my = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    local angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360
    self.dragAngle = math.floor(angle + 0.5) % 360
    self:PlaceToggle(self.dragAngle)
end

function Module:DragStop()
    if self.dragAngle then
        E.store:Set(addonName, "collector.angle", self.dragAngle)
        self.dragAngle = nil
    end
    self:PlaceToggle()
end

-- The collector's tooltip. It stays empty, so it doesn't show, while the panel is open.
local function buildToggleTooltip(self, tip)
    if opt("buttons.open") == "hover" or self.panel:IsShown() then
        return
    end
    tip:SetTitle(L.COLLECTOR)
    local buttons = self:VisibleButtons()
    if #buttons == 0 then
        tip:AddLine(L.EMPTY, "textMuted")
    end
    for _, button in ipairs(buttons) do
        tip:AddLine(displayName(button), "textMuted")
    end
    tip:AddHint(L.HINT_CLICK)
end

local function createToggle(self)
    local b = CreateFrame("Button", "EternityMinimapButton", Minimap)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b.shape = Shape.New(b)
    -- A menu icon: three bars.
    b.bars = {}
    for i = 1, 3 do
        b.bars[i] = b:CreateTexture(nil, "ARTWORK")
    end
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            E:OpenOptions(addonName, "general")
        elseif opt("buttons.open") == "click" then
            self:TogglePanel()
        end
    end)
    b:SetScript("OnEnter", function(frame)
        frame.hovered = true
        frame:Paint()
        if opt("buttons.open") == "hover" then
            self:ShowPanel()
        end
    end)
    b:SetScript("OnLeave", function(frame)
        frame.hovered = false
        frame:Paint()
    end)
    b:SetScript("OnDragStart", function(frame)
        Widgets.HideTooltip()
        frame:SetScript("OnUpdate", function()
            self:DragUpdate()
        end)
    end)
    b:SetScript("OnDragStop", function(frame)
        frame:SetScript("OnUpdate", nil)
        self:DragStop()
    end)
    Widgets.AttachTooltip(b, function(tip)
        buildToggleTooltip(self, tip)
    end, "LEFT")
    function b.Paint(frame)
        local fill = Theme.RGBA(frame.hovered and "accent" or "window")
        local radius = math.min(16, math.floor(frame:GetHeight() / 2))
        Shape.Paint(frame.shape, Theme.radius == 0 and 0 or radius, fill, Theme.colors.lineStrong)
        local r, g, b2, a = Theme.Color(frame.hovered and "onAccent" or "text")
        for _, bar in ipairs(frame.bars) do
            bar:SetColorTexture(r, g, b2, a)
        end
    end
    self.toggle = Widgets.Track(b)
end

--- Size, position and visibility of the collector button.
function Module:UpdateToggle()
    local toggle = self.toggle
    if not toggle then
        return
    end
    local size = opt("collector.buttonSize")
    toggle:SetSize(size, size)
    local barWidth = math.floor(size / 2)
    local barGap = math.max(math.floor(size / 7), 2)
    for i, bar in ipairs(toggle.bars) do
        bar:SetSize(barWidth, E.Pixel.Size(toggle) * 2)
        bar:ClearAllPoints()
        bar:SetPoint("CENTER", 0, (2 - i) * barGap)
    end
    toggle:Paint()
    self:PlaceToggle()
    local empty = next(self.captured) == nil
    local show = self.running and opt("buttons.collect") and not (empty and opt("collector.hideWhenEmpty"))
    toggle:SetShown(show and true or false)
    if not show then
        self:HidePanel()
    end
    -- Always anchored, even closed: collected buttons sit in the panel and their addons read
    -- their position (Zygor compares ZygorGuidesViewerMapIcon:GetLeft() at startup).
    anchorPanel(self)
end

-- Lifecycle -----------------------------------------------------------------------------------

function Module:InstallHooks()
    self.hooked = true
    createPanel(self)
    createToggle(self)
    -- Blizzard puts the round mask back when rotateMinimap changes.
    if cluster() and cluster().UpdateMinimapConfig then
        hooksecurefunc(cluster(), "UpdateMinimapConfig", function()
            if self.running and not self.applyingShape then
                self:ApplyShape()
            end
        end)
    end
    hooksecurefunc(Minimap, "SetZoom", function()
        if not self.resizing then
            self:OnZoom()
        end
    end)
    -- GetMinimapShape protocol (LibDBIcon and others), if nobody has defined it yet.
    if _G.GetMinimapShape == nil then
        _G.GetMinimapShape = minimapShape
    end
    -- LibDBIcon reports when it creates a button.
    local LibStub = _G.LibStub
    local ldbi = LibStub and LibStub("LibDBIcon-1.0", true)
    if ldbi and ldbi.RegisterCallback then
        ldbi.RegisterCallback(self, "LibDBIcon_IconCreated", function()
            self:ScheduleScan()
        end)
    end
    local events = CreateFrame("Frame")
    for _, event in ipairs({
        "ADDON_LOADED",
        "PLAYER_ENTERING_WORLD",
        "ZONE_CHANGED",
        "ZONE_CHANGED_INDOORS",
        "ZONE_CHANGED_NEW_AREA",
        "PLAYER_REGEN_DISABLED",
        "PLAYER_REGEN_ENABLED",
    }) do
        events:RegisterEvent(event)
    end
    events:SetScript("OnEvent", function(_, event)
        if not self.running then
            return
        end
        if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
            self.inCombat = event == "PLAYER_REGEN_DISABLED"
            self:ApplyMap()
        elseif event == "ADDON_LOADED" or event == "PLAYER_ENTERING_WORLD" then
            -- Elements that arrive late (clock, difficulty) and new addon buttons.
            self:ApplyBlizzard()
            self:ScheduleScan()
            self:UpdateInfo()
        else
            self:UpdateInfo()
        end
    end)
end

--- Applies every option (or undoes everything if the module isn't running).
function Module:ApplyAll()
    self:ApplyBlizzard()
    -- The map's size first: the look (glow) and the buttons on the edge measure it.
    self:ApplyMap()
    self:ApplyLook()
    self:ApplyPlacement()
    self:UpdateInfo()
    self:Scan()
end

function Module:OnEnable()
    self.running = true
    if not self.hooked then
        self:InstallHooks()
    end
    -- Theme border, accent and shadow change with the theme. The core releases this on disable.
    E.Events.Listen(Theme.CHANGED, self, function()
        self:ApplyLook()
        self:UpdateInfo()
        self:UpdateToggle()
    end)
    self:ApplyAll()
    -- Time and coordinates.
    self.ticker = C_Timer.NewTicker(0.25, function()
        if self.running and (opt("info.clock") or opt("info.coords")) then
            self:UpdateInfo()
        end
    end)
end

function Module:OnDisable()
    self.running = false
    if self.ticker then
        self.ticker:Cancel()
        self.ticker = nil
    end
    self.inCombat = false
    self:ApplyAll()
end

function Module:OnConfigChanged()
    -- Everything is idempotent and cheap: it's reapplied in full.
    self:ApplyAll()
end

-- Options page: Buttons tab ----------------------------------------------------------------------

local LIST_ROW = 40

--- The Buttons tab: each addon button found, with a switch that's on while it goes in the panel.
--- build(parent, setHeight) as ModulePage wants it.
local function buildButtonList(parent, setHeight)
    local view = CreateFrame("Frame", nil, parent)
    view:SetPoint("TOPLEFT")
    view:SetPoint("TOPRIGHT")
    view.rows = {}
    view.empty = Widgets.Text(view, 14, "muted")
    view.empty:SetPoint("TOPLEFT", 0, -12)
    view.empty:SetText(L.LIST_EMPTY)

    function view:Refresh()
        if Module.running then
            Module:Scan()
        end
        local entries = Module:ButtonList()
        for i, entry in ipairs(entries) do
            local row = self.rows[i]
            if not row then
                local toggle
                toggle = Widgets.Toggle(self, function(inPanel)
                    local target = toggle:GetParent().entry
                    if target then
                        Module:SetLeftOut(target.name, not inPanel)
                        self:Refresh()
                    end
                end)
                row = Widgets.Row(self, "", toggle)
                row:SetHeight(LIST_ROW)
                row:SetPoint("TOPLEFT", 0, -(i - 1) * LIST_ROW)
                row:SetPoint("TOPRIGHT", 0, -(i - 1) * LIST_ROW)
                row.toggle = toggle
                self.rows[i] = row
            end
            row.entry = entry
            local note = entry.byFilter and L.BY_FILTER or (entry.missing and L.NOT_LOADED) or nil
            row.label:SetText(note and (entry.label .. "  |cff808080(" .. note .. ")|r") or entry.label)
            -- Left out by the text option: only that text brings it back, so the switch is off and dimmed.
            row.toggle:SetValue(not entry.leftOut and not entry.byFilter)
            row.toggle:SetEnabled(not entry.byFilter)
            row.toggle:SetAlpha(entry.byFilter and 0.4 or 1)
            row:Show()
        end
        for i = #entries + 1, #self.rows do
            self.rows[i].entry = nil
            self.rows[i]:Hide()
        end
        self.empty:SetShown(#entries == 0)
        local height = math.max(#entries * LIST_ROW, 40)
        self:SetHeight(height)
        setHeight(height)
    end

    view:SetScript("OnShow", view.Refresh)
    view:Refresh()
    return view
end

Module.tabs = {
    { key = "buttons", text = L.TAB_BUTTONS, build = buildButtonList, description = L.TAB_BUTTONS_HINT },
}
Module.defaultTab = "general"

E:RegisterModule(addonName, Module)
