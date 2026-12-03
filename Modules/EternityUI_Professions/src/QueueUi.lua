-- EternityUI_Professions: the queue window. The entries (any profession), each with its count and
-- state, the reagents the whole queue still needs, and the "Craft next" button. It's docked to the
-- right side of the professions window (a child of it: same scale, shown and hidden with it, as
-- tall as it), and dragging it moves the professions window.

---@type string, EternityUIProfessionsNamespace
local addonName, ns = ...
local E = EternityUI
local L = ns.L
local Data, Queue = ns.Data, ns.Queue
local Theme, Widgets, Shape = E.Theme, E.Widgets, E.Shape

local WIDTH = 320
local GAP = 6
local ROW = 30
local ENTRY = 40 -- an entry: its recipe and, below, its profession

local STATE_COLORS = {
    ready = "success",
    closed = "textMuted",
    reagents = "danger",
    station = "warning",
    unknown = "textMuted",
}

---@class EternityUIProfessionsQueueWindow
---@field module table
---@field frame table
---@field rows table[]
---@field shoppingRows table[]
---@field showShopping boolean?
local QueueWindow = {}
QueueWindow.__index = QueueWindow
ns.QueueWindow = QueueWindow

local function setEnabled(button, enabled)
    button:SetEnabled(enabled and true or false)
    button:SetAlpha(enabled and 1 or 0.4)
end

--- How much room the docked queue takes to the right of the professions window.
QueueWindow.REACH = WIDTH + GAP

---@param module table
---@param main EternityUIProfessionsWindow the professions window it docks to
---@return EternityUIProfessionsQueueWindow
function QueueWindow.New(module, main)
    local self = setmetatable({ module = module, rows = {}, shoppingRows = {} }, QueueWindow)
    local w = Widgets.Window("EternityUIProfessionsQueue", L.QUEUE_TITLE, true)
    self.frame = w
    w:SetParent(main.frame)
    w:ClearAllPoints()
    w:SetPoint("TOPLEFT", main.frame, "TOPRIGHT", GAP, 0)
    w:SetPoint("BOTTOMLEFT", main.frame, "BOTTOMRIGHT", GAP, 0)
    w:SetWidth(WIDTH)
    w:SetClampedToScreen(false)
    -- Esc is left to the professions window, which hides this one with it.
    w:EnableKeyboard(false)
    w:SetScript("OnKeyDown", nil)
    -- Dragging the queue moves the professions window it's docked to.
    w:SetScript("OnDragStart", function()
        main.frame:GetScript("OnDragStart")(main.frame)
    end)
    w:SetScript("OnDragStop", function()
        main.frame:GetScript("OnDragStop")(main.frame)
    end)
    -- The close button hides it until "Queue" is clicked again.
    w.close:SetScript("OnClick", function()
        module:ShowQueue(false)
    end)
    w:HookScript("OnShow", function()
        w.shadow:SetShown(E.store:Get(addonName, "window.shadow") and true or false)
        self:Refresh()
    end)

    self.toggle = Widgets.Segmented(w.body, { { false, L.QUEUE_ENTRIES }, { true, L.SHOPPING } }, function(value)
        self.showShopping = value
        self:Refresh()
    end)
    self.toggle.buttonHeight = 26
    self.toggle:SetPoint("TOPLEFT", 10, -8)
    self.toggle:SetValue(false)
    self.clear = Widgets.Button(w.body, L.CLEAR, "ghost", function()
        module:ClearQueue()
    end)
    self.clear:SetHeight(26)
    self.clear:SetPoint("TOPRIGHT", -10, -8)

    self.list = Widgets.Scroll(w.body)
    self.list:SetPoint("TOPLEFT", 10, -42)
    self.list:SetPoint("BOTTOMRIGHT", -10, 6)
    self.list.child:SetWidth(WIDTH - 20 - 12)
    self.empty = Widgets.Text(w.body, 13, "muted")
    self.empty:SetPoint("TOP", 0, -70)
    self.empty:SetWidth(WIDTH - 40)

    self.status = Widgets.Text(w.footer, 12, "muted")
    self.status:SetPoint("LEFT", 12, 0)
    self.next = Widgets.Button(w.footer, L.CRAFT_NEXT, "primary", function()
        module:CraftNext()
    end)
    self.next:SetHeight(28)
    self.next:SetPoint("RIGHT", -8, 0)
    self.status:SetPoint("RIGHT", self.next, "LEFT", -8, 0)
    self.status:SetJustifyH("LEFT")

    -- The shadow follows the professions window's option (off by default, as Eternity's options
    -- window): applied now, on every repaint and each time it shows.
    function w.onPaint()
        w.shadow:SetShown(E.store:Get(addonName, "window.shadow") and true or false)
        if w:IsShown() then
            self:Refresh()
        end
    end
    w:Paint()

    return self
