-- EternityUI_Gear: a button of its own on the minimap's edge (option), apart from Eternity's.
--   * It shows the set worn now. A click opens the list of sets to put one on, Shift-click takes
--     the set off and a right click opens the window.
--   * Its place on the edge is an angle (option); dragging it around the map sets it.
--   * Its name starts with "EternityMinimap" on purpose: Eternity Minimap's collector leaves
--     those buttons on the map instead of moving them into its panel, so the two stay apart.
-- A plain frame of ours parented to Minimap: nothing of Blizzard's is hooked or changed.
--
-- Ported from ItemRack Universal 4.60 (public domain) by Gello, Rottenbeer, Roadblock and Bl4ut0.

---@type string, EternityUIGearNamespace
local addonName, ns = ...
local E = EternityUI
local L = ns.L
local Data = ns.Data
local Theme, Widgets, Shape = E.Theme, E.Widgets, E.Shape

---@class EternityUIGearMinimapButton
---@field running boolean
---@field button table?
---@field dragAngle number?
local MinimapButton = { running = false }
ns.MinimapButton = MinimapButton

local function opt(path)
    return E.store:Get(addonName, path)
end

local function secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

--- A point on the map's edge for an angle (0 = right, 90 = up), from the map's center (pure: the
--- tests call it). Square maps put it on the square's edge.
---@param angle number degrees
---@param radius number half the map's width
---@param square boolean?
---@return number x, number y
function MinimapButton.EdgePoint(angle, radius, square)
    local rad = math.rad(angle)
    local x, y = math.cos(rad), math.sin(rad)
    if square then
        local m = math.max(math.abs(x), math.abs(y))
        x, y = x / m, y / m
    end
    return x * radius, y * radius
end

--- The angle of a point from the map's center, rounded to a degree (0-359).
---@param dx number
---@param dy number
---@return integer
function MinimapButton.AngleOf(dx, dy)
    local angle = math.deg(math.atan2(dy, dx)) % 360
    return math.floor(angle + 0.5) % 360
end

local function isSquare()
    local shape = _G.GetMinimapShape and _G.GetMinimapShape()
    return shape == "SQUARE"
end

function MinimapButton:Place(angle)
    local b, map = self.button, _G.Minimap
    if not b or not map then
        return
    end
    local width = map:GetWidth()
    if secret(width) then
        return
    end
    local x, y = MinimapButton.EdgePoint(angle or opt("minimap.angle") or 200, width / 2, isSquare())
    b:ClearAllPoints()
    b:SetPoint("CENTER", map, "CENTER", x, y)
end

--- The list of sets under the button.
local MENU_SIZE, MENU_GAP, MENU_COLUMNS = 32, 4, 6

-- The menu's icons: one per set (the worn one edged in the accent), then the window. The name
-- is in each icon's tooltip.
local function menuCell(menu, index)
    local cell = menu.cells[index]
    if cell then
        return cell
    end
    cell = CreateFrame("Button", nil, menu)
    cell:SetSize(MENU_SIZE, MENU_SIZE)
    cell.shape = Shape.New(cell)
    cell.icon = cell:CreateTexture(nil, "ARTWORK")
    cell.icon:SetPoint("TOPLEFT", 2, -2)
    cell.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    cell.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    function cell.Paint(c)
        local edge = c.entry and c.entry.worn and Theme.accent
            or (c:IsMouseOver() and Theme.colors.lineStrong or Theme.colors.line)
        Shape.Paint(c.shape, math.min(Theme.radius, 4), Theme.colors.surface, edge)
    end
    cell:SetScript("OnEnter", function(c)
        c:Paint()
        GameTooltip:SetOwner(c, "ANCHOR_LEFT")
        GameTooltip:AddLine(c.entry.text, 1, 1, 1)
        if c.entry.worn then
            GameTooltip:AddLine(L.MENU_WORN, 0.5, 0.8, 1)
        end
        GameTooltip:Show()
    end)
    cell:SetScript("OnLeave", function(c)
        c:Paint()
        GameTooltip:Hide()
    end)
    cell:SetScript("OnClick", function(c)
        menu:Hide()
        GameTooltip:Hide()
        c.entry.onClick()
    end)
    Widgets.Track(cell)
    menu.cells[index] = cell
    return cell
end

