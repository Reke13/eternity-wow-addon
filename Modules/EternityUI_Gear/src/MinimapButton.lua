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
function MinimapButton:ShowMenu()
    local module = ns.Module
    local current = module:Current()
    local entries = {}
    for _, entry in ipairs(Data:Shown()) do
        local name = entry.name
        entries[#entries + 1] = {
            text = name == current and (name .. "  (" .. L.MENU_WORN .. ")") or name,
            onClick = function()
                module:Toggle(name)
            end,
        }
    end
    if #entries == 0 then
        entries[1] = {
            text = L.NEW_SET,
            onClick = function()
                module:OpenSet(nil)
            end,
        }
    end
    entries[#entries + 1] = {
        text = L.OPEN_WINDOW,
        onClick = function()
            module:ToggleWindow()
        end,
    }
    Widgets.Menu(self.button, entries, 200)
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
