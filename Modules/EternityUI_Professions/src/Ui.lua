-- EternityUI_Professions: the professions window, laid out like Blizzard's: the player's
-- professions as tabs with the skill bar, a row of quick filters (icons), the recipes on the left
-- (by category and slot, colored by difficulty) and the selected recipe on the right, with its
-- reagents and the craft buttons. The rest of the filters open in a popup. It can be resized from
-- its corner (the size is saved) and moved by its header or with the Mover.
-- Everything is drawn with the core's widgets; nothing of Blizzard's is touched here.

---@type string, EternityUIProfessionsNamespace
local addonName, ns = ...
local E = EternityUI
local L = ns.L
local Data, Filters, Prices = ns.Data, ns.Filters, ns.Prices
local Theme, Widgets, Shape = E.Theme, E.Widgets, E.Shape

local KEY = addonName .. ".window"
local MIN_WIDTH, MIN_HEIGHT = 600, 460
local MAX_WIDTH, MAX_HEIGHT = 1800, 1200
local DEFAULT_WIDTH, DEFAULT_HEIGHT = 860, 560
local ROW = 22
local PAD = 10
local INDENT = 14
local FILTERS_WIDTH, FILTERS_HEIGHT = 470, 470

-- Blizzard's difficulty colors (TradeSkillTypeColor).
local DIFFICULTY_COLORS = {
    optimal = { 1, 0.5, 0.25, 1 },
    medium = { 1, 1, 0, 1 },
    easy = { 0.25, 0.75, 0.25, 1 },
    trivial = { 0.5, 0.5, 0.5, 1 },
}
ns.DIFFICULTY_COLORS = DIFFICULTY_COLORS

local function opt(path)
    return E.store:Get(addonName, path)
end

local function setColor(text, color)
    text:SetTextColor(color[1], color[2], color[3], color[4] or 1)
end

--- Text in one of the theme's colors.
local function colored(text, color)
    color = color or Theme.colors.text
    return ("|cff%02x%02x%02x%s|r"):format(
        math.floor(color[1] * 255 + 0.5),
        math.floor(color[2] * 255 + 0.5),
        math.floor(color[3] * 255 + 0.5),
        text
    )
end

--- One craft's auction prices, when the option is on and an auction addon is loaded.
local function recipePrices(recipe)
    return opt("prices.show") and Prices.Recipe(recipe) or nil
end

local function setEnabled(button, enabled)
    button:SetEnabled(enabled and true or false)
    button:SetAlpha(enabled and 1 or 0.4)
end

local function qualityColor(quality)
    local colors = _G.ITEM_QUALITY_COLORS
    local color = quality and colors and colors[quality]
    if color then
        return { color.r, color.g, color.b, 1 }
    end
    return Theme.colors.text
end

--- An item's tooltip (Blizzard's GameTooltip) beside a frame.
local function itemTooltip(owner, itemID, link)
    if not itemID and not link then
        return
    end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if link then
        GameTooltip:SetHyperlink(link)
    else
        GameTooltip:SetItemByID(itemID)
    end
    GameTooltip:Show()
end

-- The made item's tooltip, beside the recipe's (a GameTooltip of our own, so both show at once).
-- Its name starts with "NotGameTooltip": the convention Auctionator (and others) follow to add
-- their lines to an addon's own item tooltip.
local itemTip

local function hideTooltip()
    GameTooltip:Hide()
    if itemTip then
        itemTip:Hide()
    end
end

