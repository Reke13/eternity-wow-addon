-- EternityUI_Gear: the window (/gear). Two views:
--   * Sets: the list on the left (the one worn outlined in the accent color) and the selected set
--     on the right: name, icon, its slots (click one to leave it out or take it in, right-click to
--     save it as empty), what's missing and where it is, the key, and with the bank open its items
--     to or from the bank. A new set starts from what is worn.
--   * Events: the sets that go on by themselves (Auto.lua).
-- While ItemRack is loaded a banner offers to bring its sets over and to turn it off.
-- Everything is drawn with the core's widgets; nothing of Blizzard's is touched here.
--
-- Ported from ItemRack Universal 4.60 (public domain) by Gello, Rottenbeer, Roadblock and Bl4ut0.

---@type string, EternityUIGearNamespace
local addonName, ns = ...
local E = EternityUI
local L = ns.L
local Items, Plan, Data, Swap, Auto, Bank, Notify = ns.Items, ns.Plan, ns.Data, ns.Swap, ns.Auto, ns.Bank, ns.Notify
local Theme, Widgets, Shape = E.Theme, E.Widgets, E.Shape

local KEY = addonName .. ".window"
local WIDTH, HEIGHT = 840, 700
local PAD = 12
local LIST_WIDTH = 230
local ROW = 40
local SLOT = 38
local SLOT_STEP = 42

-- The slots around the model, as the character frame lays them out.
local LEFT_SLOTS = { 1, 2, 3, 15, 5, 4, 19, 9 }
local RIGHT_SLOTS = { 10, 6, 7, 8, 11, 12, 13, 14 }
local BOTTOM_SLOTS = { 16, 17, 18, 0 }

-- Icons offered besides the set's own items.
local ICONS = {
    132627,
    "Interface\\Icons\\INV_Chest_Plate06",
    "Interface\\Icons\\INV_Shield_06",
    "Interface\\Icons\\INV_Sword_04",
    "Interface\\Icons\\INV_Staff_08",
    "Interface\\Icons\\Ability_Warrior_DefensiveStance",
    "Interface\\Icons\\Ability_Warrior_OffensiveStance",
    "Interface\\Icons\\Ability_Mount_RidingHorse",
    "Interface\\Icons\\Spell_Holy_HolyBolt",
    "Interface\\Icons\\Spell_Nature_Regeneration",
    "Interface\\Icons\\Spell_Fire_FlameBolt",
    "Interface\\Icons\\Spell_Frost_FrostBolt02",
    "Interface\\Icons\\Spell_Shadow_ShadowBolt",
    "Interface\\Icons\\Trade_Fishing",
    "Interface\\Icons\\INV_Pick_02",
    "Interface\\Icons\\Ability_Rogue_Sprint",
    "Interface\\Icons\\INV_Misc_QuestionMark",
}

---@class EternityUIGearWindow
---@field frame table
---@field module EternityUIGearModule
---@field selected string? the set shown (nil: a new one)
---@field draft table { name, icon, equip, included }
---@field view "sets"|"events"
local Window = {}
Window.__index = Window
ns.Window = Window

local function opt(path)
    return E.store:Get(addonName, path)
end

local function secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local function itemInfo(item)
    local getInfo = C_Item and C_Item.GetItemInfo or _G.GetItemInfo
    local name, quality, icon
    if getInfo then
        local n, _, q, _, _, _, _, _, _, tex = getInfo(Items.ItemString(item))
        name, quality, icon = n, q, tex
    end
    if not icon then
        local getIcon = C_Item and C_Item.GetItemIconByID or _G.GetItemIcon
        icon = getIcon and getIcon(Items.ID(item) or 0)
    end
    return name, quality, icon
end

local function qualityColor(quality)
    local c = type(quality) == "number" and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[quality]
    if c then
        return { c.r, c.g, c.b, 1 }
    end
    return Theme.colors.text
end

local function emptySlotTexture(slot)
    local ok, _, texture = pcall(GetInventorySlotInfo, Items.SLOT_NAMES[slot])
    return ok and texture or nil
end

local function iconButton(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.shape = Shape.New(b)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 2, -2)
    b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    function b:Paint()
        local edge = self.edge or (self:IsMouseOver() and Theme.colors.lineStrong or Theme.colors.line)
        Shape.Paint(self.shape, math.min(Theme.radius, 4), Theme.colors.surface, edge)
    end
    b:HookScript("OnEnter", b.Paint)
    b:HookScript("OnLeave", b.Paint)
    return Widgets.Track(b)
end

-- A small button with an arrow (the theme's font may lack arrow glyphs).
local function arrowButton(parent, direction, onClick)
    local b = Widgets.Button(parent, "", "ghost", onClick)
    b:SetSize(26, 26)
    b.arrow = b:CreateTexture(nil, "ARTWORK")
    b.arrow:SetSize(16, 16)
    b.arrow:SetPoint("CENTER")
    b.arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-Scroll" .. direction .. "-Up")
    return b
end

-- Building ---------------------------------------------------------------------------------------

function Window.New(module)
    local self = setmetatable({ module = module, rows = {}, slots = {}, ruleRows = {}, view = "sets" }, Window)
    local w = Widgets.Window("EternityUIGearWindow", L.TITLE, true)
    self.frame = w
    w:SetSize(WIDTH, HEIGHT)
    w:SetFrameStrata("HIGH")
    w:SetToplevel(true)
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
        if not self.draft then
            self:Select(self.module:Current() or (Data:List()[1] or {}).name)
        end
        self:Refresh()
    end)
    w:HookScript("OnHide", function()
        Widgets.CloseMenu()
        self:StopKeyCapture()
        if self.iconPicker then
            self.iconPicker:Hide()
        end
    end)

    -- The view switch, in the header.
    local tabs = { { "sets", L.TAB_SETS }, { "events", L.TAB_EVENTS }, { "queue", L.TAB_QUEUE } }
    self.tabs = Widgets.Segmented(w.header, tabs, function(value)
        self.view = value
        self:Refresh()
    end)
    self.tabs:SetPoint("RIGHT", w.close, "LEFT", -10, 0)
    self.tabs.buttonHeight = 26
    self.tabs:SetValue("sets")

    self:BuildBanner(w.body)
    self:BuildList(w.body)
    self:BuildEditor(w.body)
    self:BuildEvents(w.body)
    self:BuildQueue(w.body)

    -- Footer: the set worn now and a swap waiting for the end of combat.
    self.status = Widgets.Text(w.footer, 12, "muted")
    self.status:SetPoint("LEFT", PAD, 0)
    self.status:SetPoint("RIGHT", -PAD, 0)
    self.status:SetJustifyH("LEFT")

    function w.onPaint()
        w.shadow:SetShown(opt("window.shadow") and true or false)
        local radius = math.min(Theme.radius, 6)
        Shape.Paint(self.listPane.shape, radius, Theme.colors.surface, Theme.colors.line)
        Shape.Paint(self.grid.shape, radius, Theme.colors.surface, Theme.colors.line)
        Shape.Paint(self.banner.shape, radius, Theme.colors.accentSoft, Theme.accent)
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
        point = "CENTER",
        x = 0,
        y = 40,
        scalable = false,
        openOptions = function()
            E:OpenOptions(addonName)
        end,
    })
end

function Window:BuildBanner(body)
    local banner = CreateFrame("Frame", nil, body)
    banner:SetPoint("TOPLEFT", PAD, -PAD)
    banner:SetPoint("TOPRIGHT", -PAD, -PAD)
    banner:SetHeight(48)
    banner.shape = Shape.New(banner)
    banner.text = Widgets.Text(banner, 12, "text")
    banner.text:SetPoint("LEFT", 12, 0)
    banner.text:SetJustifyH("LEFT")
    banner.off = Widgets.Button(banner, L.ITEMRACK_DISABLE, "ghost", function()
        self.module:DisableItemRack()
        self:Refresh()
    end)
    banner.off:SetHeight(28)
    banner.off:SetPoint("RIGHT", -10, 0)
    banner.import = Widgets.Button(banner, L.IMPORT, "primary", function()
        self.module:ImportItemRack()
        self:Select(self.selected or (Data:List()[1] or {}).name)
    end)
    banner.import:SetHeight(28)
    banner.import:SetPoint("RIGHT", banner.off, "LEFT", -8, 0)
    banner.text:SetPoint("RIGHT", banner.import, "LEFT", -10, 0)
    self.banner = banner
