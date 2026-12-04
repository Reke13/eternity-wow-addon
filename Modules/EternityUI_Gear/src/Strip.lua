-- EternityUI_Gear: the sets as buttons, in two places.
--   * By the character frame: a column of the sets' icons beside it, shown with its character
--     tab. It's a frame of ours parented to PaperDollFrame and anchored to CharacterFrame: nothing
--     of Blizzard's is hooked or changed. (Each slot's own quick menu is Blizzard's: hold Alt over
--     a slot.)
--   * A bar of its own, placed with the Mover (option).
-- A click puts the set on (or takes it off when it's on), Shift-click takes it off and a right
-- click opens it in the window. The set worn now is outlined in the accent color.
--
-- Ported from ItemRack Universal 4.60 (public domain) by Gello, Rottenbeer, Roadblock and Bl4ut0.

---@type string, EternityUIGearNamespace
local addonName, ns = ...
local E = EternityUI
local L = ns.L
local Items, Data, Plan, Swap = ns.Items, ns.Data, ns.Plan, ns.Swap
local Theme, Widgets, Shape = E.Theme, E.Widgets, E.Shape

local BAR_KEY = addonName .. ".bar"
local STRIP_SIZE = 32
local GAP = 4

---@class EternityUIGearStrip
---@field running boolean
---@field strip table?
---@field bar table?
local Strip = { running = false }
ns.Strip = Strip

local function opt(path)
    return E.store:Get(addonName, path)
end

local function setTooltip(owner, name)
    local set = Data:Get(name)
    if not set then
        return
    end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(name, 1, 1, 1)
    local worn = Swap.Equipped() or {}
    local have, total = Plan.Count(set.equip, worn)
    GameTooltip:AddLine(L.TIP_WORN:format(have, total), 0.7, 0.7, 0.7)
    for _, slot in ipairs(Plan.Slots(set.equip)) do
        local item = set.equip[slot]
        local text
        if Items.IsEmpty(item) then
            text = L.EMPTY_SLOT
        else
            local getInfo = C_Item and C_Item.GetItemInfo or _G.GetItemInfo
            local itemName, _, quality = nil, nil, nil
            if getInfo then
                itemName, _, quality = getInfo(Items.ItemString(item))
            end
            text = itemName or ("#" .. tostring(Items.ID(item)))
            if type(quality) == "number" and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[quality] then
                text = _G.ITEM_QUALITY_COLORS[quality].hex .. text .. "|r"
            end
        end
        local ok = Items.IsEmpty(item) and not worn[slot] or Items.Same(item, worn[slot])
        GameTooltip:AddDoubleLine(
            ns.SlotLabel(slot),
            text,
            0.6,
            0.6,
            0.6,
            ok and 1 or 0.6,
            ok and 1 or 0.6,
            ok and 1 or 0.6
        )
    end
    if set.key then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.TIP_KEY:format(GetBindingText(set.key)), 0.7, 0.7, 0.7)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L.TIP_CLICKS, 0.5, 0.8, 1, true)
    GameTooltip:Show()
end
ns.SetTooltip = setTooltip

local function setButton(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.shape = Shape.New(b)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 2, -2)
    b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.key = Widgets.Text(b, 10, "text")
    b.key:SetPoint("TOPRIGHT", -2, -2)
    b.key:SetShadowOffset(1, -1)
    b.pending = b:CreateTexture(nil, "OVERLAY")
    b.pending:SetSize(12, 12)
    b.pending:SetPoint("BOTTOMRIGHT", -1, 1)
    b.pending:SetTexture("Interface\\Icons\\INV_Misc_PocketWatch_01")
    b.pending:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.pending:Hide()
    function b:Paint()
        local current = self.setName and self.setName == Strip.current
        local edge = current and Theme.accent or (self:IsMouseOver() and Theme.colors.lineStrong or Theme.colors.line)
        Shape.Paint(self.shape, math.min(Theme.radius, 4), Theme.colors.surface, edge)
    end
    b:SetScript("OnEnter", function(self)
        self:Paint()
        setTooltip(self, self.setName)
    end)
    b:SetScript("OnLeave", function(self)
        self:Paint()
        GameTooltip:Hide()
    end)
    b:SetScript("OnClick", function(self, mouse)
        local module = ns.Module
        if mouse == "RightButton" then
            module:OpenSet(self.setName)
        elseif IsShiftKeyDown() then
            module:Unequip(self.setName)
        else
            module:Toggle(self.setName)
        end
    end)
    return Widgets.Track(b)
