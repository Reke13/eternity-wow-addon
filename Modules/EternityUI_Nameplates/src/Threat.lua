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

-- How a threat value shortens: up to 3 digits as it is, then 3 figures with K or M (1.22K, 23.1K,
-- 231K, 1.22M, 23.1M, 231M). Each rule: from, suffix, significand divisor, fraction divisor; the
-- first one the value reaches is used. They feed the game's AbbreviateNumbers too (for a value
-- that's secret in combat), so both read the same.
local RULES = {
    { 1e8, "M", 1e6, 1 },
    { 1e7, "M", 1e5, 10 },
    { 1e6, "M", 1e4, 100 },
    { 1e5, "K", 1e3, 1 },
    { 1e4, "K", 100, 10 },
    { 1e3, "K", 10, 100 },
    { 0, "", 1, 1 },
}
Threat.RULES = RULES
Threat.BREAKPOINTS = {}
for i, rule in ipairs(RULES) do
    Threat.BREAKPOINTS[i] = {
        breakpoint = rule[1],
        abbreviation = rule[2],
        significandDivisor = rule[3],
        fractionDivisor = rule[4],
        abbreviationIsGlobal = false,
    }
end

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
    local tanking, _, percent, _, value = api.detailed("player", unit)
    if Secret.Is(percent) then
        -- Secret: no subtracting, so the gap is the percent of the leader (or of the second).
        return true, status, percent, value, nil, api.lead and api.lead("player", unit)
    end
    percent = type(percent) == "number" and percent or 0
    -- A tank holding aggro sees how far ahead of the second they are, as Blizzard's frames do.
    if tank and not secret and status >= 2 and api.lead then
        local lead = api.lead("player", unit)
        if not Secret.Is(lead) and type(lead) == "number" and lead > 0 then
            percent = lead
        end
    end
    return true, status, percent, value, Threat.Gap(unit, value, tanking)
end

--- The group's units that can be on a threat list, the player left out.
---@return string[]
local function others()
    local list = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            list[#list + 1] = "raid" .. i
            list[#list + 1] = "raidpet" .. i
        end
    else
        for i = 1, GetNumSubgroupMembers() do
            list[#list + 1] = "party" .. i
            list[#list + 1] = "partypet" .. i
        end
    end
    list[#list + 1] = "pet"
    return list
end
Threat.api.others = others

--- The gap in threat points to the next on unit's threat list: ahead of the second if the
--- player has aggro (positive), behind the one who has it if not (negative). nil if the values
--- are secret or nobody else of the group is on the list.
---@param unit string
---@param mine any the player's raw threat
---@param tanking any
---@return number?
function Threat.Gap(unit, mine, tanking)
    if type(mine) ~= "number" or Secret.Is(mine) or Secret.Is(tanking) then
        return nil
    end
    local api = Threat.api
    local best
    for _, other in ipairs(api.others()) do
        if UnitExists(other) then
            local me = UnitIsUnit(other, "player")
            if Secret.Is(me) then
                return nil
            end
            if not me then
                local _, _, _, _, raw = api.detailed(other, unit)
                if Secret.Is(raw) then
                    return nil
                end
                if type(raw) == "number" and (not best or raw > best) then
                    best = raw
                end
            end
        end
    end
    if not best then
        return nil
    end
    -- Ahead of the second, or behind whoever has aggro: either way mine minus the best other.
    return mine - best
end

--- The text of a gap: +1.22K ahead, -845 behind.
---@param gap number
---@return string
function Threat.FormatGap(gap)
    return (gap < 0 and "-" or "+") .. (Threat.FormatValue(math.abs(gap)) or "0")
end

--- The text of a threat value, shortened to 3 figures (see RULES): 845, 1.22K, 23.1K, 231K,
--- 1.22M. A secret value (in combat) goes through the game's AbbreviateNumbers with the same
--- rules, which gives back a secret text that only a FontString can show. nil if it's missing
--- (then the percent shows instead).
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
    value = math.max(value, 0)
    for _, rule in ipairs(RULES) do
        if value >= rule[1] then
            local fraction = rule[4]
            local decimals = fraction >= 100 and 2 or fraction >= 10 and 1 or 0
            local shown = math.floor(value / rule[3]) / fraction
            local text = string.format("%." .. decimals .. "f", shown)
            local separator = _G.DECIMAL_SEPARATOR
            if decimals > 0 and type(separator) == "string" and separator ~= "." then
                text = text:gsub("%.", separator)
            end
            return text .. rule[2]
        end
    end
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