end

function Window:BuildList(body)
    local pane = CreateFrame("Frame", nil, body)
    pane.shape = Shape.New(pane)
    pane:SetWidth(LIST_WIDTH)
    pane:SetPoint("BOTTOMLEFT", PAD, PAD)
    self.listPane = pane
    self.list = Widgets.Scroll(pane)
    self.list:SetPoint("TOPLEFT", 4, -4)
    self.list:SetPoint("BOTTOMRIGHT", -4, 44)
    self.newButton = Widgets.Button(pane, "+ " .. L.NEW_SET, "ghost", function()
        self:Select(nil)
    end)
    self.newButton:SetHeight(30)
    self.newButton:SetPoint("BOTTOMLEFT", 8, 8)
    self.newButton:SetPoint("BOTTOMRIGHT", -8, 8)
end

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
    row.icon:SetSize(30, 30)
    row.icon:SetPoint("LEFT", 6, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.name = Widgets.Text(row, 14, "text")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -1)
    row.name:SetPoint("RIGHT", -8, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.info = Widgets.Text(row, 11, "muted")
    row.info:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, 1)
    row.info:SetPoint("RIGHT", -8, 0)
    row.info:SetJustifyH("LEFT")
    row:SetScript("OnClick", function(r, mouse)
        if mouse == "RightButton" then
            Widgets.Menu(r, {
                {
                    text = L.EQUIP,
                    onClick = function()
                        self.module:Equip(r.setName)
                    end,
                },
                {
                    text = L.UNEQUIP,
                    onClick = function()
                        self.module:Unequip(r.setName)
                    end,
                },
                {
                    text = L.MOVE_UP,
                    onClick = function()
                        Data:Move(r.setName, -1)
                        self.module:SetsChanged()
                    end,
                },
                {
                    text = L.MOVE_DOWN,
                    onClick = function()
                        Data:Move(r.setName, 1)
                        self.module:SetsChanged()
                    end,
                },
            }, 180)
            return
        end
        if IsShiftKeyDown() then
            self.module:Toggle(r.setName)
        else
            self:Select(r.setName)
        end
    end)
    row:SetScript("OnDoubleClick", function(r)
        self.module:Equip(r.setName)
    end)
    row:SetScript("OnEnter", function(r)
        self:PaintRow(r)
        ns.SetTooltip(r, r.setName)
    end)
    row:SetScript("OnLeave", function(r)
        self:PaintRow(r)
        GameTooltip:Hide()
    end)
    self.rows[index] = row
    return row
end

function Window:PaintRow(row)
    local accent = Theme.accent
    local fill
    if row.setName == self.selected then
        fill = { accent[1], accent[2], accent[3], 0.2 }
    elseif row:IsMouseOver() then
        fill = Theme.colors.hover
    end
    local edge = row.setName == self.current and accent or nil
    Shape.Paint(row.shape, math.min(Theme.radius, 5), fill, edge)
end

-- Editor -----------------------------------------------------------------------------------------

-- The handSlotName TryOn wants for weapons.
local HAND = { [16] = "MAINHANDSLOT", [17] = "SECONDARYHANDSLOT" }

--- A slot around the model: the set's item, dimmed when the slot is out of the set, a mark when
--- it's saved empty, and a dot when it isn't what you wear now. Click: the selector; right click:
--- in or out of the set.
function Window:SlotButton(slot, parent)
    local b = iconButton(parent, SLOT)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.slot = slot
    b.empty = b:CreateTexture(nil, "OVERLAY")
    b.empty:SetSize(18, 18)
    b.empty:SetPoint("CENTER")
    b.empty:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
    b.changed = b:CreateTexture(nil, "OVERLAY")
    b.changed:SetSize(8, 8)
    b.changed:SetPoint("TOPRIGHT", -3, -3)
    b.changed:SetColorTexture(1, 0.72, 0.3, 1)
    b:SetScript("OnClick", function(button, mouse)
        local draft = self.draft
        if mouse == "RightButton" then
            draft.included[slot] = not draft.included[slot]
            if draft.included[slot] and draft.equip[slot] == nil then
                local worn = Swap.Equipped() or {}
                draft.equip[slot] = worn[slot] or 0
            end
            draft.dirty = true
            self:HideSlotPicker()
            self:DrawEditor()
        else
            self:ShowSlotPicker(button)
        end
    end)
    -- As in ItemRack: hovering a slot opens the items that fit it; the rows show their tooltips.
    b:HookScript("OnEnter", function(button)
        if self.draft then
            self:ShowSlotPicker(button)
        end
    end)
    self.slots[slot] = b
    return b
end

