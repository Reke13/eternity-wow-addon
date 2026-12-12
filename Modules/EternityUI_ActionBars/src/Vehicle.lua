-- The way out of whatever the player controls while bar 1 shows its actions (vehicles, override
-- bars, possess and remote-controlled toys). Blizzard's ways out live on bars we hide: its leave
-- button only shows on its main bar's layout, the override bar has its own, and the possess bar
-- holds the cancel button. This one sits next to bar 1 instead. It's a plain button (none of what
-- it calls is protected), so it can show, hide and work in combat.

---@type string, EternityUIActionBarsNamespace
local addonName, ns = ...
local E = EternityUI

---@class EternityUIActionBarsVehicle
---@field button table? the leave button
---@field active boolean? bar 1 shows vehicle actions, so the button is ours to show
local Vehicle = {}
ns.Vehicle = Vehicle

local EVENTS = {
    "PLAYER_ENTERING_WORLD",
    "UNIT_ENTERED_VEHICLE",
    "UNIT_EXITED_VEHICLE",
    "VEHICLE_UPDATE",
    "UPDATE_VEHICLE_ACTIONBAR",
    "UPDATE_OVERRIDE_ACTIONBAR",
    "UPDATE_POSSESS_BAR",
    "UPDATE_BONUS_ACTIONBAR",
    "PLAYER_CONTROL_LOST",
    "PLAYER_CONTROL_GAINED",
}

local function opt(path)
    return E.store:Get(addonName, path)
end

local function possessing()
    return C_ActionBar.IsPossessBarVisible() and true or false
end

--- Whether the player has something to leave now.
---@return boolean
function Vehicle.CanLeave()
    return (CanExitVehicle() and true or false) or possessing()
end

--- Leaves what the player controls, as Blizzard's buttons do: lands a taxi early, exits a vehicle
--- or ends a possess.
function Vehicle.Leave()
    if UnitOnTaxi("player") then
        TaxiRequestEarlyLanding()
    elseif CanExitVehicle() then
        VehicleExit()
    elseif possessing() then
        CancelPetPossess()
    end
end

local function onEnter(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if UnitOnTaxi("player") then
        GameTooltip_SetTitle(GameTooltip, ns.L.LEAVE_TAXI)
    elseif CanExitVehicle() then
        GameTooltip_SetTitle(GameTooltip, ns.L.LEAVE_VEHICLE)
    else
        GameTooltip_SetTitle(GameTooltip, ns.L.LEAVE_POSSESS)
    end
    GameTooltip:Show()
end

local function create()
    local button = CreateFrame("Button", "EternityActionBar_VehicleLeave", UIParent)
    button:SetFrameStrata("MEDIUM")
    button:RegisterForClicks("AnyUp")
    button:SetMotionScriptsWhileDisabled(true)
    local coords = { 0.140625, 0.859375, 0.140625, 0.859375 }
    button:SetNormalTexture([[Interface\Vehicles\UI-Vehicles-Button-Exit-Up]])
    button:GetNormalTexture():SetTexCoord(unpack(coords))
    button:SetPushedTexture([[Interface\Vehicles\UI-Vehicles-Button-Exit-Down]])
    button:GetPushedTexture():SetTexCoord(unpack(coords))
    button:SetHighlightTexture([[Interface\Buttons\ButtonHilight-Square]], "ADD")
    button:SetScript("OnClick", Vehicle.Leave)
    button:SetScript("OnEnter", onEnter)
    button:SetScript("OnLeave", GameTooltip_Hide)
    button:Hide()
    return button
end

--- Shows the button while there is something to leave (only while it's ours).
function Vehicle:Update()
    if self.button then
        self.button:SetShown(self.active and Vehicle.CanLeave())
    end
end

--- Puts the button next to bar 1 with its size and scale, or puts it away.
---@param active boolean? bar 1 is on and shows vehicle actions
function Vehicle:Apply(active)
    self.active = active and true or false
    if not self.active then
        for _, event in ipairs(EVENTS) do
            E.Events.Off(event, self)
        end
        self:Update()
        return
    end
    self.button = self.button or create()
    local button, bar = self.button, ns.Bars.byId.bar1.frame
    local size = opt("bar1.size")
    button:SetSize(size, size)
    button:SetScale(opt("bar1.scale"))
    button:ClearAllPoints()
    if bar then
        button:SetPoint("LEFT", bar, "RIGHT", opt("bar1.spacing"), 0)
    else
        button:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 120)
    end
    for _, event in ipairs(EVENTS) do
        E.Events.On(event, self, function()
            self:Update()
        end)
    end
    self:Update()
end
