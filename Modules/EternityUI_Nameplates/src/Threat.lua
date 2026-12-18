-- Reads the player's threat on a unit. The game's status (0-3) and percent can be secret in
-- combat (C_Secrets.ShouldUnitThreatStateBeSecret / ...ValuesBeSecret): a secret is never
-- compared or used in math here, only returned for widgets that take it as it is.

---@type string, EternityUINameplatesNamespace
local _, ns = ...
local Secret = EternityUI.Secret

local Threat = {}
ns.Threat = Threat

-- The game's threat functions. Read through this table so tests can answer for them without
-- writing the globals, which Blizzard's own frames read too.
Threat.api = {
    situation = _G.UnitThreatSituation,
    detailed = _G.UnitDetailedThreatSituation,
    lead = _G.UnitThreatPercentageOfLead,
    -- Takes secrets (AllowedWhenTainted): how a value that's secret in combat still shows.
    abbreviate = _G.AbbreviateNumbers,
}

-- Breakpoints for the game's AbbreviateNumbers that read the raw threat (hundredths) as points,
-- the same as FormatValue: 3.1M, 56K, 12.5K, 45. The first one the value reaches is used.
local function breakpoint(at, abbreviation, significand, fraction)
    return {
        breakpoint = at,
        abbreviation = abbreviation,
        significandDivisor = significand,
        fractionDivisor = fraction,
        abbreviationIsGlobal = false,
    }
end
Threat.BREAKPOINTS = {
    breakpoint(1e9, "M", 1e8, 1),
    breakpoint(1e8, "M", 1e7, 10),
    breakpoint(1e7, "K", 1e5, 1),
    breakpoint(1e5, "K", 1e4, 10),
    breakpoint(0, "", 100, 1),
}

-- The color option for each status of UnitThreatSituation, by role. The game's status says:
-- 0 below the tank, 1 above the tank but not tanking, 2 tanking with someone above, 3 tanking
-- securely. A tank wants 3; damage and healers want 0.
local OTHER = { [0] = "good", [1] = "caution", [2] = "risk", [3] = "bad" }
local TANK = { [0] = "bad", [1] = "risk", [2] = "caution", [3] = "good" }

--- The color option ("good", "caution", "risk", "bad") of each status 0-3 for a role.
---@param tank boolean
---@return table<integer, string>
function Threat.Palette(tank)
    return tank and TANK or OTHER
end

-- Last plain answer of the automatic role, kept while the game can't tell (secret auras).
local lastTank = false

--- True if the player plays as a tank: "tank", "other" or "auto" (group role, else stance or
--- form through Blizzard's own check).
---@param choice string?
---@return boolean
function Threat.IsTank(choice)
    if choice == "tank" then
        return true
    elseif choice == "other" then
        return false
    end
    local util = _G.PlayerUtil
    if type(util) == "table" and type(util.IsPlayerEffectivelyTank) == "function" then
        -- It reads auras, which are secret in combat: then it errors or answers a secret.
        local ok, tank = pcall(util.IsPlayerEffectivelyTank)
        if ok and not Secret.Is(tank) then
            lastTank = tank and true or false
            return lastTank
        end
        return lastTank
    end
    local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")
    if not Secret.Is(role) then
        lastTank = role == "TANK"
    end
    return lastTank
end

--- The player's threat on unit: whether the unit has the player on its threat list, then the
--- status (0-3), the percent and the raw threat value, any of them possibly secret.
---@param unit string
---@param tank boolean
---@return boolean found
---@return any status
---@return any percent
---@return any value
function Threat.Read(unit, tank)
    local api = Threat.api
    local status = api.situation("player", unit)
    local secret = Secret.Is(status)
    if not secret and status == nil then
        return false, nil, nil
    end
    local _, _, percent, _, value = api.detailed("player", unit)
    if Secret.Is(percent) then
        return true, status, percent, value
    end
    percent = type(percent) == "number" and percent or 0
    -- A tank holding aggro sees how far ahead of the second they are, as Blizzard's frames do.
    if tank and not secret and status >= 2 and api.lead then
        local lead = api.lead("player", unit)
        if not Secret.Is(lead) and type(lead) == "number" and lead > 0 then
            percent = lead
        end
    end
    return true, status, percent, value
end

--- The text of a raw threat value: the game counts threat in hundredths, so 1250000 is 12.5K.
--- A secret value (in combat) goes through the game's AbbreviateNumbers, which gives back a secret
--- text that only a FontString can show. nil if it's missing (then the percent shows instead).
---@param value any
---@return any
function Threat.FormatValue(value)
    if Secret.Is(value) then
        local abbreviate = Threat.api.abbreviate
        if not abbreviate then
            return nil
        end
        local ok, text = pcall(abbreviate, value, { breakpointData = Threat.BREAKPOINTS })
        return ok and text or nil
    end
    if type(value) ~= "number" then
        return nil
    end
    local points = value / 100
    local text
    if points >= 1000000 then
        text = string.format("%.1fM", points / 1000000)
    elseif points >= 100000 then
        text = string.format("%.0fK", points / 1000)
    elseif points >= 1000 then
        text = string.format("%.1fK", points / 1000)
    else
        return string.format("%.0f", points)
    end
    return (text:gsub("%.0([KM])$", "%1"))
end

--- True if unit is an enemy whose threat can show: it exists, the player can attack it and it's
--- alive. A secret answer counts as no.
---@param unit string
---@return boolean
function Threat.IsEnemy(unit)
    if not UnitExists(unit) then
        return false
    end
    local canAttack = UnitCanAttack("player", unit)
    if Secret.Is(canAttack) or not canAttack then
        return false
    end
    local dead = UnitIsDead(unit)
    return Secret.Is(dead) or not dead
end

--- True if threat shows now: in a group, or alone when allowed.
---@param solo boolean
---@return boolean
function Threat.Allowed(solo)
    if solo then
        return true
    end
    return IsInGroup() and true or false
end
