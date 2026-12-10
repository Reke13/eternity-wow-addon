-- A row that can be wider than its place (a module's many tabs, a long picker): it scrolls sideways
-- instead of being cut off. While it doesn't fit, an arrow at each end steps through it, the mouse
-- wheel over it scrolls it, and the chosen button is brought into view.
---@type string, table
local _, ns = ...
local E = EternityUI
local Shape = E.Shape
local Theme = E.Theme
local Widgets = E.Widgets

local HScroll = {}
ns.HScroll = HScroll

local ARROW = 24 -- an arrow's width
local ARROW_HEIGHT = 30
local GAP = 4 -- between an arrow and the row
local STEP = 120 -- a wheel step or an arrow click
local MARGIN = 12 -- left beside a button brought into view

-- A chevron of two bars, as the cards' fold mark: x, y, angle of each bar.
local BARS = {
    [-1] = { { -1, 2.5, 45 }, { -1, -2.5, -45 } },
    [1] = { { 1, 2.5, -45 }, { 1, -2.5, 45 } },
}

local function newArrow(strip, direction)
    local arrow = CreateFrame("Button", nil, strip)
    arrow:SetSize(ARROW, ARROW_HEIGHT)
    arrow.shape = Shape.New(arrow)
    arrow.bars = {}
    for i, spec in ipairs(BARS[direction]) do
        local bar = arrow:CreateTexture(nil, "ARTWORK")
        bar:SetTexture("Interface\\Buttons\\WHITE8X8")
        bar:SetSize(8, 2)
        bar:SetPoint("CENTER", spec[1], spec[2])
        bar:SetRotation(math.rad(spec[3]))
        arrow.bars[i] = bar
    end
    function arrow:Paint()
        local colors = Theme.colors
        local live = self:IsEnabled()
        local hovered = live and self:IsMouseOver()
        Shape.Paint(self.shape, math.min(Theme.radius, 5), hovered and colors.hover or nil, colors.line)
        local c = (live and hovered) and colors.text or colors.textMuted
        for _, bar in ipairs(self.bars) do
            bar:SetVertexColor(c[1], c[2], c[3], (c[4] or 1) * (live and 1 or 0.35))
        end
    end
    arrow:SetScript("OnEnter", arrow.Paint)
    arrow:SetScript("OnLeave", arrow.Paint)
    arrow:SetScript("OnClick", function()
        strip:ScrollTo(strip.clip:GetHorizontalScroll() + direction * STEP)
    end)
    arrow:Hide()
    return Widgets.Track(arrow)
end

--- A strip that scrolls its content sideways. Put the row in .child and call SetContentWidth with
--- its width; the strip's height is the caller's.
---@param parent table
---@return table
function HScroll.New(parent)
    local strip = CreateFrame("Frame", nil, parent)
    local clip = CreateFrame("ScrollFrame", nil, strip)
    clip:SetAllPoints()
    local child = CreateFrame("Frame", nil, clip)
    child:SetSize(1, 1)
    clip:SetScrollChild(child)
    strip.clip, strip.child = clip, child
    strip.contentWidth = 0
    strip.back = newArrow(strip, -1)
    strip.back:SetPoint("LEFT")
    strip.ahead = newArrow(strip, 1)
    strip.ahead:SetPoint("RIGHT")

    -- The room the row has: the strip, less the arrows while they're shown.
    local function room()
        local width = strip:GetWidth() or 0
        return strip.over and width - (ARROW + GAP) * 2 or width
    end

    --- Scrolls to an offset from the row's start, within the row.
    ---@param offset number
    function strip:ScrollTo(offset)
        local range = math.max(self.contentWidth - room(), 0)
        offset = math.max(0, math.min(math.floor(offset + 0.5), range))
        clip:SetHorizontalScroll(offset)
        self.back:SetEnabled(offset > 0)
        self.ahead:SetEnabled(offset < range)
        self.back:Paint()
        self.ahead:Paint()
    end

    --- Shows the arrows (and makes room for them) only while the row doesn't fit.
    function strip:Update()
        local width = self:GetWidth() or 0
        local height = self:GetHeight() or 0
        if width <= 0 then
            return
        end
        child:SetHeight(math.max(height, 1))
        local over = self.contentWidth > width + 0.5
        -- Resized, or the arrows came or went: the chosen button is kept in view.
        local moved = over ~= self.over or width ~= self.lastWidth
        self.lastWidth = width
        if over ~= self.over then
            self.over = over
            clip:ClearAllPoints()
            if over then
                clip:SetPoint("TOPLEFT", ARROW + GAP, 0)
                clip:SetPoint("BOTTOMRIGHT", -(ARROW + GAP), 0)
            else
                clip:SetAllPoints()
            end
            self.back:SetShown(over)
            self.ahead:SetShown(over)
            self:EnableMouseWheel(over)
        end
        self:ScrollTo(clip:GetHorizontalScroll())
        if moved then
            self:Reveal(self.selected)
        end
    end

    --- Sets how wide the row is.
    ---@param width number
    function strip:SetContentWidth(width)
        width = math.max(width or 0, 0)
        if width == self.contentWidth and self.lastWidth then
            return
        end
        self.contentWidth = width
        child:SetWidth(math.max(self.contentWidth, 1))
        self:Update()
    end

    --- Scrolls so a button of the row is in full view (the chosen one, kept there on resizes).
    ---@param button table?
    function strip:Reveal(button)
        self.selected = button or self.selected
        button = self.selected
        if not (self.over and button) then
            return
        end
        local left, start = button:GetLeft(), child:GetLeft()
        if not (left and start) then
            return
        end
        local x, offset, space = left - start, clip:GetHorizontalScroll(), room()
        if x < offset then
            self:ScrollTo(x - MARGIN)
        elseif x + button:GetWidth() > offset + space then
            self:ScrollTo(x + button:GetWidth() - space + MARGIN)
        end
    end

    strip:SetScript("OnMouseWheel", function(self, delta)
        self:ScrollTo(clip:GetHorizontalScroll() - delta * STEP)
    end)
    strip:EnableMouseWheel(false)
    strip:SetScript("OnSizeChanged", function(self)
        self:Update()
    end)
    return strip
end

--- Puts a row of buttons (Widgets.Segmented) in a strip: it scrolls while it's wider than the strip,
--- and choosing a value brings its button into view. Anchor and size the strip, not the row.
---@param parent table
---@param row table has .buttons (each with .value) and SetValue
---@return table
function HScroll.Wrap(parent, row)
    local strip = HScroll.New(parent)
    strip:SetHeight(row:GetHeight())
    row:SetParent(strip.child)
    row:ClearAllPoints()
    row:SetPoint("LEFT", strip.child, "LEFT")
    strip.row = row
    -- The row sets its own width when it paints (its buttons fit their labels).
    row:HookScript("OnSizeChanged", function(self)
        strip:SetContentWidth(self:GetWidth())
    end)
    strip:SetContentWidth(row:GetWidth())
    local setValue = row.SetValue
    function row:SetValue(value)
        setValue(self, value)
        for _, button in ipairs(self.buttons) do
            if button.value == value then
                strip:Reveal(button)
            end
        end
    end
    return strip
end