--- Shows the made item's tooltip to the right of the recipe's (to its left if there's no room).
local function showItemBeside(itemID)
    if not itemID then
        return
    end
    if not itemTip then
        itemTip = CreateFrame("GameTooltip", "NotGameTooltipEternityUIProfessions", UIParent, "GameTooltipTemplate")
    end
    itemTip:SetOwner(GameTooltip, "ANCHOR_NONE")
    itemTip:ClearAllPoints()
    itemTip:SetPoint("TOPLEFT", GameTooltip, "TOPRIGHT", 4, 0)
    itemTip:SetItemByID(itemID)
    itemTip:Show()
    local right, edge = itemTip:GetRight(), UIParent:GetRight()
    if right and edge and not (issecretvalue and issecretvalue(right)) and right > edge then
        itemTip:ClearAllPoints()
        itemTip:SetPoint("TOPRIGHT", GameTooltip, "TOPLEFT", -4, 0)
    end
end

--- A modified click on a link does what it does in Blizzard's windows (HandleModifiedItemClick):
--- Shift puts it in the open chat or macro box, or searches it at the auction house (and in what
--- other addons hook there); Ctrl previews it. Whether something took it.
---@param ... string? the links to try, in order: the first one taken wins
---@return boolean
local function modifiedClick(...)
    if not IsModifiedClick() or not HandleModifiedItemClick then
        return false
    end
    for index = 1, select("#", ...) do
        local link = select(index, ...)
        if link and HandleModifiedItemClick(link) then
            return true
        end
    end
    return false
end
ns.ModifiedClick = modifiedClick

---@class EternityUIProfessionsWindow
---@field module table
---@field frame table
---@field rows table[]
---@field reagentRows table[]
---@field collapsed table<any, boolean>
---@field selected integer? recipeID
---@field filtersOpen boolean?
local Window = {}
Window.__index = Window
ns.Window = Window

-- Building ----------------------------------------------------------------------------------

--- A square on/off button with an icon (the quick filters). spec: { icon = path }, { atlas = name }
--- or { color = rgba } (a dot).
local function iconToggle(parent, spec, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(28, 28)
    button.shape = Shape.New(button)
    if spec.color then
        button.dot = CreateFrame("Frame", nil, button)
        button.dot:SetSize(14, 14)
        button.dot:SetPoint("CENTER")
        button.dot.shape = Shape.New(button.dot)
    else
        button.icon = button:CreateTexture(nil, "ARTWORK")
        button.icon:SetPoint("TOPLEFT", 4, -4)
        button.icon:SetPoint("BOTTOMRIGHT", -4, 4)
        if spec.atlas then
            button.icon:SetAtlas(spec.atlas)
        else
            button.icon:SetTexture(spec.icon)
            button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end
    end
    button:SetScript("OnClick", onClick)
    function button:SetActive(on)
        self.isActive = on and true or false
        self:Paint()
    end
    function button:Paint()
        local radius = math.min(Theme.radius, 5)
        local accent = Theme.accent
        -- The accent box marks a filter that narrows the list. A plain button (a difficulty while
        -- all of them are on, the default) shows its state by its dot alone.
        local lit = self.isActive and not self.plain
        local fill = lit and { accent[1], accent[2], accent[3], 0.25 }
            or (self:IsMouseOver() and Theme.colors.hover or nil)
        Shape.Paint(self.shape, radius, fill, lit and accent or Theme.colors.line)
        if self.dot then
            local c = spec.color
            Shape.Paint(self.dot.shape, 6, { c[1], c[2], c[3], self.isActive and 1 or 0.3 }, nil)
        else
            self.icon:SetDesaturated(not self.isActive)
            self.icon:SetVertexColor(1, 1, 1, self.isActive and 1 or (self.glow and 0.85 or 0.55))
            -- The slot icons (dark art): an added copy brightens them, more when on.
            if self.glow then
                self.glow:SetDesaturated(not self.isActive)
                self.glow:SetVertexColor(1, 1, 1, self.isActive and 0.9 or 0.45)
            end
        end
    end
    button:HookScript("OnEnter", button.Paint)
    button:HookScript("OnLeave", button.Paint)
    return Widgets.Track(button)
end

--- Gives a control the mark of a filter that narrows the list: the accent border and soft fill
--- the quick filters show when on, over the control's own look. outset grows it past the control
--- (for those without a box of their own, like sliders). control:SetFiltered(on) shows or hides it.
---@param control table
---@param outset number?
---@return table control
local function markable(control, outset)
    local mark = Shape.New(control, "BORDER", 5)
    if outset then
        for _, texture in ipairs({ mark.fill, mark.border }) do
            texture:ClearAllPoints()
            texture:SetPoint("TOPLEFT", -outset, outset)
            texture:SetPoint("BOTTOMRIGHT", outset, -outset)
        end
    end
    control.filterMark = mark
    local function paint()
        if control.filtered then
            Shape.Paint(mark, math.min(Theme.radius, 5), Theme.colors.accentSoft, Theme.accent)
        else
            Shape.Paint(mark, 0, nil, nil)
        end
    end
    -- Repainted with the control when the theme changes.
    local own = control.Paint
    function control:Paint(...)
        if own then
            own(self, ...)
        end
        paint()
    end
    function control:SetFiltered(on)
        self.filtered = on and true or false
        paint()
    end
    paint()
    return control
end

function Window:BuildHeader(w)
    local module = self.module
    w.blizzard = Widgets.Button(w.header, L.BLIZZARD, "ghost", function()
        module:UseBlizzard()
    end)
    w.blizzard:SetHeight(26)
    w.blizzard:SetPoint("RIGHT", w.close, "LEFT", -6, 0)
    Widgets.AttachTooltip(w.blizzard, function(tip)
        tip:SetTitle(L.BLIZZARD)
        tip:AddHint(L.BLIZZARD_HINT)
    end, "BOTTOM")

    -- The profession's skill, as a bar between the title and the buttons, its points on it.
    local bar = CreateFrame("Frame", nil, w.header)
    bar:SetHeight(16)
    bar:SetPoint("LEFT", w.title, "RIGHT", 16, 0)
    bar:SetPoint("RIGHT", w.blizzard, "LEFT", -16, 0)
    bar.shape = Shape.New(bar)
    bar.fill = CreateFrame("Frame", nil, bar)
    bar.fill:SetPoint("TOPLEFT")
    bar.fill:SetPoint("BOTTOMLEFT")
    bar.fill:SetWidth(1)
    bar.fill.shape = Shape.New(bar.fill)
    -- The points go on a layer above the fill.
    bar.top = CreateFrame("Frame", nil, bar)
    bar.top:SetAllPoints()
    bar.top:SetFrameLevel(bar.fill:GetFrameLevel() + 2)
    bar.text = Widgets.Text(bar.top, 11, "text")
    bar.text:SetPoint("CENTER")
    bar.text:SetShadowOffset(1, -1)
    bar.text:SetShadowColor(0, 0, 0, 0.8)
    bar:SetScript("OnSizeChanged", function()
        self:PlaceSkillFill()
    end)
    self.skillBar = bar
end

--- "Craft time: 3 s (30 s for 10)" for a recipe and how many you can make, or nil if unknown.
---@param recipe EternityUIProfessionsRecipe
---@param count integer
---@return string?
function Window:TimeText(recipe, count)
    local seconds = Data.CraftTime(recipe.id)
    if not seconds then
        return nil
    end
    local one = seconds > 0 and Data.FormatTime(seconds, L) or L.INSTANT
    if seconds > 0 and count and count > 1 and count < 999 then
        return L.CRAFT_TIME_ALL:format(one, Data.FormatTime(seconds * count, L), count)
    end
    return L.CRAFT_TIME:format(one)
end

--- The selected recipe's auction prices, under its reagents (hidden without an auction addon).
---@param recipe EternityUIProfessionsRecipe
function Window:DrawPrices(recipe)
    local prices = recipePrices(recipe)
    if not prices then
        self.prices:Hide()
        return
    end
    local text = { colored(L.PRICES_TITLE:format(prices.source), Theme.colors.textMuted) }
    for _, line in ipairs(Prices.Lines(prices, L)) do
        text[#text + 1] = colored(line.text, Theme.colors[line.color])
    end
    self.prices:ClearAllPoints()
    self.prices:SetPoint("TOPLEFT", self.reagentTitle, "BOTTOMLEFT", 0, -12 - #recipe.reagents * 30)
    self.prices:SetPoint("RIGHT", self.prices:GetParent(), "RIGHT", -10, 0)
    self.prices:SetText(table.concat(text, "\n"))
    self.prices:Show()
end

--- Sizes the skill bar's fill for its width (known once the header is laid out).
function Window:PlaceSkillFill()
    local bar = self.skillBar
    local width = bar:GetWidth()
    if not width or (issecretvalue and issecretvalue(width)) or width <= 0 then
        return
    end
    local ratio = bar.ratio or 0
    bar.fill:SetShown(ratio > 0)
    bar.fill:SetWidth(math.max(2, width * ratio))
end

--- A row that scrolls sideways when its content is wider than it: the mouse wheel scrolls it,
--- and a thin bar under it, shown only then, says where it is and can be dragged. Put the
--- content in .child and call SetContentWidth.
---@param parent table
---@param height number
---@return table
local function sideScroll(parent, height)
    local strip = CreateFrame("Frame", nil, parent)
    strip:SetHeight(height)
    local scroll = CreateFrame("ScrollFrame", nil, strip)
    scroll:SetAllPoints()
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(1, height)
    scroll:SetScrollChild(child)
    strip.scroll, strip.child = scroll, child
    -- The bar sits in the gap under the row; a taller frame than its line, to be easy to grab.
    local bar = CreateFrame("Button", nil, strip)
    bar:SetHeight(6)
    bar:Hide()
    bar.line = bar:CreateTexture(nil, "OVERLAY")
    bar.line:SetPoint("LEFT")
    bar.line:SetPoint("RIGHT")
    bar.line:SetHeight(4)
    strip.bar = bar

    -- How far it can scroll, and its visible width (0, 0 while its width can't be read).
    local function range()
        local width = scroll:GetWidth()
        if not width or (E.Secret and E.Secret.Is and E.Secret.Is(width)) or width <= 0 then
            return 0, 0
        end
        return math.max(child:GetWidth() - width, 0), width
    end
    local function place()
        local reach, width = range()
        local offset = math.max(0, math.min(scroll:GetHorizontalScroll(), reach))
        scroll:SetHorizontalScroll(offset)
        bar:SetShown(reach > 0)
        if reach > 0 then
            local size = math.max(width * width / child:GetWidth(), 24)
            bar:SetWidth(size)
            bar:ClearAllPoints()
            bar:SetPoint("TOPLEFT", strip, "BOTTOMLEFT", (width - size) * offset / reach, 0)
        end
    end

    function strip:SetContentWidth(width)
        child:SetWidth(math.max(width, 1))
        place()
    end

    --- Scrolls to an offset, within the content.
    ---@param offset number
    function strip:ScrollTo(offset)
        scroll:SetHorizontalScroll(math.max(0, math.min(offset, (range()))))
        place()
    end

    function strip:Paint()
        local c = Theme.colors.lineStrong
        bar.line:SetColorTexture(c[1], c[2], c[3], c[4])
    end

    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        strip:ScrollTo(scroll:GetHorizontalScroll() - delta * 64)
    end)
    scroll:SetScript("OnSizeChanged", place)
    local function release()
        bar:SetScript("OnUpdate", nil)
    end
    bar:SetScript("OnMouseDown", function()
        local scale = bar:GetEffectiveScale()
        local from, start = GetCursorPosition() / scale, scroll:GetHorizontalScroll()
        bar:SetScript("OnUpdate", function()
            local reach, width = range()
            local track = width - bar:GetWidth()
            if reach > 0 and track > 0 then
                strip:ScrollTo(start + (GetCursorPosition() / scale - from) * reach / track)
            end
        end)
    end)
    bar:SetScript("OnMouseUp", release)
    bar:SetScript("OnHide", release)
    return strip
end

function Window:BuildTop(body)
    -- The profession tabs; they scroll sideways when they don't fit.
    local top = sideScroll(body, 30)
    top:SetPoint("TOPLEFT", PAD, -8)
    top:SetPoint("TOPRIGHT", -PAD, -8)
    self.top = top
    self.tabs = {}
end

-- The quick filters: the most used ones as icons, each with a tooltip that says what it does.
local QUICK = {
    { key = "craftable", icon = "Interface\\Icons\\Ability_Repair", title = "CRAFTABLE_NOW", hint = "QUICK_CRAFTABLE" },
    { key = "skillUp", icon = "Interface\\Icons\\Spell_ChargePositive", title = "SKILL_UP", hint = "QUICK_SKILL_UP" },
    { key = "favorites", atlas = "auctionhouse-icon-favorite", title = "ONLY_FAVORITES", hint = "QUICK_FAVORITES" },
    {
        key = "noCooldown",
        icon = "Interface\\Icons\\INV_Misc_PocketWatch_01",
        title = "NO_COOLDOWN",
        hint = "QUICK_COOLDOWN",
    },
    { gap = true },
    { difficulty = "optimal" },
    { difficulty = "medium" },
    { difficulty = "easy" },
    { difficulty = "trivial" },
    { gap = true },
    { source = "bags", icon = "Interface\\Icons\\INV_Misc_Bag_08", title = "SOURCE_BAGS_TITLE", hint = "QUICK_BAGS" },
    {
        source = "bank",
        icon = "Interface\\Icons\\Achievement_GuildPerk_MobileBanking",
        title = "SOURCE_BANK_TITLE",
        hint = "QUICK_BANK",
    },
    {
        source = "alts",
        icon = "Interface\\Icons\\Achievement_Character_Human_Male",
        title = "SOURCE_ALTS_TITLE",
        hint = "QUICK_ALTS",
    },
}

function Window:BuildQuick(body)
    local module = self.module
    -- They scroll sideways when the window is narrower than they are.
    local strip = sideScroll(body, 28)
    strip:SetPoint("TOPLEFT", self.top, "BOTTOMLEFT", 0, -7)
    strip:SetPoint("TOPRIGHT", self.top, "BOTTOMRIGHT", 0, -7)
    self.quick = strip
    local bar = strip.child
    self.quickButtons = {}
    local x = 0
    for _, spec in ipairs(QUICK) do
        if spec.gap then
            x = x + 12
        else
            local button
            if spec.difficulty then
                local key = spec.difficulty
                button = iconToggle(bar, { color = DIFFICULTY_COLORS[key] }, function()
                    local state = module:FilterState().difficulty
                    state[key] = not state[key]
                    self:Refresh()
                end)
                button.isOn = function()
                    return module:FilterState().difficulty[key] ~= false
                end
                button.difficulty = key
                button.title = L["DIFF_" .. string.upper(key)]
                button.hint = L["DIFFICULTY_" .. string.upper(key)] .. "\n" .. L.QUICK_DIFFICULTY
            elseif spec.source then
                button = iconToggle(bar, spec, function()
                    module:FilterState().source = spec.source
                    self:Refresh()
                end)
                button.isOn = function()
                    return module:FilterState().source == spec.source
                end
                button.title, button.hint = L[spec.title], L[spec.hint]
                button.radio = true
            else
                button = iconToggle(bar, spec, function()
                    local state = module:FilterState()
                    state[spec.key] = not state[spec.key]
                    self:Refresh()
                end)
                button.isOn = function()
                    return module:FilterState()[spec.key] and true or false
                end
                button.title, button.hint = L[spec.title], L[spec.hint]
            end
            button:SetPoint("LEFT", x, 0)
            x = x + 28 + 4
            Widgets.AttachTooltip(button, function(tip, owner)
                tip:SetTitle(owner.title)
                for line in string.gmatch(owner.hint or "", "[^\n]+") do
                    tip:AddHint(line)
                end
                local on = owner.isOn()
                tip:AddLine(on and L.QUICK_ON or L.QUICK_OFF, on and "success" or "textMuted")
            end, "BOTTOM")
            self.quickButtons[#self.quickButtons + 1] = button
        end
    end
    -- Then the slots the viewed profession makes (SyncQuick lays them out).
    self.slotsStart = x + 12
    self.slotButtons = {}
end

--- The icon of one slot of the quick bar, reused between professions.
function Window:SlotButton(index)
    local button = self.slotButtons[index]
    if button then
        return button
    end
    local module = self.module
    button = iconToggle(self.quick.child, { icon = 134400 }, function(owner)
        local state = module:FilterState()
        state.slot = state.slot ~= owner.slot and owner.slot or nil
        self:Refresh()
    end)
    -- The empty slot art is dark and framed: zoomed past the frame, and brightened by a copy drawn
    -- on top in ADD mode (see iconToggle's Paint).
    button.icon:SetPoint("TOPLEFT", 2, -2)
    button.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    button.icon:SetTexCoord(0.12, 0.88, 0.12, 0.88)
    button.glow = button:CreateTexture(nil, "OVERLAY")
    button.glow:SetAllPoints(button.icon)
    button.glow:SetTexCoord(0.12, 0.88, 0.12, 0.88)
    button.glow:SetBlendMode("ADD")
    Widgets.AttachTooltip(button, function(tip, owner)
        tip:SetTitle(ns.SlotName(owner.slot))
        tip:AddHint(L.QUICK_SLOT:format(owner.count or 0))
        local on = module:FilterState().slot == owner.slot
        tip:AddLine(on and L.QUICK_ON or L.QUICK_OFF, on and "success" or "textMuted")
    end, "BOTTOM")
    self.slotButtons[index] = button
    return button
end

function Window:SyncQuick()
    -- The difficulties narrow the list only once one is off: then those still on light up.
    local narrowing = Filters.Narrowing(self.module:FilterState())
    for _, button in ipairs(self.quickButtons) do
        button.plain = button.difficulty ~= nil and not narrowing.difficulty
        button:SetActive(button.isOn())
    end
    -- The slots of the viewed profession, head to feet; those that don't fit stay hidden.
    local _, slots = Filters.Facets(self:ViewedRecipes(), Data.Item)
    table.sort(slots, function(a, b)
        local ra, rb = Data.SlotRank(a.value), Data.SlotRank(b.value)
        if ra ~= rb then
            return ra < rb
        end
        return a.value < b.value
    end)
    local selected = self.module:FilterState().slot
    local x = self.slotsStart
    for index, slot in ipairs(slots) do
        local button = self:SlotButton(index)
        button.slot, button.count = slot.value, slot.count
        local icon = Data.SlotIcon(slot.value)
        button.icon:SetTexture(icon)
        button.glow:SetTexture(icon)
        button:ClearAllPoints()
        button:SetPoint("LEFT", x, 0)
        button:Show()
        button:SetActive(selected == slot.value)
        x = x + 28 + 4
    end
    for index = #slots + 1, #self.slotButtons do
        self.slotButtons[index]:Hide()
    end
    self.quick:SetContentWidth(#slots > 0 and x - 4 or self.slotsStart - 12)
end

--- The recipe's tooltip: how to make it (what it makes, its reagents with what you have, its
--- requirements and cooldown), with the made item's own tooltip beside it.
---@param owner table
---@param recipe EternityUIProfessionsRecipe
function Window:RecipeTooltip(owner, recipe)
    local ctx = self.ctx or self.module:FilterContext(self.module:ViewedSnapshot())
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local c = DIFFICULTY_COLORS[recipe.diff] or { 1, 1, 1 }
    GameTooltip:AddLine(recipe.name, c[1], c[2], c[3])
    local item = Data.Item(recipe.item)
    if recipe.item then
        local icon = C_Item.GetItemIconByID and C_Item.GetItemIconByID(recipe.item)
        local made = recipe.max and recipe.max > 1 and ((recipe.min or 1) .. "-" .. recipe.max .. " x ") or ""
        local q = qualityColor(item and item.quality)
        GameTooltip:AddLine(
            L.TIP_MAKES:format(made .. (icon and ("|T" .. icon .. ":16:16|t ") or "") .. (item and item.name or "…")),
            q[1],
            q[2],
            q[3]
        )
    end
    GameTooltip:AddLine(L["DIFFICULTY_" .. string.upper(recipe.diff or "trivial")], c[1], c[2], c[3])
    if recipe.trivial and recipe.trivial > 0 then
        GameTooltip:AddLine(L.TIP_GRAY:format(recipe.trivial), 0.7, 0.7, 0.7)
    end
    local time = self:TimeText(recipe, ctx.craftable(recipe))
    if time then
        GameTooltip:AddLine(time, 0.85, 0.85, 0.85)
    end
    if recipe.needs then
        GameTooltip:AddLine(L.NEEDS:format(table.concat(recipe.needs, ", ")), 0.8, 0.8, 0.8)
    end
    if recipe.cd and recipe.cd > ctx.now then
        GameTooltip:AddLine(L.COOLDOWN:format(SecondsToTime(recipe.cd - ctx.now)), 1, 0.4, 0.4)
    end
    if #recipe.reagents > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.REAGENTS, 1, 0.82, 0)
        for _, reagent in ipairs(recipe.reagents) do
            local have = ctx.have(reagent.item)
            local icon = C_Item.GetItemIconByID and C_Item.GetItemIconByID(reagent.item)
            local ok = have >= reagent.count
            GameTooltip:AddDoubleLine(
                (icon and ("|T" .. icon .. ":16:16|t ") or "") .. (Data.ItemName(reagent.item) or "…"),
                have .. " / " .. reagent.count,
                1,
                1,
                1,
                ok and 0.4 or 1,
                ok and 0.9 or 0.35,
                ok and 0.5 or 0.35
            )
        end
        local n = ctx.craftable(recipe)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.TIP_CAN_MAKE:format(n >= 999 and "∞" or n), 0.8, 0.8, 0.8)
    end
    local prices = recipePrices(recipe)
    if prices then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.PRICES_TITLE:format(prices.source), 1, 0.82, 0)
        for _, line in ipairs(Prices.Lines(prices, L)) do
            local pc = Theme.colors[line.color] or Theme.colors.text
            GameTooltip:AddLine(line.text, pc[1], pc[2], pc[3])
        end
    end
    GameTooltip:AddLine(L.TIP_HINT, 0.5, 0.5, 0.5, true)
    GameTooltip:Show()
    showItemBeside(recipe.item)
end

function Window:BuildToolbar(body)
    local module = self.module
    local bar = CreateFrame("Frame", nil, body)
    bar:SetPoint("TOPLEFT", self.quick, "BOTTOMLEFT", 0, -8)
    bar:SetPoint("TOPRIGHT", self.quick, "BOTTOMRIGHT", 0, -8)
    bar:SetHeight(30)
    self.toolbar = bar
    self.search = markable(Widgets.Input(bar, nil, L.SEARCH))
    self.search:SetPoint("LEFT")
    self.search:HookScript("OnTextChanged", function(box, user)
        if user then
            module:FilterState().search = box:GetText()
            self:Refresh()
        end
    end)
    self.filterButton = markable(Widgets.Button(bar, L.FILTERS, "ghost", function()
        self:SetFiltersOpen(not self.filtersOpen)
    end))
    self.filterButton:SetPoint("LEFT", self.search, "RIGHT", 8, 0)
    self.resetButton = Widgets.Button(bar, L.RESET, "ghost", function()
        Filters.Reset(module:FilterState())
        self.search:SetText("")
        self:Refresh()
    end)
    self.resetButton:SetPoint("LEFT", self.filterButton, "RIGHT", 6, 0)
    self.countText = Widgets.Text(bar, 12, "muted")
    self.countText:SetPoint("RIGHT")
end

function Window:BuildList(body)
    local pane = CreateFrame("Frame", nil, body)
    pane:SetPoint("TOPLEFT", self.toolbar, "BOTTOMLEFT", 0, -8)
    pane:SetPoint("BOTTOMLEFT", PAD, PAD)
    self.listPane = pane
    pane.shape = Shape.New(pane)
    self.list = Widgets.Scroll(pane)
    self.list:SetPoint("TOPLEFT", 4, -4)
    self.list:SetPoint("BOTTOMRIGHT", -4, 4)
    self.empty = Widgets.Text(pane, 13, "muted")
    self.empty:SetPoint("TOP", 0, -24)
    self.empty:SetWidth(260)
end

--- One row of the list (a category or a recipe), reused between refreshes.
function Window:Row(index)
    local row = self.rows[index]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, self.list.child)
    row:SetHeight(ROW)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.shape = Shape.New(row)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", 6, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.text = Widgets.Text(row, 13, "text")
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row.right = Widgets.Text(row, 12, "muted")
    row.right:SetPoint("RIGHT", -6, 0)
    row.text:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
    row:SetScript("OnClick", function(button, mouse)
        self:OnRowClick(button, mouse)
    end)
    row:SetScript("OnEnter", function(button)
        button.hovered = true
        self:PaintRow(button)
        local recipe = button.data and button.data.recipe
        if recipe then
            self:RecipeTooltip(button, recipe)
        end
    end)
    row:SetScript("OnLeave", function(button)
        button.hovered = false
        self:PaintRow(button)
        hideTooltip()
    end)
    self.rows[index] = row
    return row
end

function Window:PaintRow(row)
    local data = row.data
    local fill
    if data and data.kind == "recipe" and data.recipe.id == self.selected then
        local accent = Theme.accent
        fill = { accent[1], accent[2], accent[3], 0.22 }
    elseif row.hovered then
        fill = Theme.colors.hover
    elseif data and data.kind == "header" and (data.depth or 0) == 0 then
        fill = Theme.colors.surface
    end
    Shape.Paint(row.shape, math.min(Theme.radius, 4), fill, nil)
end

function Window:OnRowClick(row, mouse)
    local data = row.data
    if not data then
        return
    end
    if data.kind == "header" then
        self.collapsed[data.id] = not self.collapsed[data.id]
        self:Refresh()
        return
    end
    local recipe = data.recipe
    if mouse == "RightButton" then
        local favorite = Data:IsFavorite(recipe.id)
        Widgets.Menu(row, {
            {
                text = favorite and L.UNFAVORITE or L.FAVORITE,
                onClick = function()
                    Data:SetFavorite(recipe.id, not favorite)
                    self:Refresh()
                end,
            },
        }, 220)
        return
    end
    -- As Blizzard's recipe list: the recipe's link (in chat), else the item it makes, which is
    -- what the auction house searches and Ctrl previews. Then Shift tracks the recipe.
    if modifiedClick(Data.RecipeLink(recipe), Data.ItemLink(recipe.item)) then
        return
    end
    if IsModifiedClick("RECIPEWATCHTOGGLE") and self:ToggleTracked(recipe) then
        return
    end
    self.selected = recipe.id
    self:Refresh()
end

--- Tracks a recipe of the open profession in the objective tracker, or stops tracking it, as a
--- Shift+click in Blizzard's recipe list does. Whether it could.
---@param recipe EternityUIProfessionsRecipe
---@return boolean
function Window:ToggleTracked(recipe)
    local TS = Data.TS
    if not (TS.IsRecipeTracked and TS.SetRecipeTracked) or not self.module:IsRecipeOpen(recipe.id) then
        return false
    end
    local recrafting = false
    local tracked = TS.IsRecipeTracked(recipe.id, recrafting)
    if issecretvalue and issecretvalue(tracked) then
        return false
    end
    TS.SetRecipeTracked(recipe.id, not tracked, recrafting)
    return true
end

function Window:BuildDetail(body)
    local module = self.module
    local pane = CreateFrame("Frame", nil, body)
    pane:SetPoint("TOPLEFT", self.listPane, "TOPRIGHT", 10, 0)
    pane:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    self.detail = pane

    local icon = CreateFrame("Button", nil, pane)
    icon:SetSize(44, 44)
    icon:SetPoint("TOPLEFT", 4, -4)
    icon.texture = icon:CreateTexture(nil, "ARTWORK")
    icon.texture:SetAllPoints()
    icon.texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon.count = Widgets.Text(icon, 12, "text")
    icon.count:SetPoint("BOTTOMRIGHT", -2, 2)
    icon:SetScript("OnEnter", function(button)
        local recipe = self:SelectedRecipe()
        if recipe then
            itemTooltip(button, recipe.item, recipe.item and nil or recipe.link)
        end
    end)
    icon:SetScript("OnLeave", hideTooltip)
    icon:SetScript("OnClick", function()
        -- As Blizzard's output icon: the made item's link.
        local recipe = self:SelectedRecipe()
        if recipe then
            modifiedClick(Data.OutputLink(recipe, self.module:IsRecipeOpen(recipe.id)))
        end
    end)
    self.outputIcon = icon

    self.title = Widgets.Text(pane, 16, "text")
    self.title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
    self.title:SetPoint("RIGHT", -40, 0)
    self.title:SetJustifyH("LEFT")
    self.subtitle = Widgets.Text(pane, 12, "muted")
    self.subtitle:SetPoint("TOPLEFT", self.title, "BOTTOMLEFT", 0, -4)
    self.subtitle:SetPoint("RIGHT", -10, 0)
    self.subtitle:SetJustifyH("LEFT")

    self.star = Widgets.Button(pane, "", "ghost", function()
        local recipe = self:SelectedRecipe()
        if recipe then
            Data:SetFavorite(recipe.id, not Data:IsFavorite(recipe.id))
            self:Refresh()
        end
    end)
    self.star:SetSize(30, 30)
    self.star:SetPoint("TOPRIGHT", -2, -2)
    self.starIcon = self.star:CreateTexture(nil, "OVERLAY")
    self.starIcon:SetSize(18, 18)
    self.starIcon:SetPoint("CENTER")
    Widgets.AttachTooltip(self.star, function(tip)
        local recipe = self:SelectedRecipe()
        tip:AddLine(recipe and Data:IsFavorite(recipe.id) and L.UNFAVORITE or L.FAVORITE)
    end)

    self.notes = Widgets.Text(pane, 13, "text")
    self.notes:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -12)
    self.notes:SetPoint("RIGHT", -10, 0)
    self.notes:SetJustifyH("LEFT")
    self.notes:SetSpacing(3)

    self.reagentTitle = Widgets.Text(pane, 13, "muted")
    self.reagentTitle:SetPoint("TOPLEFT", self.notes, "BOTTOMLEFT", 0, -12)
    self.reagentTitle:SetText(L.REAGENTS)
    self.reagentRows = {}

    -- Auction prices (from Auctionator or TSM), under the reagents.
    self.prices = Widgets.Text(pane, 13, "text")
    self.prices:SetJustifyH("LEFT")
    self.prices:SetSpacing(3)
    self.prices:Hide()

    -- The craft controls, at the bottom.
    local controls = CreateFrame("Frame", nil, pane)
    controls:SetPoint("BOTTOMLEFT", 0, 0)
    controls:SetPoint("BOTTOMRIGHT", 0, 0)
    controls:SetHeight(30)
    self.controls = controls
    self.minus = Widgets.Button(controls, "-", "ghost", function()
        self:SetAmount(self:Amount() - 1)
    end)
    self.minus:SetSize(30, 30)
    self.minus:SetPoint("LEFT")
    self.amount = Widgets.Input(controls)
    self.amount:SetSize(54, 30)
    self.amount:SetNumeric(true)
    self.amount:SetJustifyH("CENTER")
    self.amount:SetTextInsets(4, 4, 0, 0)
    self.amount:SetPoint("LEFT", self.minus, "RIGHT", 4, 0)
    self.amount:SetText("1")
    self.plus = Widgets.Button(controls, "+", "ghost", function()
        self:SetAmount(self:Amount() + 1)
    end)
    self.plus:SetSize(30, 30)
    self.plus:SetPoint("LEFT", self.amount, "RIGHT", 4, 0)
    self.create = Widgets.Button(controls, L.CREATE, "primary", function()
        local recipe = self:SelectedRecipe()
        if recipe then
            module:Craft(recipe, self:Amount())
        end
    end)
    self.create:SetPoint("RIGHT")
    self.createAll = Widgets.Button(controls, L.CREATE_ALL, "ghost", function()
        local recipe = self:SelectedRecipe()
        if recipe then
            module:Craft(recipe, module:CraftableNow(recipe))
        end
    end)
    self.createAll:SetPoint("RIGHT", self.create, "LEFT", -6, 0)
    self.open = Widgets.Button(controls, "", "primary", function()
        local snapshot = module:ViewedSnapshot()
        if snapshot then
            module:OpenProfession(snapshot.id)
        end
    end)
    self.open:SetPoint("RIGHT")
end

function Window:Amount()
    return math.max(1, tonumber(self.amount:GetText()) or 1)
end

function Window:SetAmount(n)
    self.amount:SetText(tostring(math.max(1, math.min(n, 999))))
end

--- One reagent line of the detail: icon, name and have / need.
function Window:ReagentRow(index)
    local row = self.reagentRows[index]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, self.detail)
    row:SetHeight(28)
    row:SetPoint("TOPLEFT", self.reagentTitle, "BOTTOMLEFT", 0, -6 - (index - 1) * 30)
    row:SetPoint("RIGHT", self.detail, "RIGHT", -10, 0)
    row.shape = Shape.New(row)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(24, 24)
    row.icon:SetPoint("LEFT", 2, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.text = Widgets.Text(row, 13, "text")
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.text:SetJustifyH("LEFT")
    row.count = Widgets.Text(row, 13, "text")
    row.count:SetPoint("RIGHT", -6, 0)
    row.text:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
    row.text:SetWordWrap(false)
    row:SetScript("OnEnter", function(button)
        if not button.item then
            return
        end
        itemTooltip(button, button.item)
        -- Where the reagent is: bags, bank and the other characters.
        local bags = Data.Have(button.item, "bags")
        local bank = Data.Have(button.item, "bank") - bags
        local alts = Data.OnOtherCharacters(button.item)
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(L.IN_BAGS, tostring(bags), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddDoubleLine(L.IN_BANK, tostring(bank), 0.7, 0.7, 0.7, 1, 1, 1)
        if Data.HasOtherCharacters() then
            GameTooltip:AddDoubleLine(L.ON_ALTS, tostring(alts), 0.7, 0.7, 0.7, 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", hideTooltip)
    row:SetScript("OnClick", function(button)
        if not button.item or modifiedClick(Data.ItemLink(button.item)) then
            return
        end
        -- A click on a reagent looks for the recipes that use it (Blizzard's does on a Shift+click
        -- that nothing took).
        local name = Data.ItemName(button.item)
        if name then
            local filters = self.module:FilterState()
            filters.search, filters.searchReagents = name, true
            self.search:SetText(name)
            self:Refresh()
        end
    end)
    self.reagentRows[index] = row
    return row
end

-- The filter panel ---------------------------------------------------------------------------

--- The filters that aren't in the quick bar, in a popup under the Filters button.
function Window:BuildFilters()
    local module = self.module
    local panel = CreateFrame("Frame", "EternityUIProfessionsFilters", self.frame)
    panel:SetFrameStrata("DIALOG")
    panel:SetSize(FILTERS_WIDTH, FILTERS_HEIGHT)
    panel:SetPoint("TOPLEFT", self.filterButton, "BOTTOMLEFT", 0, -6)
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    panel:Hide()
    panel.shape = Shape.New(panel)
    -- Opaque, unlike the windows: the list and the detail behind it mustn't show through.
    function panel.Paint()
        local c = Theme.colors.window
        Shape.Paint(panel.shape, Theme.radius, { c[1], c[2], c[3], 1 }, Theme.Edge())
    end
    Widgets.Track(panel)
    self.filterPanel = panel
    local heading = Widgets.Text(panel, 15, "text")
    heading:SetPoint("TOPLEFT", 14, -14)
    heading:SetText(L.FILTERS)
    local close = Widgets.Button(panel, "×", "ghost", function()
        self:SetFiltersOpen(false)
    end)
    close:SetSize(26, 26)
    close:SetPoint("TOPRIGHT", -8, -8)
    local scroll = Widgets.Scroll(panel)
    scroll:SetPoint("TOPLEFT", 14, -44)
    scroll:SetPoint("BOTTOMRIGHT", -8, 12)
    scroll.child:SetWidth(FILTERS_WIDTH - 22 - 12)
    self.filterScroll = scroll
    local child = scroll.child
    local controls = {}
    self.filterControls = controls
    local y = 0
    local function place(frame, height)
        frame:SetPoint("TOPLEFT", 0, -y)
        frame:SetPoint("TOPRIGHT", 0, -y)
        y = y + (height or 40)
    end
    local function title(text)
        local label = Widgets.Text(child, 13, "muted")
        label:SetPoint("TOPLEFT", 0, -(y + 10))
        label:SetText(text)
        y = y + 30
    end
    local function changed()
        self:Refresh()
    end
    local function menuRow(label, key, entries)
        local button = Widgets.Button(child, "", "ghost", function(owner)
            Widgets.Menu(owner, entries(), 240)
        end)
        button:SetWidth(170)
        controls[key] = markable(button)
        place(Widgets.Row(child, label, button))
    end
    local function pick(key, value)
        return function()
            module:FilterState()[key] = value
            changed()
        end
    end
    local function slider(key, max)
        local control = Widgets.Slider(child, 0, max, 1, function(value)
            return value == 0 and L.ANY or tostring(value)
        end, function(value)
            module:FilterState()[key] = value
            changed()
        end)
        controls[key] = markable(control, 4)
        return control
    end

    title(L.FILTER_LIST)
    controls.grouping = Widgets.Segmented(child, {
        { "slot", L.GROUP_SLOT },
        { "category", L.GROUP_CATEGORY },
        { "none", L.GROUP_NONE },
    }, function(value)
        E.store:Set(addonName, "list.grouping", value)
    end)
    controls.grouping.buttonHeight = 26
    place(Widgets.Row(child, L.GROUP_BY, controls.grouping))
    controls.sort = Widgets.Segmented(child, {
        { "skill", L.SORT_SKILL },
        { "name", L.SORT_NAME },
        { "difficulty", L.SORT_DIFFICULTY },
        { "level", L.SORT_LEVEL },
    }, function(value)
        module:FilterState().sort = value
        changed()
    end)
    controls.sort.buttonHeight = 26
    place(Widgets.Row(child, L.ORDER, controls.sort))

    title(L.FILTER_RECIPE)
    place(Widgets.Row(child, L.AT_LEAST, slider("minCount", 50)))
    controls.searchReagents = markable(
        Widgets.Toggle(child, function(value)
            module:FilterState().searchReagents = value
            changed()
        end),
        3
    )
    place(Widgets.Row(child, L.SEARCH_REAGENTS, controls.searchReagents))
    menuRow(L.CATEGORY, "category", function()
        local entries = { { text = L.ALL, onClick = pick("category", nil) } }
        local snapshot = module:ViewedSnapshot()
        for _, top in ipairs(self:TopCategories(snapshot)) do
            entries[#entries + 1] = { text = top.name, onClick = pick("category", top.id) }
        end
        return entries
    end)
    menuRow(L.ITEM_TYPE, "itemClass", function()
        local entries = { { text = L.ALL, onClick = pick("itemClass", nil) } }
        local classes = Filters.Facets(self:ViewedRecipes(), Data.Item)
        for _, class in ipairs(classes) do
            entries[#entries + 1] = {
                text = ns.ClassName(class.value) .. " (" .. class.count .. ")",
                onClick = pick("itemClass", class.value),
            }
        end
        return entries
    end)
    menuRow(L.SLOT, "slot", function()
        local entries = { { text = L.ALL, onClick = pick("slot", nil) } }
        local _, slots = Filters.Facets(self:ViewedRecipes(), Data.Item)
        for _, slot in ipairs(slots) do
            entries[#entries + 1] =
                { text = ns.SlotName(slot.value) .. " (" .. slot.count .. ")", onClick = pick("slot", slot.value) }
        end
        return entries
    end)

    title(L.FILTER_LEVEL)
    place(Widgets.Row(child, L.ILVL_MIN, slider("ilvlMin", 300)))
    place(Widgets.Row(child, L.ILVL_MAX, slider("ilvlMax", 300)))
    place(Widgets.Row(child, L.REQ_MIN, slider("reqMin", 80)))
    place(Widgets.Row(child, L.REQ_MAX, slider("reqMax", 80)))

    local reset = Widgets.Button(child, L.RESET_FILTERS, "ghost", function()
        Filters.Reset(module:FilterState())
        self.search:SetText("")
        changed()
    end)
    reset:SetPoint("TOPLEFT", 0, -(y + 12))
    self.filterReset = reset
    y = y + 54
    scroll:SetContentHeight(y)
end

function Window:SyncFilterControls()
    local state = self.module:FilterState()
    local controls = self.filterControls
    controls.grouping:SetValue(opt("list.grouping"))
    controls.sort:SetValue(state.sort)
    controls.minCount:SetValue(state.minCount or 0)
    controls.searchReagents:SetValue(state.searchReagents)
    local snapshot = self.module:ViewedSnapshot()
    local category = state.category and snapshot and snapshot.categories[state.category]
    controls.category.label:SetText(category and category.name or L.ALL)
    controls.itemClass.label:SetText(state.itemClass and ns.ClassName(state.itemClass) or L.ALL)
    controls.slot.label:SetText(state.slot and ns.SlotName(state.slot) or L.ALL)
    for _, key in ipairs({ "ilvlMin", "ilvlMax", "reqMin", "reqMax" }) do
        controls[key]:SetValue(state[key] or 0)
    end
    -- Each control that narrows the list now is marked; back at its default, it isn't.
    local narrowing = Filters.Narrowing(state)
    for _, key in ipairs({
        "minCount",
        "searchReagents",
        "category",
        "itemClass",
        "slot",
        "ilvlMin",
        "ilvlMax",
        "reqMin",
        "reqMax",
    }) do
        controls[key]:SetFiltered(narrowing[key])
    end
end

function Window:SetFiltersOpen(open)
    self.filtersOpen = open and true or false
    self:Refresh()
end

-- The window ---------------------------------------------------------------------------------

--- Builds the window (hidden).
---@param module table
---@return EternityUIProfessionsWindow
function Window.New(module)
    local self = setmetatable({ module = module, rows = {}, collapsed = {} }, Window)
    local w = Widgets.Window("EternityUIProfessionsWindow", L.TITLE)
    self.frame = w
    w:SetFrameStrata("HIGH")
    w:SetToplevel(true)
    w:SetResizable(true)
    w:SetResizeBounds(MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT)
    local size = Data:Bind().window
    w:SetSize(
        math.max(MIN_WIDTH, math.min(tonumber(size.w) or DEFAULT_WIDTH, MAX_WIDTH)),
        math.max(MIN_HEIGHT, math.min(tonumber(size.h) or DEFAULT_HEIGHT, MAX_HEIGHT))
    )
    w:SetScript("OnDragStart", function(frame)
        local entry = E.Mover.Entry(KEY)
        if not (entry and entry.locked) then
            frame:StartMoving()
        end
    end)
    w:SetScript("OnDragStop", function(frame)
        frame:StopMovingOrSizing()
        frame:SetUserPlaced(false)
        E.Mover.SaveFromFrame(KEY)
    end)
    w:HookScript("OnShow", function()
        w:SetScale(opt("window.scale") or 1)
        self:Layout()
    end)
    w:HookScript("OnHide", function()
        Widgets.CloseMenu()
        module:OnWindowHidden()
    end)
    w:HookScript("OnSizeChanged", function()
        if w:IsShown() then
            -- While the corner is dragged only the panes follow; the rest redraws on release.
            self:Layout(self.sizing ~= nil)
        end
    end)

    -- The corner that resizes it; the top left corner stays put while it's dragged. The size
    -- follows the cursor through its own OnUpdate rather than StartSizing, so the corner stays
    -- under the cursor at any window scale.
    local grip = CreateFrame("Button", nil, w)
    -- Small and in the very corner: the margin under the panes is as thin as the others.
    grip:SetSize(12, 12)
    grip:SetPoint("BOTTOMRIGHT")
    grip:SetFrameLevel(w:GetFrameLevel() + 20)
    grip.mark = grip:CreateTexture(nil, "ARTWORK")
    grip.mark:SetAllPoints()
    grip.mark:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    self.grip = grip
    local function follow()
        local sizing = self.sizing
        if not sizing then
            return
        end
        local x, y = GetCursorPosition()
        local scale = w:GetEffectiveScale()
        local width = math.max(MIN_WIDTH, math.min(x / scale + sizing.dx - sizing.left, MAX_WIDTH))
        local height = math.max(MIN_HEIGHT, math.min(sizing.top - (y / scale - sizing.dy), MAX_HEIGHT))
        width, height = math.floor(width + 0.5), math.floor(height + 0.5)
        if width ~= sizing.width or height ~= sizing.height then
            sizing.width, sizing.height = width, height
            w:SetSize(width, height)
        end
    end
    local function stop()
        if not self.sizing then
            return
        end
        grip:SetScript("OnUpdate", nil)
        self.sizing = nil
        w:SetUserPlaced(false)
        local width, height = math.floor(w:GetWidth() + 0.5), math.floor(w:GetHeight() + 0.5)
        w:SetSize(width, height)
        local saved = Data:Bind().window
        saved.w, saved.h = width, height
        E.Mover.SaveFromFrame(KEY)
        self:Layout()
    end
    grip:SetScript("OnMouseDown", function(_, button)
        if button and button ~= "LeftButton" then
            return
        end
        local left, top, right, bottom = w:GetLeft(), w:GetTop(), w:GetRight(), w:GetBottom()
        if not (left and top and right and bottom) then
            return
        end
        w:ClearAllPoints()
        w:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        local x, y = GetCursorPosition()
        local scale = w:GetEffectiveScale()
        -- Where the cursor grabbed the corner, so the window doesn't jump to it.
        self.sizing = { left = left, top = top, dx = right - x / scale, dy = y / scale - bottom }
        grip:SetScript("OnUpdate", follow)
    end)
    grip:SetScript("OnMouseUp", stop)
    grip:SetScript("OnHide", stop)

    self:BuildHeader(w)
    self:BuildTop(w.body)
    self:BuildQuick(w.body)
    self:BuildToolbar(w.body)
    self:BuildList(w.body)
    self:BuildDetail(w.body)
    self:BuildFilters()

    -- Over the craft buttons, only when there's something to say: a batch being crafted, or how
    -- old the saved recipes shown are.
    self.status = Widgets.Text(self.detail, 12, "muted")
    self.status:SetPoint("BOTTOMLEFT", self.controls, "TOPLEFT", 0, 8)
    self.status:SetPoint("BOTTOMRIGHT", self.controls, "TOPRIGHT", 0, 8)
    self.status:SetJustifyH("RIGHT")
    self.status:SetWordWrap(false)

    function w.onPaint()
        -- No drop shadow unless asked: Eternity's options window has none.
        w.shadow:SetShown(opt("window.shadow") and true or false)
        local accent = Theme.accent
        local radius = math.min(Theme.radius, 6)
        Shape.Paint(self.skillBar.fill.shape, radius, { accent[1], accent[2], accent[3], 0.9 }, nil)
        local track = Theme.colors.track or Theme.colors.line
        Shape.Paint(self.skillBar.shape, radius, track, Theme.colors.line)
        Shape.Paint(self.listPane.shape, math.min(Theme.radius, 6), Theme.colors.surface, Theme.colors.line)
        self.top:Paint()
        self.quick:Paint()
        if w:IsShown() then
            self:Refresh()
        end
    end
    w:Paint()

    self:Register()
    return self
end

--- Registers the window with the Mover (again after the module is enabled again).
function Window:Register()
    E.Mover.Register({
        key = KEY,
        owner = addonName,
        label = L.MOVER,
        frame = self.frame,
        point = "TOPLEFT",
        x = 60,
        y = -110,
        scalable = false,
        openOptions = function()
            E:OpenOptions(addonName)
        end,
    })
end

--- Sizes the panes for the window's width: the list takes about 40%. With quick set it only
--- sizes them (while the corner is dragged); otherwise it redraws the window too.
---@param quick boolean?
function Window:Layout(quick)
    local width = self.frame:GetWidth()
    if E.Secret and E.Secret.Is and E.Secret.Is(width) then
        return
    end
    local listWidth = math.max(240, math.floor((width - PAD * 2) * 0.4))
    self.listPane:SetWidth(listWidth)
    self.search:SetWidth(math.max(140, listWidth - 190))
    -- The scroll areas' content follows their width (as Widgets.Scroll does on OnSizeChanged).
    self.list.child:SetWidth(listWidth - 8 - 12)
    if not quick then
        self:Refresh()
    end
end

-- Drawing ------------------------------------------------------------------------------------

function Window:SelectedRecipe()
    if not self.selected then
        return nil
    end
    for _, recipe in ipairs(self:ViewedRecipes()) do
        if recipe.id == self.selected then
            return recipe
        end
    end
    return nil
end

function Window:ViewedRecipes()
    local snapshot = self.module:ViewedSnapshot()
    return snapshot and snapshot.recipes or {}
end

--- The top categories of a snapshot, in their order: { id, name }.
function Window:TopCategories(snapshot)
    local list, seen = {}, {}
    if not snapshot then
        return list
    end
    for _, recipe in ipairs(snapshot.recipes) do
        local top = Data.TopCategory(snapshot, recipe.cat)
        if top and not seen[top] then
            seen[top] = true
            local info = snapshot.categories[top]
            list[#list + 1] = { id = top, name = info and info.name or L.OTHER, order = info and info.order or 9999 }
        end
    end
    table.sort(list, function(a, b)
        if a.order ~= b.order then
            return a.order < b.order
        end
        return a.name < b.name
    end)
    return list
end

function Window:DrawTabs()
    local module = self.module
    local professions = module:ProfessionList()
    local viewed = module.viewed
    for i, profession in ipairs(professions) do
        local tab = self.tabs[i]
        if not tab then
            tab = Widgets.Button(self.top.child, "", "nav", function(button)
                module:SelectProfession(button.professionID)
            end)
            tab:SetHeight(30)
            tab.icon = tab:CreateTexture(nil, "ARTWORK")
            tab.icon:SetSize(18, 18)
            tab.icon:SetPoint("LEFT", 8, 0)
            tab.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            tab.label:ClearAllPoints()
            tab.label:SetPoint("LEFT", tab.icon, "RIGHT", 6, 0)
            Widgets.AttachTooltip(tab, function(tip, button)
                tip:SetTitle(button.professionName or "")
                if button.professionID == module:OpenID() then
                    tip:AddHint(L.TAB_OPEN)
                elseif module.crafting then
                    tip:AddHint(L.TAB_SAVED_CRAFTING)
                else
                    tip:AddHint(L.TAB_OPENS)
                end
            end, "BOTTOM")
            self.tabs[i] = tab
        end
        tab.professionID = profession.id
        tab.professionName = profession.name
        tab.icon:SetTexture(profession.icon or 134400)
        tab.label:SetText(profession.name or "?")
        tab:SetWidth(tab.label:GetStringWidth() + 44)
        tab:ClearAllPoints()
        if i == 1 then
            tab:SetPoint("LEFT")
        else
            tab:SetPoint("LEFT", self.tabs[i - 1], "RIGHT", 4, 0)
        end
        tab:SetActive(profession.id == viewed)
        tab:Show()
    end
    for i = #professions + 1, #self.tabs do
        self.tabs[i]:Hide()
    end
    local width = 0
    for i = 1, #professions do
        width = width + self.tabs[i]:GetWidth() + (i > 1 and 4 or 0)
    end
    self.top:SetContentWidth(width)
end

function Window:DrawSkill(snapshot)
    local skill, maxSkill = snapshot and snapshot.skill, snapshot and snapshot.maxSkill
    -- The spellbook's rank (GetProfessionInfo) when the trade skill gave none.
    if not (maxSkill and maxSkill > 0) and self.module.viewed then
        for _, profession in ipairs(self.module:ProfessionList()) do
            if profession.id == self.module.viewed and (profession.maxSkill or 0) > 0 then
                skill, maxSkill = profession.skill, profession.maxSkill
            end
        end
    end
    if skill and maxSkill and maxSkill > 0 then
        self.skillBar.text:SetText(skill .. " / " .. maxSkill)
        self.skillBar.ratio = math.min(skill / maxSkill, 1)
        self.skillBar:Show()
        self:PlaceSkillFill()
    else
        self.skillBar.ratio = 0
        self.skillBar:Hide()
    end
end

function Window:DrawList(rows, ctx)
    local showCount = opt("list.showCount")
    local colors = opt("list.difficultyColors")
    for index, data in ipairs(rows) do
        local row = self:Row(index)
        row.data = data
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW)
        row:SetPoint("TOPRIGHT", 0, -(index - 1) * ROW)
        local indent = (data.depth or 0) * INDENT
        if data.kind == "header" then
            row.icon:Hide()
            row.text:ClearAllPoints()
            row.text:SetPoint("LEFT", 6 + indent, 0)
            row.text:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
            row.text:SetText((self.collapsed[data.id] and "+ " or "- ") .. (data.name or ""))
            -- Categories in the text color, slot subgroups muted.
            setColor(row.text, data.depth == 0 and Theme.colors.text or (Theme.colors.textMuted or Theme.colors.text))
            row.right:SetText(tostring(data.count))
        else
            local recipe = data.recipe
            row.icon:Show()
            row.icon:ClearAllPoints()
            row.icon:SetPoint("LEFT", 6 + indent, 0)
            row.icon:SetTexture(recipe.icon or 134400)
            row.text:ClearAllPoints()
            row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
            row.text:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
            row.text:SetText(recipe.name)
            setColor(row.text, colors and DIFFICULTY_COLORS[recipe.diff] or Theme.colors.text)
            local right = ""
            if recipe.cd and recipe.cd > ctx.now then
                right = L.COOLDOWN_SHORT
            elseif showCount then
                local n = ctx.craftable(recipe)
                right = n > 0 and ("[" .. (n >= 999 and "*" or n) .. "]") or ""
            end
            if ctx.favorite(recipe.id) then
                right = "* " .. right
            end
            row.right:SetText(right)
        end
        self:PaintRow(row)
        row:Show()
    end
    for index = #rows + 1, #self.rows do
        self.rows[index]:Hide()
        self.rows[index].data = nil
    end
    self.list:SetContentHeight(#rows * ROW)
end

local function itemLine(item, recipe)
    local parts = {}
    if item then
        if item.class then
            parts[#parts + 1] = ns.ClassName(item.class)
        end
        if item.slot then
            parts[#parts + 1] = ns.SlotName(item.slot)
        end
        local ilvl = item.ilvl or recipe.ilvl
        if ilvl and ilvl > 0 then
            parts[#parts + 1] = L.ILVL:format(ilvl)
        end
        if item.req and item.req > 1 then
            parts[#parts + 1] = L.REQ:format(item.req)
        end
    end
    return table.concat(parts, "  ·  ")
end

function Window:DrawDetail(recipe, ctx, live)
    local module = self.module
    local shown = recipe ~= nil
    for _, piece in ipairs({ self.outputIcon, self.title, self.subtitle, self.star, self.notes, self.reagentTitle }) do
        piece:SetShown(shown)
    end
    self.prices:Hide()
    if not recipe then
        for _, row in ipairs(self.reagentRows) do
            row:Hide()
        end
        self.controls:Hide()
        return
    end
    self.controls:Show()
    local item = Data.Item(recipe.item)
    self.outputIcon.texture:SetTexture(recipe.icon or 134400)
    local made = recipe.max
            and recipe.max > 1
            and (recipe.min == recipe.max and tostring(recipe.max) or (recipe.min .. "-" .. recipe.max))
        or ""
    self.outputIcon.count:SetText(made)
    self.title:SetText(item and item.name or recipe.name)
    setColor(self.title, qualityColor(item and item.quality))
    self.subtitle:SetText(itemLine(item, recipe))
    -- The auction house's star, as Blizzard uses it for favorites.
    self.starIcon:SetAtlas(
        Data:IsFavorite(recipe.id) and "auctionhouse-icon-favorite" or "auctionhouse-icon-favorite-off"
    )

    -- Notes: difficulty, requirements and cooldown.
    local lines = {}
    lines[#lines + 1] = L["DIFFICULTY_" .. string.upper(recipe.diff or "trivial")]
    if recipe.needs then
        local unmet = live and Data.UnmetRequirements(recipe.id)
        local text = L.NEEDS:format(table.concat(recipe.needs, ", "))
        lines[#lines + 1] = unmet and ("|cffff5050" .. text .. "|r") or text
    end
    if recipe.cd and recipe.cd > ctx.now then
        lines[#lines + 1] = L.COOLDOWN:format(SecondsToTime and SecondsToTime(recipe.cd - ctx.now) or "")
    end
    local time = self:TimeText(recipe, ctx.craftable(recipe))
    if time then
        lines[#lines + 1] = "|cffd0d0d0" .. time .. "|r"
    end
    self.notes:SetText(table.concat(lines, "\n"))
    local diffColor = DIFFICULTY_COLORS[recipe.diff] or Theme.colors.text
    setColor(self.notes, diffColor)

    for index, reagent in ipairs(recipe.reagents) do
        local row = self:ReagentRow(index)
        local have = ctx.have(reagent.item)
        local info = Data.Item(reagent.item)
        row.item = reagent.item
        row.icon:SetTexture(C_Item.GetItemIconByID and C_Item.GetItemIconByID(reagent.item) or 134400)
        row.text:SetText(info and info.name or "…")
        row.count:SetText(have .. " / " .. reagent.count)
        setColor(
            row.count,
            have >= reagent.count and (Theme.colors.success or Theme.colors.text) or Theme.colors.danger
        )
        Shape.Paint(row.shape, math.min(Theme.radius, 4), Theme.colors.surface, nil)
        row:Show()
    end
    for index = #recipe.reagents + 1, #self.reagentRows do
        self.reagentRows[index]:Hide()
    end
    self:DrawPrices(recipe)

    -- Craft controls: only for the open profession; a saved one offers to open it. As in
    -- Blizzard's window, a batch being crafted doesn't lock them: only the reagents do.
    for _, button in ipairs({ self.create, self.createAll }) do
        button:SetShown(live)
    end
    self.open:SetShown(not live)
    if live then
        local now = module:CraftableNow(recipe)
        setEnabled(self.create, now > 0)
        setEnabled(self.createAll, now > 0)
        self.createAll.label:SetText(L.CREATE_ALL .. (now > 0 and (" (" .. now .. ")") or ""))
        self.createAll:SetWidth(math.max(90, self.createAll.label:GetStringWidth() + 28))
    else
        local snapshot = module:ViewedSnapshot()
        self.open.label:SetText(L.OPEN:format(snapshot and snapshot.name or ""))
        self.open:SetWidth(math.max(90, self.open.label:GetStringWidth() + 28))
        setEnabled(self.open, not module.crafting)
    end
end

--- Redraws everything from the module's state.
function Window:Refresh()
    if not self.frame:IsShown() then
        return
    end
    local module = self.module
    local snapshot, live = module:ViewedSnapshot(), module:IsViewLive()
    local state = module:FilterState()
    local ctx = module:FilterContext(snapshot)
    ctx.subgroup = Data.Subgroup
    ctx.bySkill = state.sort == "skill"
    self.ctx = ctx
    self:DrawTabs()
    self:SyncQuick()
    self:DrawSkill(snapshot)
    self.frame.title:SetText(snapshot and snapshot.name or L.TITLE)

    local recipes = Filters.Apply(snapshot and snapshot.recipes or {}, state, ctx)
    local rows = Filters.Rows(recipes, snapshot, opt("list.grouping"), ctx, self.collapsed, L.FAVORITES, L.OTHER)
    self:DrawList(rows, ctx)
    local total = snapshot and #snapshot.recipes or 0
    self.countText:SetText(L.SHOWING:format(#recipes, total))
    local active = Filters.ActiveCount(state)
    self.filterButton.label:SetText(active > 0 and L.FILTERS_ON:format(active) or L.FILTERS)
    self.filterButton:SetActive(self.filtersOpen)
    self.filterButton:SetFiltered(active > 0)
    if self.search:GetText() ~= (state.search or "") then
        self.search:SetText(state.search or "")
    end
    self.search:SetFiltered(Filters.Narrowing(state).search)
    if not snapshot then
        self.empty:SetText(L.EMPTY_NO_DATA)
    elseif #recipes == 0 then
        self.empty:SetText(L.EMPTY_FILTERED)
    end
    self.empty:SetShown(not snapshot or #recipes == 0)

    if not self.selected or not self:SelectedRecipe() then
        self.selected = recipes[1] and recipes[1].id or nil
    end
    self.filterPanel:SetShown(self.filtersOpen)
    if self.filtersOpen then
        self:SyncFilterControls()
    end
    self:DrawDetail(self:SelectedRecipe(), ctx, live)

    local status
    if live then
        status = module.crafting and L.STATUS_CRAFTING or ""
    elseif snapshot and snapshot.updated then
        status = L.STATUS_SAVED:format(ns.Ago(time() - snapshot.updated))
    else
        status = ""
    end
    self.status:SetText(status)
end
