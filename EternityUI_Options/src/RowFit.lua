-- Rows (Widgets.Row) that fit a narrow window, for Personalization and V1's module pages: a
-- dropdown, text box or slider narrows to leave its label room, and a label that still doesn't
-- fit goes on to more lines, its row growing to them.
---@type string, table
local _, ns = ...
local E = EternityUI

local RowFit = {}
ns.RowFit = RowFit

local FIELD_PAD = 12 -- a V2 field's inset on each side (Widgets.Row)
local LABEL_GAP = 16 -- between a label and its control
local LABEL_PAD = 16 -- above and below a label on more than one line
local INFO = 22 -- an "i" beside the label, with its gap
local SLIDER_READOUT = 50 -- a slider's room for its value on the right
local LEAST = { slider = 140, dropdown = 160, text = 160 }

local least = {} -- control -> the narrowest it may get

--- Lets a row's control narrow for its label. kind: "slider", "dropdown" or "text". A dropdown's
--- choice is cut short to fit.
---@param control table
---@param kind string
---@return table
function RowFit.Flexible(control, kind)
    least[control] = LEAST[kind]
    if kind == "dropdown" then
        control.label:SetPoint("RIGHT", -28, 0)
        control.label:SetWordWrap(false)
        control.label:SetJustifyH("LEFT")
    end
    return control
end

--- Fits a row in a width. Returns its height: base, or more for a label on more lines.
---@param row table
---@param width number
---@param base number
---@return number
function RowFit.Fit(row, width, base)
    if width <= 1 then
        return base -- not sized yet: fitted once it is (its scroll's OnSizeChanged)
    end
    local field = E.store:Get("EternityUI", "general.optionsVersion") == "v2"
    local room = width - (field and 2 * FIELD_PAD or 0)
    if row.info then
        room = room - INFO
    end
    local label, control = row.label, row.control
    label:SetWidth(0)
    local natural = math.ceil(label:GetStringWidth())
    if control then
        control.fullWidth = control.fullWidth or control:GetWidth()
        local size = control.fullWidth
        if least[control] then
            size = math.max(least[control], math.min(size, room - LABEL_GAP - natural))
            control:SetWidth(size)
            if control.bar then
                control.bar:GetParent():SetWidth(size - SLIDER_READOUT)
            end
        end
        room = room - LABEL_GAP - size
    end
    if natural <= room then
        return base
    end
    label:SetJustifyH("LEFT")
    label:SetWidth(math.max(room, 40))
    return math.max(base, math.ceil(label:GetStringHeight()) + 2 * LABEL_PAD)
end