--- What a slot can hold, for its selector: { item, where } with where "worn", "set", "bags",
--- "other" (worn in the other ring or trinket slot) or "bank". Each copy once.
---@param slot integer
---@return table[]
function Window:SlotChoices(slot)
    local inventory = Swap.Inventory()
    local choices, seen = {}, {}
    local function add(item, where)
        local key = item and not Items.IsEmpty(item) and Items.Key(item)
        if not key or seen[key] then
            return
        end
        seen[key] = true
        choices[#choices + 1] = { item = item, where = where }
    end
    if inventory then
        add(inventory.equipped[slot], "worn")
    end
    local saved = self.draft and self.draft.equip[slot]
    add(saved, "set")
    if inventory then
        for _, entry in ipairs(inventory.bags) do
            if Items.Fits(entry.equipLoc, slot) then
                add(entry.item, "bags")
            end
        end
        for other, item in pairs(inventory.equipped) do
            if other ~= slot and Items.Fits(Swap.EquipLoc(item), slot) then
                add(item, "other")
            end
        end
        for _, entry in ipairs(inventory.bank or {}) do
            if Items.Fits(entry.equipLoc, slot) then
                add(entry.item, "bank")
            end
        end
    end
    return choices
end

local PICK_SIZE = 36
local PICK_GAP = 4
local PICK_COLUMNS = 5
local PICK_MAX = 18

function Window:HideSlotPicker()
    if self.slotPicker then
        self.slotPicker:Hide()
    end
end

--- The selector of a slot: what you wear, the set's item, what's in your bags (and the bank while
--- it's open), and "empty" or "not in the set".
function Window:ShowSlotPicker(button)
    local slot = button.slot
    local picker = self.slotPicker
    if not picker then
        picker = CreateFrame("Frame", nil, UIParent)
        picker:SetFrameStrata("FULLSCREEN_DIALOG")
        picker:SetClampedToScreen(true)
        picker:EnableMouse(true)
        picker:Hide()
        picker.shape = Shape.New(picker)
        function picker.Paint(p)
            Theme.PaintWindow(p.shape)
        end
        Widgets.Track(picker)
        picker.title = Widgets.Text(picker, 13, "text")
        picker.title:SetPoint("TOPLEFT", 10, -8)
        picker.title:SetWordWrap(false)
        picker.rows = {}
        -- Leaving both the slot and the list closes it, as ItemRack's menu does.
        picker:SetScript("OnUpdate", function(p, elapsed)
            if p:IsMouseOver() or (p.owner and p.owner:IsMouseOver()) then
                p.away = 0
            else
                p.away = (p.away or 0) + elapsed
                if p.away > 0.4 then
                    p:Hide()
                end
            end
        end)
        picker:SetScript("OnShow", function(p)
            E.Events.On("GLOBAL_MOUSE_DOWN", p, function()
                if not p:IsMouseOver() and not (p.owner and p.owner:IsMouseOver()) then
                    p:Hide()
                end
            end)
        end)
        picker:SetScript("OnHide", function(p)
            E.Events.Off("GLOBAL_MOUSE_DOWN", p)
        end)
        self.frame:HookScript("OnHide", function()
            picker:Hide()
        end)
        self.slotPicker = picker
    end
    picker.owner = button
    picker:SetScale(self.frame:GetEffectiveScale() / UIParent:GetEffectiveScale())
    picker.title:SetText(ns.SlotLabel(slot))

    local draft = self.draft
    local entries = {}
    for _, choice in ipairs(self:SlotChoices(slot)) do
        if #entries >= PICK_MAX then
            break
        end
        local item = choice.item
        local name, quality, icon = itemInfo(item)
        entries[#entries + 1] = {
            item = item,
            icon = icon,
            text = name or ("#" .. tostring(Items.ID(item))),
            color = qualityColor(quality),
            tag = L["WHERE_PICK_" .. choice.where:upper()],
            selected = draft.included[slot] and Items.Same(draft.equip[slot], item),
            pick = function()
                draft.equip[slot] = item
                draft.included[slot] = true
            end,
        }
    end
    entries[#entries + 1] = {
        icon = emptySlotTexture(slot),
        text = L.PICK_EMPTY,
        tag = "",
        empty = true,
        selected = draft.included[slot] and Items.IsEmpty(draft.equip[slot]),
        pick = function()
            draft.equip[slot] = 0
            draft.included[slot] = true
        end,
    }
    entries[#entries + 1] = {
        icon = emptySlotTexture(slot),
        text = L.PICK_OUT,
        tag = "",
        out = true,
        selected = not draft.included[slot],
        pick = function()
            draft.included[slot] = false
        end,
    }

    -- Icons only, ItemRack style: the edge has the item's quality colour, or the accent when it's
    -- what the set has; the name and where it is are in the tooltip.
    for i, entry in ipairs(entries) do
        local row = picker.rows[i]
        if not row then
            row = iconButton(picker, PICK_SIZE)
            row.mark = row:CreateTexture(nil, "OVERLAY")
            row.mark:SetSize(18, 18)
            row.mark:SetPoint("CENTER")
            row.mark:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
            row.Paint = function(r)
                local edge = r.selected and Theme.accent or r.edge
                if not edge and r:IsMouseOver() then
                    edge = Theme.colors.lineStrong
                end
                local accent = Theme.accent
                local fill = r.selected and { accent[1], accent[2], accent[3], 0.3 } or Theme.colors.surface
                Shape.Paint(r.shape, math.min(Theme.radius, 4), fill, edge or Theme.colors.line)
            end
            row:SetScript("OnEnter", function(r)
                r:Paint()
                GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
                if r.item then
                    GameTooltip:SetHyperlink(Items.ItemString(r.item))
                else
                    GameTooltip:AddLine(r.entry.text, 1, 1, 1)
                end
                if r.entry.tag ~= "" then
                    GameTooltip:AddLine(r.entry.tag, 0.5, 0.8, 1)
                end
                GameTooltip:AddLine(L.SLOT_HINT_RIGHT, 0.6, 0.6, 0.6)
                GameTooltip:Show()
            end)
            row:SetScript("OnLeave", function(r)
                r:Paint()
                GameTooltip:Hide()
            end)
            row:SetScript("OnClick", function(r)
                r.entry.pick()
                self.draft.dirty = true
                picker:Hide()
                self:DrawEditor()
            end)
            picker.rows[i] = row
        end
        row.entry, row.selected, row.item = entry, entry.selected, entry.item
        row.edge = entry.color
        local column, line = (i - 1) % PICK_COLUMNS, math.floor((i - 1) / PICK_COLUMNS)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 8 + column * (PICK_SIZE + PICK_GAP), -28 - line * (PICK_SIZE + PICK_GAP))
        row.icon:SetTexture(entry.icon)
        row.icon:SetDesaturated(entry.out == true)
        row.icon:SetAlpha(entry.out and 0.4 or 1)
        row.mark:SetShown(entry.empty == true)
        row:Paint()
        row:Show()
    end
    for i = #entries + 1, #picker.rows do
        picker.rows[i]:Hide()
    end
    picker.away = 0
    local columns = math.min(#entries, PICK_COLUMNS)
    local lines = math.ceil(#entries / PICK_COLUMNS)
    local width = 16 + columns * (PICK_SIZE + PICK_GAP) - PICK_GAP
    picker:SetSize(math.max(width, picker.title:GetStringWidth() + 20), 36 + lines * (PICK_SIZE + PICK_GAP) - PICK_GAP)
    picker:ClearAllPoints()
    if button.side == "right" then
        picker:SetPoint("TOPRIGHT", button, "TOPLEFT", -6, 0)
    elseif button.side == "bottom" then
        picker:SetPoint("BOTTOM", button, "TOP", 0, 6)
    else
        picker:SetPoint("TOPLEFT", button, "TOPRIGHT", 6, 0)
    end
    picker:Show()
    return entries
end

--- Puts the draft's gear on the model: what the set has, and what you wear in the rest.
function Window:DressModel()
    local model, draft = self.model, self.draft
    if not model or not model.TryOn or not draft then
        return
    end
    local parts = {}
    for _, slot in ipairs(Items.SLOTS) do
        if draft.included[slot] and draft.equip[slot] ~= nil then
            parts[#parts + 1] = slot .. "=" .. tostring(draft.equip[slot])
        end
    end
    local signature = table.concat(parts, ";")
    if signature == model.signature then
        return
    end
    model.signature = signature
    pcall(model.SetUnit, model, "player")
    for _, slot in ipairs(Items.SLOTS) do
        local item = draft.included[slot] and draft.equip[slot]
        if item ~= nil and item ~= false then
            if Items.IsEmpty(item) then
                pcall(model.UndressSlot, model, slot)
            elseif slot ~= 0 then
                pcall(model.TryOn, model, Items.ItemString(item), HAND[slot])
            end
        end
    end
end

function Window:BuildEditor(body)
    local editor = CreateFrame("Frame", nil, body)
    editor:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    self.editor = editor

    self.iconButton = iconButton(editor, 40)
    self.iconButton:SetPoint("TOPLEFT", 0, 0)
    self.iconButton:SetScript("OnClick", function(b)
        self:ShowIconPicker(b)
    end)
    Widgets.AttachTooltip(self.iconButton, function(tip)
        tip:AddHint(L.ICON_HINT)
    end)
    self.name = Widgets.Input(editor, function()
        self:SaveDraft()
    end, L.NAME_HINT)
    self.name:SetPoint("LEFT", self.iconButton, "RIGHT", 10, 0)
    self.name:SetWidth(230)
    self.name:HookScript("OnTextChanged", function(box, user)
        if user and self.draft then
            self.draft.dirty = true
            self:DrawButtons()
        end
    end)
    self.save = Widgets.Button(editor, L.SAVE, "primary", function()
        self:SaveDraft()
    end)
    self.save:SetHeight(30)
    self.save:SetPoint("LEFT", self.name, "RIGHT", 8, 0)
    self.takeWorn = Widgets.Button(editor, L.TAKE_WORN, "ghost", function()
        local worn = Swap.Equipped() or {}
        for slot in pairs(self.draft.included) do
            if self.draft.included[slot] then
                self.draft.equip[slot] = worn[slot] or 0
            end
        end
        self.draft.dirty = true
        self:DrawEditor()
    end)
    self.takeWorn:SetHeight(30)
    self.takeWorn:SetPoint("LEFT", self.save, "RIGHT", 8, 0)

    -- The character in the middle and the slots around it, as on the character frame.
    local doll = CreateFrame("Frame", nil, editor)
    doll:SetPoint("TOPLEFT", self.iconButton, "BOTTOMLEFT", 0, -12)
    doll:SetPoint("RIGHT")
    doll:SetHeight(#LEFT_SLOTS * SLOT_STEP + SLOT_STEP + 10)
    doll.shape = Shape.New(doll)
    for i, slot in ipairs(LEFT_SLOTS) do
        local b = self:SlotButton(slot, doll)
        b.side = "left"
        b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * SLOT_STEP)
    end
    for i, slot in ipairs(RIGHT_SLOTS) do
        local b = self:SlotButton(slot, doll)
        b.side = "right"
        b:SetPoint("TOPRIGHT", -6, -6 - (i - 1) * SLOT_STEP)
    end
    for i, slot in ipairs(BOTTOM_SLOTS) do
        local b = self:SlotButton(slot, doll)
        b.side = "bottom"
        b:SetPoint("BOTTOM", doll, "BOTTOM", (i - (#BOTTOM_SLOTS + 1) / 2) * SLOT_STEP, 6)
    end
    -- The model: the player wearing the set (the rest as worn now). Drag it to turn it.
    local ok, model = pcall(CreateFrame, "DressUpModel", nil, doll)
    if ok and model then
        model:SetPoint("TOPLEFT", SLOT + 16, -6)
        model:SetPoint("BOTTOMRIGHT", -(SLOT + 16), SLOT_STEP + 8)
        model:EnableMouse(true)
        model:SetScript("OnMouseDown", function(m)
            m.dragX = GetCursorPosition()
        end)
        model:SetScript("OnMouseUp", function(m)
            m.dragX = nil
        end)
        model:SetScript("OnUpdate", function(m)
            if m.dragX then
                local x = GetCursorPosition()
                if not secret(x) then
                    m:SetFacing((m:GetFacing() or 0) + (x - m.dragX) * 0.02)
                    m.dragX = x
                end
            end
        end)
        self.model = model
    end
    self.grid = doll

    -- Actions on the saved set.
    -- The set's helm and cloak, and whether the menus show it.
    local looks = CreateFrame("Frame", nil, editor)
    looks:SetPoint("TOPLEFT", doll, "BOTTOMLEFT", 0, -6)
    looks:SetPoint("RIGHT")
    looks:SetHeight(28)
    local function cycle(key, values, anchor)
        local b = Widgets.Button(looks, "", "ghost", function()
            local draft = self.draft
            local now = draft[key]
            for i, v in ipairs(values) do
                if v == now then
                    draft[key] = values[i % #values + 1]
                    break
                end
            end
            draft.dirty = true
            self:DrawEditor()
        end)
        b:SetHeight(26)
        b:SetWidth(170)
        if anchor then
            b:SetPoint("LEFT", anchor, "RIGHT", 8, 0)
        else
            b:SetPoint("LEFT")
        end
        return b
    end
    -- "keep" stands for nil (the set leaves it as it is).
    self.helm = cycle("helm", { "keep", true, false })
    self.cloak = cycle("cloak", { "keep", true, false }, self.helm)
    self.hidden = cycle("hidden", { false, true }, self.cloak)

    local actions = CreateFrame("Frame", nil, editor)
    actions:SetPoint("TOPLEFT", looks, "BOTTOMLEFT", 0, -8)
    actions:SetPoint("RIGHT")
    actions:SetHeight(30)
    self.equip = Widgets.Button(actions, L.EQUIP, "primary", function()
        self.module:Equip(self.selected)
    end)
    self.equip:SetHeight(30)
    self.equip:SetPoint("LEFT")
    self.unequip = Widgets.Button(actions, L.UNEQUIP, "ghost", function()
        self.module:Unequip(self.selected)
    end)
    self.unequip:SetHeight(30)
    self.unequip:SetPoint("LEFT", self.equip, "RIGHT", 8, 0)
    self.key = Widgets.Button(actions, L.KEY_NONE, "ghost", function() end)
    self.key:SetHeight(30)
    self.key:SetWidth(150)
    self.key:SetPoint("LEFT", self.unequip, "RIGHT", 8, 0)
    self.key:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    self.key:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then
            self:SetKey(nil)
        else
            self:StartKeyCapture()
        end
    end)
    self.key:SetScript("OnKeyDown", function(_, key)
        self:OnCaptureKey(key)
    end)
    self.delete = Widgets.Button(actions, L.DELETE, "danger", function()
        if self.selected then
            if self.confirmDelete == self.selected then
                self.module:Delete(self.selected)
                self.confirmDelete = nil
                self:Select((Data:List()[1] or {}).name)
            else
                self.confirmDelete = self.selected
                self:DrawButtons()
            end
        end
    end)
    self.delete:SetHeight(30)
    self.delete:SetPoint("RIGHT")

    -- The bank, while it's open.
    local bankRow = CreateFrame("Frame", nil, editor)
    bankRow:SetPoint("TOPLEFT", actions, "BOTTOMLEFT", 0, -8)
    bankRow:SetPoint("RIGHT")
    bankRow:SetHeight(30)
    self.toBank = Widgets.Button(bankRow, L.TO_BANK, "ghost", function()
        Bank.Move(self.selected, "to")
    end)
    self.toBank:SetHeight(30)
    self.toBank:SetPoint("LEFT")
    self.fromBank = Widgets.Button(bankRow, L.FROM_BANK, "ghost", function()
        Bank.Move(self.selected, "from")
    end)
    self.fromBank:SetHeight(30)
    self.fromBank:SetPoint("LEFT", self.toBank, "RIGHT", 8, 0)
    self.bankRow = bankRow

    -- What the set needs and isn't carried.
    self.missing = Widgets.Text(editor, 12, "muted")
    self.missing:SetPoint("TOPLEFT", actions, "BOTTOMLEFT", 0, -46)
    self.missing:SetPoint("RIGHT")
    self.missing:SetJustifyH("LEFT")
    self.missing:SetJustifyV("TOP")
end

local ICON_COLUMNS, ICON_ROWS, ICON_SIZE = 8, 6, 34

-- Every icon a macro can have, as ItemRack offers: items first, then spells. A file ID or a name
-- under Interface\Icons.
local function gameIcons(into, seen)
    for _, getter in ipairs({ _G.GetMacroItemIcons, _G.GetMacroIcons }) do
        local list = {}
        if getter then
            pcall(getter, list)
        end
        for _, texture in ipairs(list) do
            local icon = tonumber(texture) or ("Interface\\Icons\\" .. tostring(texture))
            if not seen[icon] then
                seen[icon] = true
                into[#into + 1] = icon
            end
        end
    end
end

--- The set's icon: its items first, then the usual ones, then every icon in the game, by pages.
function Window:ShowIconPicker(anchor)
    local picker = self.iconPicker
    if not picker then
        picker = CreateFrame("Frame", nil, UIParent)
        picker:SetFrameStrata("FULLSCREEN_DIALOG")
        picker:SetClampedToScreen(true)
        picker:EnableMouse(true)
        picker:EnableMouseWheel(true)
        picker.shape = Shape.New(picker)
        function picker.Paint(p)
            Theme.PaintWindow(p.shape)
        end
        Widgets.Track(picker)
        picker.buttons = {}
        for i = 1, ICON_COLUMNS * ICON_ROWS do
            local b = iconButton(picker, ICON_SIZE)
            b:SetPoint(
                "TOPLEFT",
                8 + ((i - 1) % ICON_COLUMNS) * (ICON_SIZE + 4),
                -8 - math.floor((i - 1) / ICON_COLUMNS) * (ICON_SIZE + 4)
            )
            b:SetScript("OnClick", function(button)
                self.draft.icon = button.value
                self.draft.dirty = true
                picker:Hide()
                self:DrawEditor()
            end)
            picker.buttons[i] = b
        end
        picker.prev = arrowButton(picker, "Up", function()
            picker:Turn(-1)
        end)
        picker.prev:SetPoint("BOTTOMLEFT", 8, 6)
        picker.next = arrowButton(picker, "Down", function()
            picker:Turn(1)
        end)
        picker.next:SetPoint("BOTTOMRIGHT", -8, 6)
        picker.pageText = Widgets.Text(picker, 12, "muted")
        picker.pageText:SetPoint("BOTTOM", 0, 12)
        picker.pageText:SetWordWrap(false)
        function picker.Pages(p)
            return math.max(1, math.ceil(#p.icons / (ICON_COLUMNS * ICON_ROWS)))
        end
        function picker.Turn(p, delta)
            p.page = math.min(p:Pages(), math.max(1, p.page + delta))
            p:Draw()
        end
        function picker.Draw(p)
            local first = (p.page - 1) * ICON_COLUMNS * ICON_ROWS
            for i, b in ipairs(p.buttons) do
                local icon = p.icons[first + i]
                b.value = icon
                b.icon:SetTexture(icon)
                b.edge = icon ~= nil and icon == self.draft.icon and Theme.accent or nil
                b:Paint()
                b:SetShown(icon ~= nil)
            end
            p.pageText:SetText(p.page .. " / " .. p:Pages())
            p.prev:SetEnabled(p.page > 1)
            p.next:SetEnabled(p.page < p:Pages())
        end
        picker:SetScript("OnMouseWheel", function(p, delta)
            p:Turn(-delta)
        end)
        picker:SetScript("OnShow", function(p)
            p:SetScale(self.frame:GetEffectiveScale() / UIParent:GetEffectiveScale())
            E.Events.On("GLOBAL_MOUSE_DOWN", p, function()
                if not p:IsMouseOver() and not (p.anchor and p.anchor:IsMouseOver()) then
                    p:Hide()
                end
            end)
        end)
        picker:SetScript("OnHide", function(p)
            E.Events.Off("GLOBAL_MOUSE_DOWN", p)
            -- The game's list is long: let it go until the next time.
            p.icons = {}
        end)
        picker:SetSize(16 + ICON_COLUMNS * (ICON_SIZE + 4) - 4, 48 + ICON_ROWS * (ICON_SIZE + 4) - 4)
        self.iconPicker = picker
    end
    local icons, seen = {}, {}
    for _, slot in ipairs(Items.SLOTS) do
        local item = self.draft.equip[slot]
        if item and not Items.IsEmpty(item) then
            local _, _, icon = itemInfo(item)
            if icon and not seen[icon] then
                seen[icon] = true
                icons[#icons + 1] = icon
            end
        end
    end
    for _, icon in ipairs(ICONS) do
        if not seen[icon] then
            seen[icon] = true
            icons[#icons + 1] = icon
        end
    end
    gameIcons(icons, seen)
    picker.icons, picker.page, picker.anchor = icons, 1, anchor
    picker:ClearAllPoints()
    picker:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)
    picker:Show()
    picker:Draw()
    return icons
end

-- Keys --------------------------------------------------------------------------------------------

local MODIFIERS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true }

function Window:StartKeyCapture()
    if not self.selected or InCombatLockdown() then
        return
    end
    self.capturing = true
    self.key.label:SetText(L.KEY_PRESS)
    self.key:EnableKeyboard(true)
    self.key:SetPropagateKeyboardInput(false)
end

function Window:StopKeyCapture()
    if not self.capturing then
        return
    end
    self.capturing = false
    self.key:EnableKeyboard(false)
    self:DrawButtons()
end

function Window:OnCaptureKey(key)
    if MODIFIERS[key] then
        return
    end
    if key ~= "ESCAPE" then
        local combo = (IsAltKeyDown() and "ALT-" or "")
            .. (IsControlKeyDown() and "CTRL-" or "")
            .. (IsShiftKeyDown() and "SHIFT-" or "")
            .. key
        self:SetKey(combo)
    end
    self:StopKeyCapture()
end

---@param key string?
function Window:SetKey(key)
    local set = self.selected and Data:Get(self.selected)
    if not set then
        return
    end
    if key then
        -- One key, one set.
        local owner = ns.Keys.Owner(key)
        if owner and owner ~= self.selected then
            Data:Get(owner).key = nil
        end
        local action = GetBindingAction(key)
        if action and action ~= "" then
            ns.Print(L.KEY_OVER:format(GetBindingText(key), _G["BINDING_NAME_" .. action] or action))
        end
    end
    set.key = key
    self.module:SetsChanged()
end

-- Selecting and saving ---------------------------------------------------------------------------

--- Shows a set in the editor (nil: a new set from what is worn).
---@param name string?
function Window:Select(name)
    self:StopKeyCapture()
    self:HideSlotPicker()
    self.confirmDelete = nil
    local set = name and Data:Get(name)
    local draft = { equip = {}, included = {}, helm = "keep", cloak = "keep", hidden = false }
    if set then
        draft.name = name
        draft.icon = set.icon
        if set.helm ~= nil then
            draft.helm = set.helm
        end
        if set.cloak ~= nil then
            draft.cloak = set.cloak
        end
        draft.hidden = set.hidden and true or false
        for slot, item in pairs(set.equip) do
            draft.equip[slot] = item
            draft.included[slot] = true
        end
        self.selected = name
    else
        self.selected = nil
        draft.name = ""
        local worn = Swap.Equipped() or {}
        for _, slot in ipairs(Items.SLOTS) do
            draft.equip[slot] = worn[slot] or 0
            -- An empty shirt, tabard or ammo slot isn't taken in by default.
            draft.included[slot] = worn[slot] ~= nil or (slot ~= 0 and slot ~= 4 and slot ~= 19)
        end
        local _, _, icon = itemInfo(draft.equip[5] or 0)
        draft.icon = draft.equip[5] and icon or ns.DEFAULT_ICON
    end
    self.draft = draft
    self.view = "sets"
    self.tabs:SetValue("sets")
    self:Refresh()
end

function Window:SaveDraft()
    local draft = self.draft
    local name = Data.CleanName(self.name:GetText())
    if not name then
        ns.Print(L.NAME_NEEDED)
        return
    end
    if Data:Get(name) and name ~= self.selected then
        ns.Print(L.NAME_TAKEN:format(name))
        return
    end
    if self.selected and name ~= self.selected then
        self.module:Rename(self.selected, name)
    end
    local equip = {}
    for slot, on in pairs(draft.included) do
        if on and draft.equip[slot] ~= nil then
            equip[slot] = draft.equip[slot]
        end
    end
    if not next(equip) then
        ns.Print(L.SLOTS_NEEDED)
        return
    end
    local set = Data:Save(name, equip, draft.icon)
    if set then
        set.helm = draft.helm ~= "keep" and draft.helm or nil
        set.cloak = draft.cloak ~= "keep" and draft.cloak or nil
        set.hidden = draft.hidden or nil
    end
    self.module:Mirror(name)
    self.module:SetsChanged()
    self.name:ClearFocus()
    self:Select(name)
end

-- Drawing ------------------------------------------------------------------------------------------

function Window:Layout()
    local top = self.bannerShown and (PAD + 48 + 8) or PAD
    self.listPane:SetPoint("TOPLEFT", PAD, -top)
    self.editor:SetPoint("TOPLEFT", PAD + LIST_WIDTH + 16, -top)
    self.events:SetPoint("TOPLEFT", PAD, -top)
    self.queue:SetPoint("TOPLEFT", PAD, -top)
end

function Window:DrawBanner()
    local module = self.module
    local loaded = module:ItemRackLoaded()
    local char = Data:Char()
    local shown = loaded and true or false
    self.banner:SetShown(shown)
    if shown then
        self.banner.text:SetText(char.imported and L.BANNER_IMPORTED or L.BANNER_ITEMRACK)
    end
    self.bannerShown = shown
end

function Window:DrawList()
    local list = Data:List()
    for i, entry in ipairs(list) do
        local row = self:Row(i)
        row.setName = entry.name
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -(i - 1) * (ROW + 2))
        row:SetPoint("RIGHT", self.list.child, "RIGHT")
        row.icon:SetTexture(entry.set.icon or ns.DEFAULT_ICON)
        row.name:SetText(entry.name)
        row:SetAlpha(entry.set.hidden and 0.6 or 1)
        local worn = Swap.Equipped() or {}
        local have, total = Plan.Count(entry.set.equip, worn)
        local info = L.ROW_WORN:format(have, total)
        if entry.set.key then
            info = info .. "  ·  " .. GetBindingText(entry.set.key)
        end
        if Swap.queued and Swap.queued.name == entry.name then
            info = info .. "  ·  " .. L.ROW_QUEUED
        end
        row.info:SetText(info)
        self:PaintRow(row)
        row:Show()
    end
    for i = #list + 1, #self.rows do
        self.rows[i]:Hide()
    end
    self.list:SetContentHeight(math.max(#list * (ROW + 2), 1))
end

function Window:DrawButtons()
    local saved = self.selected ~= nil
    local function enable(button, on)
        button:SetEnabled(on and true or false)
        button:SetAlpha(on and 1 or 0.4)
    end
    enable(self.equip, saved)
    enable(self.unequip, saved and Data:Char().before[self.selected] ~= nil)
    enable(self.key, saved and not InCombatLockdown())
    enable(self.delete, saved)
    enable(self.save, (self.draft and self.draft.dirty) or not saved)
    self.delete.label:SetText(self.confirmDelete and self.confirmDelete == self.selected and L.DELETE_SURE or L.DELETE)
    if not self.capturing then
        local set = saved and Data:Get(self.selected)
        self.key.label:SetText(set and set.key and L.KEY_IS:format(GetBindingText(set.key)) or L.KEY_NONE)
    end
    local bankOpen = Swap.bankOpen and saved
    self.bankRow:SetShown(bankOpen and true or false)
    if bankOpen then
        local inBags, inBank = Bank.Counts(self.selected)
        self.toBank.label:SetText(L.TO_BANK .. " (" .. inBags .. ")")
        self.fromBank.label:SetText(L.FROM_BANK .. " (" .. inBank .. ")")
        enable(self.toBank, inBags > 0)
        enable(self.fromBank, inBank > 0)
    end
end

function Window:DrawEditor()
    local draft = self.draft
    if not draft then
        return
    end
    if not self.name:HasFocus() then
        self.name:SetText(draft.name or "")
    end
    self.iconButton.icon:SetTexture(draft.icon or ns.DEFAULT_ICON)
    local worn = Swap.Equipped() or {}
    for slot, b in pairs(self.slots) do
        local included = draft.included[slot]
        local item = draft.equip[slot]
        local icon, quality
        if included and item ~= nil and not Items.IsEmpty(item) then
            local _
            _, quality, icon = itemInfo(item)
        end
        b.icon:SetTexture(icon or emptySlotTexture(slot))
        b.icon:SetDesaturated(not included)
        b:SetAlpha(included and 1 or 0.4)
        b.empty:SetShown(included and item ~= nil and Items.IsEmpty(item))
        -- What will change when the set goes on.
        local changed = false
        if included and item ~= nil and self.selected then
            changed = not (Items.IsEmpty(item) and not worn[slot] or Items.Same(item, worn[slot]))
        end
        b.changed:SetShown(changed)
        b.edge = icon and quality and qualityColor(quality) or nil
        b:Paint()
    end
    self:DressModel()
    self:DrawLooks()
    self:DrawButtons()
    self:DrawMissing()
end

local function lookText(label, value)
    if value == true then
        return label .. ": " .. L.LOOK_SHOW
    elseif value == false then
        return label .. ": " .. L.LOOK_HIDE
    end
    return label .. ": " .. L.LOOK_KEEP
end

--- The helm, cloak and hidden switches of the set shown.
function Window:DrawLooks()
    local draft = self.draft
    self.helm.label:SetText(lookText(L.HELM, draft.helm))
    self.cloak.label:SetText(lookText(L.CLOAK, draft.cloak))
    self.hidden.label:SetText(draft.hidden and L.HIDDEN_YES or L.HIDDEN_NO)
end

--- What the shown set needs and the character doesn't carry, with where it is.
function Window:DrawMissing()
    local set = self.selected and Data:Get(self.selected)
    local inventory = set and Swap.Inventory()
    if not inventory then
        self.missing:SetText("")
        return
    end
    local _, missing = Plan.Build(set.equip, inventory)
    local real = {}
    for _, entry in ipairs(missing) do
        if entry.where ~= "space" then
            real[#real + 1] = entry
        end
    end
    if #real == 0 then
        self.missing:SetText(L.ALL_CARRIED)
        return
    end
    local lines = { L.MISSING_COUNT:format(#real) }
    for i, line in ipairs(Notify.MissingLines(real)) do
        if i > 5 then
            lines[#lines + 1] = L.MORE:format(#real - 5)
            break
        end
        lines[#lines + 1] = "  " .. line
    end
    self.missing:SetText(table.concat(lines, "\n"))
end

-- Events view --------------------------------------------------------------------------------------

function Window:BuildEvents(body)
    local view = CreateFrame("Frame", nil, body)
    view:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    view:Hide()
    self.events = view

    self.eventsToggle = Widgets.Toggle(view, function(value)
        Data:Char().eventsOn = value
        Auto:Refresh()
        self:Refresh()
    end)
    self.eventsToggle:SetPoint("TOPLEFT", 0, -4)
    local label = Widgets.Text(view, 14, "text")
    label:SetPoint("LEFT", self.eventsToggle, "RIGHT", 10, 0)
    label:SetText(L.EVENTS_ON)
    self.eventsHint = Widgets.Text(view, 12, "muted")
    self.eventsHint:SetPoint("TOPLEFT", self.eventsToggle, "BOTTOMLEFT", 0, -10)
    self.eventsHint:SetPoint("RIGHT")
    self.eventsHint:SetJustifyH("LEFT")

    self.ruleList = Widgets.Scroll(view)
    self.ruleList:SetPoint("TOPLEFT", self.eventsToggle, "BOTTOMLEFT", 0, -60)
    self.ruleList:SetPoint("BOTTOMRIGHT", 0, 90)

    -- Adding a rule.
    local add = CreateFrame("Frame", nil, view)
    add:SetPoint("BOTTOMLEFT")
    add:SetPoint("BOTTOMRIGHT")
    add:SetHeight(80)
    local addLabel = Widgets.Text(add, 12, "muted")
    addLabel:SetPoint("TOPLEFT")
    addLabel:SetText(L.ADD_RULE)
    local x = 0
    local function addButton(text, make)
        local b = Widgets.Button(add, text, "ghost", function()
            local first = Data:List()[1]
            if not first then
                ns.Print(L.SLOTS_NEEDED)
                return
            end
            local rule = make()
            if rule then
                rule.set = first.name
                rule.on = true
                local rules = Data:Char().events
                rules[#rules + 1] = rule
                Auto:Refresh()
                self:Refresh()
            end
        end)
        b:SetHeight(28)
        b:SetPoint("TOPLEFT", x, -20)
        x = x + b:GetWidth() + 6
        return b
    end
    addButton(L.RULE_MOUNTED, function()
        return { type = "mounted" }
    end)
    addButton(L.RULE_SWIM, function()
        return { type = "swim" }
    end)
    addButton(L.RULE_ZONE_HERE, function()
        local zone = GetRealZoneText and GetRealZoneText()
        if type(zone) ~= "string" or secret(zone) or zone == "" then
            return nil
        end
        return { type = "zone", zones = { [zone] = true } }
    end)
    addButton(L.RULE_STANCE_HERE, function()
        local form, name = Auto.Form()
        if form == nil then
            return nil
        end
        -- Forms past the first ones move with talents: the name is kept to say which it was.
        return { type = "stance", stance = form, stanceName = form == 0 and L.RULE_NO_FORM or name }
    end)
    addButton(L.RULE_SPEC:format(1), function()
        return { type = "spec", spec = 1 }
    end)
    addButton(L.RULE_SPEC:format(2), function()
        return { type = "spec", spec = 2 }
    end)
    self.buffInput = Widgets.Input(add, function(text)
        text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
        local first = Data:List()[1]
        if text ~= "" and first then
            local rules = Data:Char().events
            rules[#rules + 1] = { type = "buff", buff = text, set = first.name, on = true }
            self.buffInput:SetText("")
            self.buffInput:ClearFocus()
            Auto:Refresh()
            self:Refresh()
        end
    end, L.RULE_BUFF_HINT)
    self.buffInput:SetPoint("TOPLEFT", 0, -52)
    self.buffInput:SetWidth(320)
end

function Window:RuleRow(index)
    local row = self.ruleRows[index]
    if row then
        return row
    end
    row = CreateFrame("Frame", nil, self.ruleList.child)
    row:SetHeight(36)
    row.shape = Shape.New(row)
    row.toggle = Widgets.Toggle(row, function(value)
        row.rule.on = value
        Auto:Refresh()
    end)
    row.toggle:SetPoint("LEFT", 8, 0)
    row.text = Widgets.Text(row, 13, "text")
    row.text:SetPoint("LEFT", row.toggle, "RIGHT", 10, 0)
    row.text:SetWidth(260)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row.set = Widgets.Button(row, "", "ghost", function(b)
        local entries = {}
        for _, entry in ipairs(Data:List()) do
            entries[#entries + 1] = {
                text = entry.name,
                onClick = function()
                    row.rule.set = entry.name
                    Auto:Refresh()
                    self:Refresh()
                end,
            }
        end
        Widgets.Menu(b, entries, 200)
    end)
    row.set:SetHeight(26)
    row.set:SetWidth(180)
    row.set:SetPoint("LEFT", row.text, "RIGHT", 10, 0)
    row.remove = Widgets.Button(row, "×", "ghost", function()
        local rules = Data:Char().events
        for i, rule in ipairs(rules) do
            if rule == row.rule then
                table.remove(rules, i)
                break
            end
        end
        Auto:Refresh()
        self:Refresh()
    end)
    row.remove:SetSize(26, 26)
    row.remove:SetPoint("RIGHT", -8, 0)
    row.down = arrowButton(row, "Down", function()
        self:MoveRule(row.rule, 1)
    end)
    row.down:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
    row.up = arrowButton(row, "Up", function()
        self:MoveRule(row.rule, -1)
    end)
    row.up:SetPoint("RIGHT", row.down, "LEFT", -4, 0)
    function row.Paint(r)
        Shape.Paint(r.shape, math.min(Theme.radius, 5), Theme.colors.surface, Theme.colors.line)
    end
    Widgets.Track(row)
    self.ruleRows[index] = row
    return row
end

function Window:MoveRule(rule, delta)
    local rules = Data:Char().events
    for i, r in ipairs(rules) do
        if r == rule then
            local j = i + delta
            if j >= 1 and j <= #rules then
                rules[i], rules[j] = rules[j], rules[i]
            end
            break
        end
    end
    Auto:Refresh()
    self:Refresh()
end

function Window:DrawEvents()
    local char = Data:Char()
    self.eventsToggle:SetValue(char.eventsOn)
    self.eventsHint:SetText(self.module:Paused() and L.EVENTS_PAUSED or L.EVENTS_HINT)
    local rules = char.events
    for i, rule in ipairs(rules) do
        local row = self:RuleRow(i)
        row.rule = rule
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -(i - 1) * 40)
        row:SetPoint("RIGHT", self.ruleList.child, "RIGHT")
        row.toggle:SetValue(rule.on)
        row.text:SetText(Auto.Describe(rule))
        row.set.label:SetText(rule.set or "—")
        row:SetAlpha(Data:Get(rule.set) and 1 or 0.5)
        row:Show()
    end
    for i = #rules + 1, #self.ruleRows do
        self.ruleRows[i]:Hide()
    end
    self.ruleList:SetContentHeight(math.max(#rules * 40, 1))
end

-- Trinket queue view ---------------------------------------------------------------------------------

local QUEUE_ROW = 58

local function cooldownText(item)
    local id = Items.ID(item)
    local get = C_Container and C_Container.GetItemCooldown or _G.GetItemCooldown
    if not id or not get then
        return ""
    end
    local start, duration = get(id)
    if secret(start) or secret(duration) or type(start) ~= "number" or type(duration) ~= "number" then
        return ""
    end
    local left = duration > 0 and (start + duration - GetTime()) or 0
    if left <= 0 then
        return L.QUEUE_READY
    end
    if left >= 60 then
        return string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60))
    end
    return string.format("%ds", math.ceil(left))
end

local function setDelay(entry, text)
    local n = tonumber(text)
    entry.delay = n and n > 0 and math.min(n, 600) or nil
end

function Window:BuildQueue(body)
    local view = CreateFrame("Frame", nil, body)
    view:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    view:Hide()
    self.queue = view
    self.queueRows = { [13] = {}, [14] = {} }

    self.queueToggle = Widgets.Toggle(view, function(value)
        ns.Queue.Data().on = value
        ns.Queue:Refresh()
        self:Refresh()
    end)
    self.queueToggle:SetPoint("TOPLEFT", 0, -4)
    local label = Widgets.Text(view, 14, "text")
    label:SetPoint("LEFT", self.queueToggle, "RIGHT", 10, 0)
    label:SetText(L.QUEUE_ON)
    self.queueHint = Widgets.Text(view, 12, "muted")
    self.queueHint:SetPoint("TOPLEFT", self.queueToggle, "BOTTOMLEFT", 0, -10)
    self.queueHint:SetPoint("RIGHT")
    self.queueHint:SetJustifyH("LEFT")

    self.queueColumns = {}
    for i, slot in ipairs(ns.Queue.SLOTS) do
        local col = CreateFrame("Frame", nil, view)
        col:SetPoint("TOP", self.queueToggle, "BOTTOM", 0, -70)
        col:SetPoint("BOTTOM")
        if i == 1 then
            col:SetPoint("LEFT")
            col:SetPoint("RIGHT", view, "CENTER", -8, 0)
        else
            col:SetPoint("LEFT", view, "CENTER", 8, 0)
            col:SetPoint("RIGHT")
        end
        col.toggle = Widgets.Toggle(col, function(value)
            ns.Queue.Data()[slot].on = value
            ns.Queue:Refresh()
        end)
        col.toggle:SetPoint("TOPLEFT")
        col.title = Widgets.Text(col, 14, "text")
        col.title:SetPoint("LEFT", col.toggle, "RIGHT", 10, 0)
        col.title:SetText(ns.SlotLabel(slot))
        col.list = Widgets.Scroll(col)
        col.list:SetPoint("TOPLEFT", 0, -32)
        col.list:SetPoint("BOTTOMRIGHT", 0, 40)
        col.add = Widgets.Button(col, "+ " .. L.QUEUE_ADD, "ghost", function() end)
        col.add:SetScript("OnClick", function(b)
            self:ShowTrinketMenu(b, slot)
        end)
        col.add:SetHeight(30)
        col.add:SetPoint("BOTTOMLEFT")
        col.add:SetPoint("BOTTOMRIGHT")
        self.queueColumns[slot] = col
    end

    -- Cooldowns count down while the view is open.
    local elapsed = 0
    view:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 1 then
            elapsed = 0
            self:DrawQueueTimes()
        end
    end)
end

--- Trinkets carried or worn that the slot's list doesn't have yet.
function Window:ShowTrinketMenu(anchor, slot)
    local inventory = Swap.Inventory()
    if not inventory then
        return
    end
    local list = ns.Queue.Data()[slot].items
    local found, entries = {}, {}
    local function offer(item)
        local key = item and Items.Key(item)
        if not key or found[key] or ns.Queue.IndexOf(list, item) then
            return
        end
        found[key] = true
        local name = itemInfo(item)
        entries[#entries + 1] = {
            text = name or ("#" .. tostring(Items.ID(item))),
            onClick = function()
                list[#list + 1] = { item = item }
                ns.Queue:Refresh()
                self:Refresh()
            end,
        }
    end
    offer(inventory.equipped[13])
    offer(inventory.equipped[14])
    for _, entry in ipairs(inventory.bags) do
        if entry.equipLoc == "INVTYPE_TRINKET" then
            offer(entry.item)
        end
    end
    if #entries == 0 then
        entries[1] = { text = L.QUEUE_NONE, onClick = function() end }
    end
    Widgets.Menu(anchor, entries, 240)
end

function Window:QueueRow(slot, index)
    local rows = self.queueRows[slot]
    local row = rows[index]
    if row then
        return row
    end
    local col = self.queueColumns[slot]
    row = CreateFrame("Frame", nil, col.list.child)
    row:SetHeight(QUEUE_ROW - 4)
    row.shape = Shape.New(row)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(26, 26)
    row.icon:SetPoint("TOPLEFT", 6, -4)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.remove = Widgets.Button(row, "×", "ghost", function()
        table.remove(ns.Queue.Data()[slot].items, row.index)
        ns.Queue:Refresh()
        self:Refresh()
    end)
    row.remove:SetSize(24, 24)
    row.remove:SetPoint("TOPRIGHT", -4, -4)
    row.down = arrowButton(row, "Down", function()
        self:MoveQueueItem(slot, row.index, 1)
    end)
    row.down:SetSize(24, 24)
    row.down:SetPoint("RIGHT", row.remove, "LEFT", -2, 0)
    row.up = arrowButton(row, "Up", function()
        self:MoveQueueItem(slot, row.index, -1)
    end)
    row.up:SetSize(24, 24)
    row.up:SetPoint("RIGHT", row.down, "LEFT", -2, 0)
    row.time = Widgets.Text(row, 11, "muted")
    row.time:SetPoint("RIGHT", row.up, "LEFT", -6, 0)
    row.name = Widgets.Text(row, 13, "text")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.name:SetPoint("RIGHT", row.time, "LEFT", -6, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    -- Second line: priority, keep, wait after use.
    row.priority = Widgets.Toggle(row, function(value)
        row.entry.priority = value or nil
    end)
    row.priority:SetPoint("BOTTOMLEFT", 6, 6)
    local p = Widgets.Text(row, 11, "muted")
    p:SetPoint("LEFT", row.priority, "RIGHT", 6, 0)
    p:SetText(L.QUEUE_PRIORITY)
    row.keep = Widgets.Toggle(row, function(value)
        row.entry.keep = value or nil
    end)
    row.keep:SetPoint("LEFT", p, "RIGHT", 12, 0)
    local k = Widgets.Text(row, 11, "muted")
    k:SetPoint("LEFT", row.keep, "RIGHT", 6, 0)
    k:SetText(L.QUEUE_KEEP)
    local d = Widgets.Text(row, 11, "muted")
    d:SetPoint("LEFT", k, "RIGHT", 12, 0)
    d:SetText(L.QUEUE_DELAY)
    row.delay = Widgets.Input(row, function(text)
        setDelay(row.entry, text)
        row.delay:ClearFocus()
        self:Refresh()
    end)
    row.delay:SetSize(48, 22)
    row.delay:SetPoint("LEFT", d, "RIGHT", 6, 0)
    row.delay:SetNumeric(true)
    row.delay:HookScript("OnEditFocusLost", function(box)
        setDelay(row.entry, box:GetText())
    end)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(r)
        GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(Items.ItemString(r.entry.item))
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.QUEUE_ROW_HINT, 0.5, 0.8, 1, true)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    function row.Paint(r)
        Shape.Paint(r.shape, math.min(Theme.radius, 5), Theme.colors.surface, Theme.colors.line)
    end
    Widgets.Track(row)
    rows[index] = row
    return row
end

function Window:MoveQueueItem(slot, index, delta)
    local list = ns.Queue.Data()[slot].items
    local j = index + delta
    if j >= 1 and j <= #list then
        list[index], list[j] = list[j], list[index]
    end
    self:Refresh()
end

function Window:DrawQueueTimes()
    for _, slot in ipairs(ns.Queue.SLOTS) do
        for _, row in ipairs(self.queueRows[slot]) do
            if row:IsShown() and row.entry then
                row.time:SetText(cooldownText(row.entry.item))
            end
        end
    end
end

function Window:DrawQueue()
    local q = ns.Queue.Data()
    self.queueToggle:SetValue(q.on)
    self.queueHint:SetText(self.module:Paused() and L.EVENTS_PAUSED or L.QUEUE_HINT)
    local worn = Swap.Equipped() or {}
    for _, slot in ipairs(ns.Queue.SLOTS) do
        local col = self.queueColumns[slot]
        col.toggle:SetValue(q[slot].on)
        col:SetAlpha(q.on and 1 or 0.5)
        local list = q[slot].items
        for i, entry in ipairs(list) do
            local row = self:QueueRow(slot, i)
            row.entry, row.index = entry, i
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -(i - 1) * QUEUE_ROW)
            row:SetPoint("RIGHT", col.list.child, "RIGHT")
            local name, quality, icon = itemInfo(entry.item)
            row.icon:SetTexture(icon or ns.DEFAULT_ICON)
            local text = name or ("#" .. tostring(Items.ID(entry.item)))
            if Items.Same(entry.item, worn[slot]) then
                text = text .. "  |cffffb74d(" .. L.MENU_WORN .. ")|r"
            end
            row.name:SetText(text)
            local c = qualityColor(quality)
            row.name:SetTextColor(c[1], c[2], c[3], c[4] or 1)
            row.priority:SetValue(entry.priority)
            row.keep:SetValue(entry.keep)
            if not row.delay:HasFocus() then
                row.delay:SetText(entry.delay and tostring(entry.delay) or "")
            end
            row:Show()
        end
        for i = #list + 1, #self.queueRows[slot] do
            self.queueRows[slot][i]:Hide()
        end
        col.list:SetContentHeight(math.max(#list * QUEUE_ROW, 1))
    end
    self:DrawQueueTimes()
end

-- Refresh ------------------------------------------------------------------------------------------

function Window:Refresh()
    if not self.frame:IsShown() then
        return
    end
    self.current = self.module:Current()
    -- The set shown was deleted or renamed somewhere else.
    if self.selected and not Data:Get(self.selected) then
        self:Select((Data:List()[1] or {}).name)
        return
    end
    self:DrawBanner()
    self:Layout()
    local sets = self.view == "sets"
    self.listPane:SetShown(sets)
    self.editor:SetShown(sets)
    self.events:SetShown(self.view == "events")
    self.queue:SetShown(self.view == "queue")
    if sets then
        self:DrawList()
        self:DrawEditor()
    elseif self.view == "events" then
        self:DrawEvents()
    else
        self:DrawQueue()
    end
    local status = self.current and L.STATUS_WORN:format(self.current) or L.STATUS_NONE
    if Swap.queued then
        status = status .. "  ·  " .. L.STATUS_QUEUED:format(Swap.queued.name or L.PREVIOUS_GEAR)
    end
    self.status:SetText(status)
end

function Window:RefreshSoon()
    if self.pending then
        return
    end
    self.pending = true
    C_Timer.After(0.15, function()
        self.pending = nil
        self:Refresh()
    end)
end
