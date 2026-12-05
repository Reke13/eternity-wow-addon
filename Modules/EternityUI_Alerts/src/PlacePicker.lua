-- The place lists' control: a combo that names what's checked and opens a list of checkboxes by
-- section (where I am, dungeons, raids, each continent's zones, and saved places in none of them).
-- A section folds; its own box checks or clears all of it. The list stays open while ticking, so
-- one rule can take several places of any kind. Built on the core's button, scroll and theme: the
-- core has no multi-choice dropdown.

---@type string, EternityUIAlertsNamespace
local _, ns = ...
local E = EternityUI
local Shape, Theme, Widgets = E.Shape, E.Theme, E.Widgets
local L, Places = ns.L, ns.Places

local ROW = 28
local BOX = 16
local INDENT = 22 -- a place under its section
local MAX_HEIGHT = 380
local MIN_WIDTH = 300
local PAD = 10 -- the list inside the popup's rounded edge
local SCROLL_BAR = 12 -- the core's scroll keeps this much on the right
local NAMES_SHOWN = 2 -- names in the combo before "+N"
local CHECK = "Interface\\Buttons\\UI-CheckBox-Check"

---@class EternityUIAlertsPlacePicker
local PlacePicker = {}
ns.PlacePicker = PlacePicker

local function key(place)
    return place.kind .. ":" .. place.id
end

-- A square checkbox drawn by the theme: empty, checked, or "some" (a bar) for a section.
local function newBox(parent)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(BOX, BOX)
    box.shape = Shape.New(box)
    box.check = box:CreateTexture(nil, "OVERLAY")
    box.check:SetPoint("CENTER")
    box.check:SetSize(BOX + 4, BOX + 4)
    box.check:SetTexture(CHECK)
    box.bar = box:CreateTexture(nil, "OVERLAY")
    box.bar:SetSize(BOX - 8, 2)
    box.bar:SetPoint("CENTER")
    function box:Set(state)
        self.state = state
        self:Paint()
    end
    function box:Paint()
        local on = self.state == true
        local colors = Theme.colors
        local tone = colors.text
        local empty = { tone[1], tone[2], tone[3], 0.08 }
        Shape.Paint(self.shape, 3, on and Theme.accent or empty, on and Theme.accent or colors.lineStrong)
        local mark = colors.onAccent
        self.check:SetVertexColor(mark[1], mark[2], mark[3], 1)
        self.check:SetShown(on)
        local c = colors.text
        self.bar:SetColorTexture(c[1], c[2], c[3], 1)
        self.bar:SetShown(self.state == "some")
    end
    return Widgets.Track(box)
end

--- The sections the list offers: { id, title, places }.
---@param list EternityUIAlertsPlace[] the places checked now
---@return table[]
function PlacePicker.Sections(list)
    local sections, known = {}, {}
    local function addSection(id, title, places)
        for _, place in ipairs(places) do
            known[key(place)] = true
        end
        if #places > 0 then
            sections[#sections + 1] = { id = id, title = title, places = places }
        end
    end
    local here = Places.Here()
    addSection("here", L.PLACE_SECTION_HERE, here and { here } or {})
    addSection("dungeons", L.PLACE_SECTION_DUNGEONS, Places.Instances(Places.DUNGEONS))
    addSection("raids", L.PLACE_SECTION_RAIDS, Places.Instances(Places.RAIDS))
    for _, continent in ipairs(Places.Continents()) do
        addSection("zones:" .. continent.name, L.PLACE_SECTION_ZONES:format(continent.name), continent.zones)
    end
    -- Checked places no list above has (a sub-zone, an instance not listed): still there to clear.
    local others = {}
    for _, place in ipairs(list) do
        if not known[key(place)] then
            others[#others + 1] = { kind = place.kind, id = place.id, name = Places.Name(place) }
        end
    end
    addSection("others", L.PLACE_SECTION_OTHERS, others)
    return sections
end

--- The combo's text for a list: none, a few names, or a few and "+N".
---@param list EternityUIAlertsPlace[]
---@return string
function PlacePicker.Label(list)
    if #list == 0 then
        return L.NO_PLACES
    end
    local names = {}
    for i = 1, math.min(#list, NAMES_SHOWN) do
        names[i] = Places.Name(list[i])
    end
    local text = table.concat(names, ", ")
    if #list > NAMES_SHOWN then
        text = L.PLACES_MORE:format(text, #list - NAMES_SHOWN)
    end
    return text
end

--- A combo for a list of places. getList returns the list to edit (changed in place), or nil;
--- onChange runs after each change.
---@param parent table
---@param getList fun(): EternityUIAlertsPlace[]?
---@param onChange fun()
---@return table
function PlacePicker.New(parent, getList, onChange)
    local combo = Widgets.Button(parent, "", "ghost", function() end)
    combo:SetWidth(240)
    combo.label:ClearAllPoints()
    combo.label:SetPoint("LEFT", 10, 0)
    combo.label:SetPoint("RIGHT", -24, 0)
    combo.label:SetJustifyH("LEFT")
    combo.label:SetWordWrap(false)
    combo.arrow = Widgets.Text(combo, 12, "muted")
    combo.arrow:SetPoint("RIGHT", -10, 0)
    combo.arrow:SetText("v")

    -- Parented to UIParent: inside the options' scroll area it would be clipped.
    local popup = CreateFrame("Frame", nil, UIParent)
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:SetClampedToScreen(true)
    popup:EnableMouse(true)
    popup:Hide()
    popup.shape = Shape.New(popup)
    function popup:Paint()
        Theme.PaintWindow(self.shape)
    end
    Widgets.Track(popup)
    local scroll = Widgets.Scroll(popup)
    scroll:SetPoint("TOPLEFT", PAD, -PAD)
    scroll:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    combo.popup, combo.rows, combo.open = popup, {}, {}

    combo:HookScript("OnHide", function()
        popup:Hide()
    end)
    popup:SetScript("OnShow", function(self)
        self:SetScale(combo:GetEffectiveScale() / UIParent:GetEffectiveScale())
        E.Events.On("GLOBAL_MOUSE_DOWN", self, function()
            if not self:IsMouseOver() and not combo:IsMouseOver() then
                self:Hide()
            end
        end)
    end)
    popup:SetScript("OnHide", function(self)
        E.Events.Off("GLOBAL_MOUSE_DOWN", self)
    end)

    local function row(i)
        local each = combo.rows[i]
        if not each then
            each = Widgets.Button(scroll.child, "", "nav", function(self)
                self.onPick()
            end)
            each:SetHeight(ROW)
            each.box = newBox(each)
            each.fold = Widgets.Text(each, 13, "muted")
            each.fold:SetPoint("RIGHT", -10, 0)
            each.count = Widgets.Text(each, 12, "muted")
            each.count:SetPoint("RIGHT", each.fold, "LEFT", -8, 0)
            each.count:SetWordWrap(false)
            -- The section's box alone checks or clears the whole section.
            each.boxButton = CreateFrame("Button", nil, each)
            each.boxButton:SetAllPoints(each.box)
            each.boxButton:SetScript("OnClick", function()
                if each.onBox then
                    each.onBox()
                end
            end)
            combo.rows[i] = each
        end
        each:Show()
        return each
    end

    --- Draws the list again from the rule's places.
    function combo:Render()
        local list = getList() or {}
        local checked = {}
        for _, place in ipairs(list) do
            checked[key(place)] = place
        end
        local function toggle(place)
            local target = getList()
            if not target then
                return
            end
            local found = checked[key(place)]
            if found then
                for i, each in ipairs(target) do
                    if each == found then
                        table.remove(target, i)
                        break
                    end
                end
            else
                target[#target + 1] = { kind = place.kind, id = place.id, name = place.name }
            end
            onChange()
            combo:Refresh()
        end
        local function setAll(places, on)
            local target = getList()
            if not target then
                return
            end
            for _, place in ipairs(places) do
                local found = checked[key(place)]
                if on and not found then
                    target[#target + 1] = { kind = place.kind, id = place.id, name = place.name }
                elseif not on and found then
                    for i, each in ipairs(target) do
                        if each == found then
                            table.remove(target, i)
                            break
                        end
                    end
                end
            end
            onChange()
            combo:Refresh()
        end

        local n, y = 0, 0
        for _, section in ipairs(PlacePicker.Sections(list)) do
            local picked = 0
            for _, place in ipairs(section.places) do
                if checked[key(place)] then
                    picked = picked + 1
                end
            end
            -- Folded unless opened, or it has something checked, or it's where I am.
            local open = combo.open[section.id]
            if open == nil then
                open = picked > 0 or section.id == "here" or section.id == "others"
            end
            n = n + 1
            local head = row(n)
            head:ClearAllPoints()
            head:SetPoint("TOPLEFT", 0, -y)
            head:SetPoint("TOPRIGHT", 0, -y)
            head.box:ClearAllPoints()
            head.box:SetPoint("LEFT", 8, 0)
            head.box:Set(picked == 0 and false or picked == #section.places or "some")
            head.fold:SetText(open and "-" or "+")
            head.fold:Show()
            head.label:ClearAllPoints()
            head.label:SetPoint("LEFT", head.box, "RIGHT", 8, 0)
            head.label:SetText(section.title)
            head.count:SetText(("%d/%d"):format(picked, #section.places))
            head.count:Show()
            head.section, head.place = section, nil
            head.onBox = function()
                setAll(section.places, picked < #section.places)
            end
            head.onPick = function()
                combo.open[section.id] = not open
                combo:Render()
            end
            y = y + ROW
            if open then
                for _, place in ipairs(section.places) do
                    n = n + 1
                    local item = row(n)
                    item:ClearAllPoints()
                    item:SetPoint("TOPLEFT", 0, -y)
                    item:SetPoint("TOPRIGHT", 0, -y)
                    item.box:ClearAllPoints()
                    item.box:SetPoint("LEFT", 8 + INDENT, 0)
                    item.box:Set(checked[key(place)] ~= nil)
                    item.fold:Hide()
                    item.count:Hide()
                    item.label:ClearAllPoints()
                    item.label:SetPoint("LEFT", item.box, "RIGHT", 8, 0)
                    item.label:SetText(place.name)
                    item.section, item.place = nil, place
                    item.onBox = function()
                        toggle(place)
                    end
                    item.onPick = item.onBox
                    y = y + ROW
                end
            end
        end
        for i = n + 1, #combo.rows do
            combo.rows[i]:Hide()
        end
        local width = math.max(MIN_WIDTH, combo:GetWidth())
        popup:SetSize(width, math.min(MAX_HEIGHT, y + PAD * 2))
        -- The rows hang from the content's width, which the scroll sets only once it has a size.
        scroll.child:SetWidth(width - PAD * 2 - SCROLL_BAR)
        scroll:SetContentHeight(y)
    end

    --- Updates the combo's text (and the list if open) from the rule's places.
    function combo:Refresh()
        self.label:SetText(PlacePicker.Label(getList() or {}))
        if popup:IsShown() then
            self:Render()
        end
    end

    combo:SetScript("OnClick", function(self)
        if popup:IsShown() then
            popup:Hide()
            return
        end
        self.open = {}
        popup:ClearAllPoints()
        popup:SetPoint("TOPRIGHT", self, "BOTTOMRIGHT", 0, -4)
        popup:Show()
        self:Render()
    end)
    return combo
end
