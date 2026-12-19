-- The options' preview: three sample enemies on Blizzard-style and Plater-style nameplates and a
-- sample target frame with the target display, drawn with the real markers and the options as
-- they are now. Everything here is the preview's own frames.

---@type string, EternityUINameplatesNamespace
local addonName, ns = ...
local E = EternityUI
local L, Marker, Plates = ns.L, ns.Marker, ns.Plates
local Theme, Widgets = E.Theme, E.Widgets

local Preview = {}
ns.Preview = Preview

local HEIGHT = 286
local LEFT, RIGHT_COLUMN = 12, 222
local FLAT = Theme.MEDIA .. "fill-0.tga"
local HOSTILE = { 0.78, 0.12, 0.1 }
local PLATER_HOSTILE = { 0.86, 0.2, 0.2 }

-- Whom each row's enemy attacks: you, then friends (a priest and a mage, for class colors).
local WHO = { "you", "ally", "ally" }
local WHO_CLASS = { nil, "PRIEST", "MAGE" }

-- Sample threat for each row: status, percent and raw value, by role.
local SAMPLES = {
    other = { { 1, 92, 11500, -1000 }, { 2, 100, 24800, 600 }, { 3, 100, 31200, 8400 } },
    tank = { { 3, 130, 40600, 9400 }, { 2, 100, 29000, 1100 }, { 0, 70, 17300, -7400 } },
}
Preview.SAMPLES = SAMPLES

local function opt(path)
    return E.store:Get(addonName, path)
end

local function text(parent, size, role)
    local t = Widgets.Text(parent, size, role)
    t:SetJustifyH("LEFT")
    return t
end

-- A health bar on a dark background with a 1 px black edge.
local function healthBar(parent, width, height)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetSize(width, height)
    bar:SetStatusBarTexture(FLAT)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(1)
    local bg = bar:CreateTexture(nil, "BACKGROUND", nil, -1)
    bg:SetPoint("TOPLEFT", -1, 1)
    bg:SetPoint("BOTTOMRIGHT", 1, -1)
    bg:SetColorTexture(0, 0, 0, 0.85)
    return bar
end

-- A sample nameplate: Blizzard's look (name over a thin bar) or Plater's (a taller flat bar
-- with the name inside).
local function newPlate(frame, plater, x, y, name)
    local plate = CreateFrame("Frame", nil, frame)
    plate:SetSize(150, 26)
    plate:SetPoint("TOPLEFT", x, y)
    local bar
    if plater then
        bar = healthBar(plate, 130, 14)
        bar:SetPoint("BOTTOMLEFT", 0, 2)
        bar.name = bar:CreateFontString(nil, "OVERLAY")
        bar.name:SetFont(Theme.font, 9, "OUTLINE")
        bar.name:SetPoint("LEFT", 3, 0)
    else
        bar = healthBar(plate, 120, 9)
        bar:SetPoint("BOTTOMLEFT", 0, 2)
        bar.name = plate:CreateFontString(nil, "OVERLAY")
        bar.name:SetFont(Theme.font, 10, "OUTLINE")
        bar.name:SetPoint("BOTTOM", bar, "TOP", 0, 2)
    end
    bar.name:SetText(name)
    return { plate = plate, bar = bar, plater = plater, marker = Marker.New(bar), who = ns.Who.New(bar) }
end