end

local function fill(holder, size, vertical)
    holder.buttons = holder.buttons or {}
    local list = Data:Shown()
    local queued = Swap.queued and Swap.queued.name
    for i, entry in ipairs(list) do
        local b = holder.buttons[i]
        if not b then
            b = setButton(holder, size)
            holder.buttons[i] = b
        end
        b:SetSize(size, size)
        b:ClearAllPoints()
        if vertical then
            b:SetPoint("TOP", 0, -(i - 1) * (size + GAP))
        else
            b:SetPoint("LEFT", (i - 1) * (size + GAP), 0)
        end
        b.setName = entry.name
        b.icon:SetTexture(entry.set.icon or ns.DEFAULT_ICON)
        b.key:SetText(entry.set.key and GetBindingText(entry.set.key, true) or "")
        b.pending:SetShown(queued == entry.name)
        b:Paint()
        b:Show()
    end
    for i = #list + 1, #holder.buttons do
        holder.buttons[i]:Hide()
    end
    local n = math.max(#list, 1)
    local length = n * size + (n - 1) * GAP
    if vertical then
        holder:SetSize(size, length)
    else
        holder:SetSize(length, size)
    end
    return #list
end

-- By the character frame -------------------------------------------------------------------------

function Strip:BuildStrip()
    local parent = _G.PaperDollFrame
    local anchor = _G.CharacterFrame
    if self.strip or not parent or not anchor then
        return
    end
    if parent.IsForbidden and parent:IsForbidden() or anchor.IsForbidden and anchor:IsForbidden() then
        return
    end
    local strip = CreateFrame("Frame", "EternityUIGearStrip", parent)
    strip:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, -64)
    self.strip = strip
end

-- The bar --------------------------------------------------------------------------------------

function Strip:BuildBar()
    if self.bar then
        return
    end
    local bar = CreateFrame("Frame", "EternityUIGearBar", UIParent)
    bar:SetSize(STRIP_SIZE, STRIP_SIZE)
    bar:SetFrameStrata("MEDIUM")
    self.bar = bar
    self:RegisterBar()
end

--- Registers the bar with the Mover (again after the module is enabled again).
function Strip:RegisterBar()
    if not self.bar then
        return
    end
    E.Mover.Register({
        key = BAR_KEY,
        owner = addonName,
        label = L.BAR_MOVER,
        frame = self.bar,
        point = "BOTTOM",
        x = 0,
        y = 220,
        openOptions = function()
            E:OpenOptions(addonName)
        end,
    })
end

-- Refresh ----------------------------------------------------------------------------------------

function Strip:Refresh()
    if not self.running then
        if self.strip then
            self.strip:Hide()
        end
        if self.bar then
            self.bar:Hide()
        end
        return
    end
    self.current = ns.Module:Current()
    local paused = ns.Module:Paused()
    if opt("character.strip") and not paused then
        self:BuildStrip()
    end
    if self.strip then
        local shown = opt("character.strip") and not paused
        if shown then
            fill(self.strip, opt("character.size") or STRIP_SIZE, true)
        end
        self.strip:SetShown(shown and true or false)
    end
    if opt("bar.show") then
        self:BuildBar()
    end
    if self.bar then
        local shown = opt("bar.show") and true or false
        if shown then
            local count = fill(self.bar, opt("bar.size") or STRIP_SIZE, opt("bar.vertical"))
            shown = count > 0
        end
        self.bar:SetShown(shown)
    end
end

function Strip:RefreshSoon()
    if self.pending then
        return
    end
    self.pending = true
    C_Timer.After(0.1, function()
        self.pending = nil
        self:Refresh()
    end)
end

function Strip:Start()
    self.running = true
    self:RegisterBar()
    self:Refresh()
end

function Strip:Stop()
    self.running = false
    self:Refresh()
end
