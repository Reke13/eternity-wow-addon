-- A movable themed window: a header with a title and a close button, a body and an optional
-- footer. Esc closes it through keyboard input, because UISpecialFrames taints. It can be dragged
-- partly off the screen (Widgets.KeepReachable).
---@type string, EternityUINamespace
local _, ns = ...
local Shape = ns.Shape
local Theme = ns.Theme
local Widgets = ns.Widgets

local HEADER = 40
local FOOTER = 40
local SHADOW_REACH = 24
-- How much of a window stays on the screen when it's dragged past an edge.
local REACH = 100

local reachable = setmetatable({}, { __mode = "k" })

-- Moves a window back until its margin shows (Geometry.KeepVisible), keeping its anchor.
local function bringBack(frame)
    local left, bottom, width, height = frame:GetLeft(), frame:GetBottom(), frame:GetWidth(), frame:GetHeight()
    if not (left and bottom and width and height) then
        return
    end
    if
        issecretvalue
        and (issecretvalue(left) or issecretvalue(bottom) or issecretvalue(width) or issecretvalue(height))
    then
        return
    end
    local scale = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local rect = { l = left * scale, b = bottom * scale, w = width * scale, h = height * scale }
    ns.MoverGeometry.KeepVisible(rect, UIParent:GetWidth(), UIParent:GetHeight(), frame.reachMargin or REACH)
    local dx, dy = (rect.l - left * scale) / scale, (rect.b - bottom * scale) / scale
    if math.abs(dx) < 0.01 and math.abs(dy) < 0.01 then
        return
    end
    local point, relativeTo, relativePoint, x, y = frame:GetPoint(1)
    if frame:GetNumPoints() == 1 and point then
        frame:SetPoint(point, relativeTo, relativePoint, (x or 0) + dx, (y or 0) + dy)
    else
        frame:ClearAllPoints()
        frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left + dx, bottom + dy)
    end
end

--- Brings a window that Widgets.KeepReachable lets off the screen back until enough of it
--- shows. A protected one waits for the end of combat.
---@param frame table
function Widgets.BringOnScreen(frame)
    if InCombatLockdown() and frame:IsProtected() then
        -- Its own key: the Mover queues the frame's placement under the frame itself.
        frame.reachJob = frame.reachJob or function()
            bringBack(frame)
        end
        ns.Combat.Run(frame.reachJob, frame.reachJob)
        return
    end
    bringBack(frame)
end

--- Lets a movable window be dragged partly off the screen: on release, and whenever it shows or
--- the screen or UI scale changes, it comes back until `margin` px (100 by default) of it show.
--- Call it after setting the window's OnShow script, which would drop the hook.
---@param frame table
---@param margin number?
function Widgets.KeepReachable(frame, margin)
    frame.reachMargin = margin or REACH
    frame:SetClampedToScreen(false)
    if reachable[frame] then
        return
    end
    reachable[frame] = true
    hooksecurefunc(frame, "StopMovingOrSizing", Widgets.BringOnScreen)
    frame:HookScript("OnShow", Widgets.BringOnScreen)
end

-- UIParent's size settles after these events.
local function screenChanged()
    C_Timer.After(0, function()
        for frame in pairs(reachable) do
            if frame:IsShown() then
                Widgets.BringOnScreen(frame)
            end
        end
    end)
end
ns.Events.On("UI_SCALE_CHANGED", reachable, screenChanged)
ns.Events.On("DISPLAY_SIZE_CHANGED", reachable, screenChanged)

--- Creates a hidden window. Use HookScript for OnShow; w.onPaint(w) runs after each repaint.
---@param name string? global name
---@param title string
---@param footer boolean?
---@return table window with .header, .title, .close, .body, .footer and .shadow
function Widgets.Window(name, title, footer)
    local w = CreateFrame("Frame", name, UIParent)
    w:Hide()
    w:SetMovable(true)
    w:EnableMouse(true)
    w:RegisterForDrag("LeftButton")
    w.shape = Shape.New(w)

    w.shadow = w:CreateTexture(nil, "BACKGROUND", nil, -8)
    w.shadow:SetPoint("TOPLEFT", -SHADOW_REACH, SHADOW_REACH)
    w.shadow:SetPoint("BOTTOMRIGHT", SHADOW_REACH, -SHADOW_REACH)

    w.header = CreateFrame("Frame", nil, w)
    w.header:SetPoint("TOPLEFT")
    w.header:SetPoint("TOPRIGHT")
    w.header:SetHeight(HEADER)
    w.title = Widgets.Text(w.header, 15, "text")
    w.title:SetPoint("LEFT", 12, 0)
    w.title:SetText(title)
    w.close = Widgets.Button(w.header, "×", "ghost", function()
        w:Hide()
    end)
    w.close:SetSize(26, 26)
    w.close:SetPoint("RIGHT", -8, 0)
    local line = Widgets.Rect(w.header, Theme.colors.line)
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetHeight(ns.Pixel.Size(w.header))

    w.body = CreateFrame("Frame", nil, w)
    w.body:SetPoint("TOPLEFT", w.header, "BOTTOMLEFT")
    if footer then
        w.footer = CreateFrame("Frame", nil, w)
        w.footer:SetPoint("BOTTOMLEFT")
        w.footer:SetPoint("BOTTOMRIGHT")
        w.footer:SetHeight(FOOTER)
        w.body:SetPoint("BOTTOMRIGHT", w.footer, "TOPRIGHT")
    else
        w.body:SetPoint("BOTTOMRIGHT")
    end

    function w:Paint()
        Theme.PaintWindow(self.shape)
        self.shadow:SetTexture(Theme.MEDIA .. "shadow.tga")
        self.shadow:SetTextureSliceMargins(32, 32, 32, 32)
        self.shadow:SetTextureSliceMode(Enum.UITextureSliceMode.Stretched)
        self.shadow:SetVertexColor(Theme.Color("shadow"))
        if self.onPaint then
            self:onPaint()
        end
    end

    w:EnableKeyboard(true)
    w:HookScript("OnShow", function(self)
        ns.Combat.Run(self, function()
            self:SetPropagateKeyboardInput(true)
        end)
    end)
    w:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" and not InCombatLockdown() then
            self:SetPropagateKeyboardInput(false)
            self:Hide()
        end
    end)
    Widgets.KeepReachable(w)
    return Widgets.Track(w)
end
