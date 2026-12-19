-- One marker per enemy nameplate. With Plater the marker sits on Plater's health bar, else on
-- Blizzard's. Markers are frames of our own on the nameplate: nothing of Blizzard's or Plater's
-- is written, recolored or hooked, so Plater keeps its own threat colors.

---@type string, EternityUINameplatesNamespace
local _, ns = ...
local Marker, Threat, Who = ns.Marker, ns.Threat, ns.Who

local Plates = {
    byPlate = {}, -- nameplate frame -> marker
    byUnit = {}, -- "nameplateN" -> marker
}
ns.Plates = Plates

--- The region a plate's marker goes on: Plater's health bar when Plater draws the plate, else
--- Blizzard's, else the plate itself. Also true if it's Plater's.
---@param plate table
---@return table region
---@return boolean plater
function Plates.Anchor(plate)
    local blizzard = plate.UnitFrame
    local plater = plate.unitFrame
    if type(plater) == "table" and plater ~= blizzard and type(plater.healthBar) == "table" then
        return plater.healthBar, true
    end
    if type(blizzard) == "table" and type(blizzard.healthBar) == "table" then
        return blizzard.healthBar, false
    end
    return plate, false
end

--- True if Plater runs and colors health bars by threat (its "aggro: health bar color").
---@return boolean
function Plates.PlaterColorsHealth()
    local plater = _G.Plater
    local db = type(plater) == "table" and plater.db
    local profile = type(db) == "table" and db.profile
    local modifies = type(profile) == "table" and profile.aggro_modifies
    return type(modifies) == "table" and modifies.health_bar_color == true
end

local function plateOf(unit)
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate or (plate.IsForbidden and plate:IsForbidden()) then
        return nil
    end
    return plate
end

--- Lays out one marker with the module's look; look(plater) gives it. whoLook(anchor) gives the
--- look of the enemy's target name, nil if it's off.
---@param marker table
---@param look fun(anchor: table, plater: boolean): table
---@param whoLook (fun(anchor: table): table?)?
function Plates.Style(marker, look, whoLook)
    local anchor, plater = Plates.Anchor(marker.plate)
    Marker.Layout(marker, look(anchor, plater))
    local who = whoLook and whoLook(anchor)
    if who then
        Who.Layout(marker.who, who)
    else
        marker.who.look = nil
        Who.Clear(marker.who)
    end
end

--- The marker for a nameplate unit, made and laid out the first time.
---@param unit string
---@param look fun(anchor: table, plater: boolean): table
---@param whoLook (fun(anchor: table): table?)?
---@return table?
function Plates.Attach(unit, look, whoLook)
    local plate = plateOf(unit)
    if not plate then
        return nil
    end
    local marker = Plates.byPlate[plate]
    if not marker then
        marker = Marker.New(plate)
        marker.who = Who.New(plate)
        marker.plate = plate
        Plates.byPlate[plate] = marker
    end
    -- A unit token that moved to another plate leaves its old one.
    local old = Plates.byUnit[unit]
    if old and old ~= marker then
        old.unit = nil
        Marker.Clear(old)
    end
    marker.unit = unit
    Plates.byUnit[unit] = marker
    Plates.Style(marker, look, whoLook)
    return marker
end

--- Forgets a nameplate unit and hides its marker.
---@param unit string
function Plates.Detach(unit)
    local marker = Plates.byUnit[unit]
    Plates.byUnit[unit] = nil
    if marker then
        marker.unit = nil
        Marker.Clear(marker)
        Who.Clear(marker.who)
    end
end

-- Other names a nameplate's mob can go by. Forever may hide the threat numbers asked through
-- a nameplate yet show them through your target, focus or a group member's target, so those
-- are asked first.
local aliasesAt, aliases = nil, {}

local function aliasCandidates()
    local list = { "target", "focus", "pettarget" }
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            list[#list + 1] = "raid" .. i .. "target"
        end
    else
        for i = 1, GetNumSubgroupMembers() do
            list[#list + 1] = "party" .. i .. "target"
        end
    end
    return list
end

--- Works the aliases out again: someone's target changed.
function Plates.ForgetAliases()
    aliasesAt = nil
end

--- The best name to ask the threat of a marker's mob by: an alias if it has one, else its
--- nameplate unit. The aliases are worked out once a frame.
---@param marker table
---@return string
function Plates.ReadUnit(marker)
    local now = GetTime()
    if aliasesAt ~= now then
        aliasesAt, aliases = now, {}
        for _, token in ipairs(aliasCandidates()) do
            local plate = UnitExists(token) and C_NamePlate.GetNamePlateForUnit(token)
            if plate and not aliases[plate] then
                aliases[plate] = token
            end
        end
    end
    return (marker.plate and aliases[marker.plate]) or marker.unit
end

--- Shows the threat on one plate's marker. tank and solo come from the options.
---@param marker table
---@param tank boolean
---@param solo boolean
function Plates.Update(marker, tank, solo)
    local unit = marker.unit
    Who.Update(marker.who, unit)
    if not unit or not Threat.Allowed(solo) or not Threat.IsEnemy(unit) then
        Marker.Clear(marker)
        return
    end
    local found, status, percent, value, gap, lead = Threat.Read(Plates.ReadUnit(marker), tank)
    if not found then
        Marker.Clear(marker)
        return
    end
    if Marker.Sunk(marker) then
        Marker.Raise(marker)
    end
    Marker.Set(marker, status, percent, value, gap, lead)
end

--- Calls fn(marker) for every marker in use.
---@param fn fun(marker: table)
function Plates.Each(fn)
    for _, marker in pairs(Plates.byUnit) do
        fn(marker)
    end
end

--- Hides every marker and forgets the units.
function Plates.ClearAll()
    for unit in pairs(Plates.byUnit) do
        Plates.Detach(unit)
    end
end