--- Opens the sets as icons by the button. Returns the entries { text, icon, worn, onClick }.
function MinimapButton:ShowMenu()
    local module = ns.Module
    local current = module:Current()
    local entries = {}
    for _, entry in ipairs(Data:Shown()) do
        local name = entry.name
        entries[#entries + 1] = {
            text = name,
            icon = entry.set.icon or ns.DEFAULT_ICON,
            worn = name == current,
            onClick = function()
                module:Toggle(name)
            end,
        }
    end
    if #entries == 0 then
        entries[1] = {
            text = L.NEW_SET,
            icon = "Interface\\Buttons\\UI-PlusButton-Up",
            onClick = function()
                module:OpenSet(nil)
            end,
        }
    end
    entries[#entries + 1] = {
        text = L.OPEN_WINDOW,
        icon = "Interface\\Icons\\INV_Misc_Gear_01",
        onClick = function()
            module:ToggleWindow()
        end,
    }

    local menu = self.menu
    if not menu then
        menu = CreateFrame("Frame", nil, UIParent)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)
        menu:Hide()
        menu.shape = Shape.New(menu)
        function menu.Paint(m)
            Theme.PaintWindow(m.shape)
        end
        Widgets.Track(menu)
        menu.cells = {}
        menu:SetScript("OnShow", function(m)
            E.Events.On("GLOBAL_MOUSE_DOWN", m, function()
                if not m:IsMouseOver() and not (self.button and self.button:IsMouseOver()) then
                    m:Hide()
                end
            end)
        end)
        menu:SetScript("OnHide", function(m)
            E.Events.Off("GLOBAL_MOUSE_DOWN", m)
        end)
        self.menu = menu
    end
    for i, entry in ipairs(entries) do
        local cell = menuCell(menu, i)
        cell.entry = entry
        cell.icon:SetTexture(entry.icon)
        cell:ClearAllPoints()
        cell:SetPoint(
            "TOPLEFT",
            6 + ((i - 1) % MENU_COLUMNS) * (MENU_SIZE + MENU_GAP),
            -6 - math.floor((i - 1) / MENU_COLUMNS) * (MENU_SIZE + MENU_GAP)
        )
        cell:Paint()
        cell:Show()
    end
    for i = #entries + 1, #menu.cells do
        menu.cells[i]:Hide()
    end
    local columns = math.min(#entries, MENU_COLUMNS)
    local lines = math.ceil(#entries / MENU_COLUMNS)
    menu:SetSize(12 + columns * (MENU_SIZE + MENU_GAP) - MENU_GAP, 12 + lines * (MENU_SIZE + MENU_GAP) - MENU_GAP)
    menu:ClearAllPoints()
    menu:SetPoint("TOPRIGHT", self.button, "BOTTOMLEFT", 0, 0)
    menu:Show()
    return entries
end

local function buildTooltip(tip)
    local module = ns.Module
    tip:SetTitle(L.TITLE)
    local current = module:Current()
    tip:AddLine(current and L.STATUS_WORN:format(current) or L.STATUS_NONE, "textMuted")
    local Swap = ns.Swap
    if Swap.queued then
        tip:AddLine(L.STATUS_QUEUED:format(Swap.queued.name or L.PREVIOUS_GEAR), "textMuted")
    end
    tip:AddHint(L.MINIMAP_HINT)
end

function MinimapButton:Build()
    local map = _G.Minimap
    if self.button or not map then
        return
    end
    if map.IsForbidden and map:IsForbidden() then
        return
    end
    local b = CreateFrame("Button", "EternityMinimapGearButton", map)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b.shape = Shape.New(b)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 4, -4)
    b.icon:SetPoint("BOTTOMRIGHT", -4, 4)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b:SetScript("OnClick", function(_, mouse)
        local module = ns.Module
        if mouse == "RightButton" then
            module:ToggleWindow()
        elseif IsShiftKeyDown() then
            module:Unequip()
        else
            self:ShowMenu()
        end
    end)
    b:SetScript("OnEnter", function(frame)
        frame.hovered = true
        frame:Paint()
    end)
    b:SetScript("OnLeave", function(frame)
        frame.hovered = false
        frame:Paint()
    end)
    b:SetScript("OnDragStart", function(frame)
        Widgets.HideTooltip()
        Widgets.CloseMenu()
        if self.menu then
            self.menu:Hide()
        end
        frame:SetScript("OnUpdate", function()
            self:DragUpdate()
        end)
    end)
    b:SetScript("OnDragStop", function(frame)
        frame:SetScript("OnUpdate", nil)
        self:DragStop()
    end)
    Widgets.AttachTooltip(b, buildTooltip, "LEFT")
    function b.Paint(frame)
        local fill = Theme.RGBA(frame.hovered and "accent" or "window")
        local radius = math.min(16, math.floor(frame:GetHeight() / 2))
        Shape.Paint(frame.shape, Theme.radius == 0 and 0 or radius, fill, Theme.colors.lineStrong)
    end
    self.button = Widgets.Track(b)
end

function MinimapButton:DragUpdate()
    local map = _G.Minimap
    local mx, my = map:GetCenter()
    local scale = map:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    if secret(mx) or secret(cx) then
        return
    end
    self.dragAngle = MinimapButton.AngleOf(cx / scale - mx, cy / scale - my)
    self:Place(self.dragAngle)
end

function MinimapButton:DragStop()
    if self.dragAngle then
        E.store:Set(addonName, "minimap.angle", self.dragAngle)
        self.dragAngle = nil
    end
    self:Place()
end

function MinimapButton:Refresh()
    local shown = self.running and opt("minimap.show") and true or false
    if shown then
        self:Build()
    end
    local b = self.button
    if not b then
        return
    end
    if shown then
        local size = opt("minimap.size") or 28
        b:SetSize(size, size)
        local current = ns.Module:Current()
        local set = current and Data:Get(current)
        b.icon:SetTexture(set and set.icon or ns.DEFAULT_ICON)
        b.icon:SetDesaturated(set == nil)
        b:Paint()
        self:Place()
    else
        Widgets.CloseMenu()
        if self.menu then
            self.menu:Hide()
        end
    end
    b:SetShown(shown)
end

function MinimapButton:Start()
    self.running = true
    self:Refresh()
end

function MinimapButton:Stop()
    self.running = false
    self:Refresh()
end