end

function QueueWindow:Row(index)
    local row = self.rows[index]
    if row then
        return row
    end
    local module = self.module
    row = CreateFrame("Frame", nil, self.list.child)
    row:SetHeight(ENTRY - 2)
    row:EnableMouse(true)
    row.shape = Shape.New(row)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(20, 20)
    row.icon:SetPoint("LEFT", 4, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local function small(text, onClick)
        local button = Widgets.Button(row, text, "ghost", onClick)
        button:SetSize(22, 22)
        return button
    end
    row.remove = small("×", function()
        module:QueueSetCount(row.index, 0)
    end)
    row.remove:SetPoint("RIGHT", -2, 0)
    row.plus = small("+", function()
        module:QueueSetCount(row.index, row.entry.count + (IsShiftKeyDown() and 10 or 1))
    end)
    row.plus:SetPoint("RIGHT", row.remove, "LEFT", -2, 0)
    row.minus = small("-", function()
        module:QueueSetCount(row.index, row.entry.count - (IsShiftKeyDown() and 10 or 1))
    end)
    row.minus:SetPoint("RIGHT", row.plus, "LEFT", -2, 0)
    row.up = small("^", function()
        module:QueueMove(row.index, -1)
    end)
    row.up:SetPoint("RIGHT", row.minus, "LEFT", -6, 0)
    row.count = Widgets.Text(row, 13, "text")
    row.count:SetPoint("RIGHT", row.up, "LEFT", -6, 0)
    row.text = Widgets.Text(row, 13, "text")
    row.text:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 4)
    row.text:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row.sub = Widgets.Text(row, 11, "muted")
    row.sub:SetPoint("TOPLEFT", row.text, "BOTTOMLEFT", 0, -3)
    row.sub:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
    row.sub:SetJustifyH("LEFT")
    row.sub:SetWordWrap(false)
    row:SetScript("OnEnter", function(frame)
        local recipe = frame.entry and Data:Recipe(frame.entry.recipe)
        GameTooltip:SetOwner(frame, "ANCHOR_LEFT")
        GameTooltip:AddLine(frame.entry and frame.entry.name or "?", 1, 1, 1)
        local _, snapshot = Data:Recipe(frame.entry and frame.entry.recipe or 0)
        if snapshot then
            GameTooltip:AddLine(snapshot.name, 0.7, 0.7, 0.7)
        end
        GameTooltip:AddLine(L["STATE_" .. string.upper(frame.state or "unknown")], 1, 0.82, 0)
        local seconds = Data.CraftTime(frame.entry.recipe)
        if seconds and seconds > 0 then
            GameTooltip:AddLine(
                L.QUEUE_TIME:format(Data.FormatTime(seconds * frame.entry.count, L), frame.entry.count),
                0.85,
                0.85,
                0.85
            )
        end
        for _, reagent in ipairs(recipe and recipe.reagents or {}) do
            local have = Data.Have(reagent.item, "bags")
            local need = reagent.count * frame.entry.count
            local ok = have >= need
            GameTooltip:AddDoubleLine(
                Data.ItemName(reagent.item) or "…",
                have .. " / " .. need,
                0.8,
                0.8,
                0.8,
                ok and 0.4 or 1,
                ok and 0.9 or 0.35,
                ok and 0.5 or 0.35
            )
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    row:SetScript("OnMouseUp", function(frame, mouse)
        -- Shift+click: the recipe's link, as in the recipe list.
        local recipe = mouse == "LeftButton" and frame.entry and Data:Recipe(frame.entry.recipe)
        if recipe then
            ns.ModifiedClick(Data.RecipeLink(recipe), Data.ItemLink(recipe.item))
        end
    end)
    self.rows[index] = row
    return row
end

function QueueWindow:ShoppingRow(index)
    local row = self.shoppingRows[index]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, self.list.child)
    row:SetHeight(ROW - 2)
    row.shape = Shape.New(row)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(20, 20)
    row.icon:SetPoint("LEFT", 4, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.count = Widgets.Text(row, 13, "text")
    row.count:SetPoint("RIGHT", -6, 0)
    row.text = Widgets.Text(row, 13, "text")
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.text:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row:SetScript("OnEnter", function(frame)
        if frame.item then
            GameTooltip:SetOwner(frame, "ANCHOR_LEFT")
            GameTooltip:SetItemByID(frame.item)
            local alts = Data.OnOtherCharacters(frame.item)
            if alts > 0 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddDoubleLine(L.ON_ALTS, tostring(alts), 0.7, 0.7, 0.7, 1, 1, 1)
            end
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    row:SetScript("OnClick", function(frame)
        -- Shift+click: the reagent's link (in chat, or searched at the auction house).
        if frame.item then
            ns.ModifiedClick(Data.ItemLink(frame.item))
        end
    end)
    self.shoppingRows[index] = row
    return row
end

local function place(row, index, height)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -(index - 1) * height)
    row:SetPoint("TOPRIGHT", 0, -(index - 1) * height)
    row:Show()
end

function QueueWindow:Refresh()
    if not self.frame:IsShown() then
        return
    end
    local module = self.module
    local list = module:QueueList()
    local plan = module:Plan()
    local shown
    for _, row in ipairs(self.rows) do
        row:Hide()
    end
    for _, row in ipairs(self.shoppingRows) do
        row:Hide()
    end
    if self.showShopping then
        local all = Queue.Shopping(list, function(id)
            return (Data:Recipe(id))
        end, function(item)
            return Data.Have(item, module:FilterState().source)
        end)
        for index, entry in ipairs(all) do
            local row = self:ShoppingRow(index)
            row.item = entry.item
            row.icon:SetTexture(C_Item.GetItemIconByID and C_Item.GetItemIconByID(entry.item) or 134400)
            row.text:SetText(Data.ItemName(entry.item) or "…")
            row.count:SetText(entry.have .. " / " .. entry.need)
            local c = Theme.RGBA(entry.missing > 0 and "danger" or "success")
            row.count:SetTextColor(c[1], c[2], c[3], 1)
            Shape.Paint(row.shape, math.min(Theme.radius, 4), Theme.colors.surface, nil)
            place(row, index, ROW)
        end
        shown = #all
        self.empty:SetText(L.SHOPPING_EMPTY)
    else
        for index, entry in ipairs(list) do
            local row = self:Row(index)
            local recipe, snapshot = Data:Recipe(entry.recipe)
            row.index, row.entry, row.state = index, entry, plan.states[index]
            row.icon:SetTexture(recipe and recipe.icon or 134400)
            row.text:SetText(entry.name or (recipe and recipe.name) or "?")
            row.sub:SetText(snapshot and snapshot.name or "")
            row.count:SetText("x" .. entry.count)
            local c = Theme.RGBA(STATE_COLORS[row.state or "unknown"] or "text")
            row.count:SetTextColor(c[1], c[2], c[3], 1)
            local active = plan.index == index and (plan.action == "craft" or plan.action == "open")
            local accent = Theme.accent
            Shape.Paint(
                row.shape,
                math.min(Theme.radius, 4),
                active and { accent[1], accent[2], accent[3], 0.2 } or Theme.colors.surface,
                nil
            )
            setEnabled(row.up, index > 1)
            place(row, index, ENTRY)
        end
        shown = #list
        self.empty:SetText(L.QUEUE_EMPTY_HINT)
    end
    self.empty:SetShown(shown == 0)
    self.list:SetContentHeight(shown * (self.showShopping and ROW or ENTRY))
    setEnabled(self.clear, #list > 0)
    local status = #list > 0 and L.QUEUE_SUMMARY:format(#list, Queue.Total(list)) or ""
    -- How long the whole queue takes, from each recipe's cast time.
    local seconds = 0
    for _, entry in ipairs(list) do
        seconds = seconds + (Data.CraftTime(entry.recipe) or 0) * entry.count
    end
    if seconds > 0 then
        status = status .. " · " .. Data.FormatTime(seconds, L)
    end
    self.status:SetText(status)
    self.next.label:SetText(module:PlanLabel(plan))
    self.next:SetWidth(math.max(120, self.next.label:GetStringWidth() + 28))
    setEnabled(self.next, plan.action == "craft" or plan.action == "open")
end