--- The preview frame for the Appearance tab, with Refresh drawing it from the options (the page
--- calls it with the view picked, which doesn't change what it draws).
---@param parent table
---@return table
function Preview.Build(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetHeight(HEIGHT)
    frame.role = text(frame, 12, "muted")
    frame.role:SetPoint("TOPLEFT", LEFT, -4)

    local blizzard = text(frame, 13, "text")
    blizzard:SetPoint("TOPLEFT", LEFT, -24)
    blizzard:SetText(L.PREVIEW_BLIZZARD)
    local plater = text(frame, 13, "text")
    plater:SetPoint("TOPLEFT", RIGHT_COLUMN, -24)
    plater:SetText(L.PREVIEW_PLATER)
    frame.platerHint = text(frame, 11, "muted")
    frame.platerHint:SetPoint("TOPLEFT", RIGHT_COLUMN, -40)
    frame.platerHint:SetText(L.PREVIEW_PLATER_COLORS)

    frame.plates = {}
    local names = { L.MOB_1, L.MOB_2, L.MOB_3 }
    for row = 1, 3 do
        local y = -30 - row * 42
        frame.plates[#frame.plates + 1] = newPlate(frame, false, LEFT, y, names[row])
        frame.plates[#frame.plates + 1] = newPlate(frame, true, RIGHT_COLUMN, y, names[row])
    end
    local health = { 0.8, 0.55, 0.35 }
    for i, plate in ipairs(frame.plates) do
        plate.row = math.floor((i + 1) / 2)
        plate.bar:SetValue(health[plate.row])
    end

    local target = text(frame, 13, "text")
    target:SetPoint("TOPLEFT", LEFT, -196)
    target:SetText(L.PREVIEW_TARGET)
    -- A sample target frame: a box with the name and its health bar.
    local unit = CreateFrame("Frame", nil, frame)
    unit:SetSize(180, 40)
    unit:SetPoint("TOPLEFT", LEFT, -238)
    local box = unit:CreateTexture(nil, "BACKGROUND")
    box:SetAllPoints()
    box:SetColorTexture(0.08, 0.08, 0.1, 0.9)
    local unitName = unit:CreateFontString(nil, "OVERLAY")
    unitName:SetFont(Theme.font, 11, "OUTLINE")
    unitName:SetPoint("TOPLEFT", 6, -4)
    unitName:SetText(L.MOB_1)
    frame.health = healthBar(unit, 168, 16)
    frame.health:SetPoint("BOTTOMLEFT", 6, 5)
    frame.health:SetStatusBarColor(HOSTILE[1], HOSTILE[2], HOSTILE[3], 1)
    frame.health:SetValue(0.7)
    frame.unit = unit
    frame.display = ns.Module.NewDisplay(nil, frame)
    frame.hint = text(frame, 11, "muted")

    function frame.Refresh()
        Preview.Draw(frame)
    end
    frame:SetScript("OnShow", function()
        Preview.Draw(frame)
    end)
    Preview.frame = frame
    Preview.Draw(frame)
    return frame
end

--- True if the preview's Plater plates color their bar by threat: Plater's own setting when it
--- runs, else its default (on).
---@return boolean
function Preview.PlaterColors()
    if type(_G.Plater) == "table" then
        return Plates.PlaterColorsHealth()
    end
    return true
end

--- Draws the preview from the options.
---@param frame table
function Preview.Draw(frame)
    local Module = ns.Module
    local tank = Module.tank
    if tank == nil then
        tank = ns.Threat.IsTank(opt("general.role"))
    end
    frame.role:SetText(tank and L.PREVIEW_TANK or L.PREVIEW_OTHER)
    local samples = tank and SAMPLES.tank or SAMPLES.other
    local colors, quiet = Module.Palette(tank)
    local platerColors = Preview.PlaterColors()
    frame.platerHint:SetShown(platerColors)

    local platesOn = opt("plates.enabled")
    for _, p in ipairs(frame.plates) do
        local status, percent, value, gap = samples[p.row][1], samples[p.row][2], samples[p.row][3], samples[p.row][4]
        -- Plater paints the bar in its threat color; its colors stand in as ours here.
        local c = (p.plater and platerColors) and colors[status] or (p.plater and PLATER_HOSTILE or HOSTILE)
        p.bar:SetStatusBarColor(c[1], c[2], c[3], 1)
        Marker.Layout(p.marker, Module.PlateLook(p.bar, p.plater, platerColors))
        Module.Paint(p.marker, colors, quiet)
        if platesOn then
            Marker.Set(p.marker, status, percent, value, gap)
        else
            Marker.Clear(p.marker)
        end
        local who = Module.WhoLook(p.bar)
        if who then
            ns.Who.Layout(p.who, who)
            local kind = WHO[p.row]
            ns.Who.Sample(p.who, kind == "you" and (UnitName("player") or "") or L.PREVIEW_ALLY, kind, WHO_CLASS[p.row])
        else
            ns.Who.Clear(p.who)
        end
    end

    local display = frame.display
    Module.StyleDisplay(display, tank)
    frame.hint:ClearAllPoints()
    frame.hint:Hide()
    if not opt("target.enabled") then
        display.holder:Hide()
        frame.hint:SetPoint("LEFT", frame.unit, "RIGHT", 16, 0)
        frame.hint:SetText(L.PREVIEW_OFF)
        frame.hint:Show()
        return
    end
    if opt("target.anchor") == "unitframe" then
        Module.PinDisplay(display, frame.health)
    else
        display.holder:ClearAllPoints()
        display.holder:SetPoint("LEFT", frame.unit, "RIGHT", 24, -4)
        frame.hint:SetPoint("TOPLEFT", display.holder, "BOTTOMLEFT", 0, -4)
        frame.hint:SetText(L.PREVIEW_FREE)
        frame.hint:Show()
    end
    Module.ShowDisplay(display, samples[1][1], samples[1][2], samples[1][3], samples[1][4])
end
