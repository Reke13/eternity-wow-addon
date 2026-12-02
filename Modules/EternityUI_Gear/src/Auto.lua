-- EternityUI_Gear: sets that go on by themselves (the Events tab). Each rule names a set and when
-- it applies:
--   * mounted, swimming, a zone (or subzone), a buff by name: while it lasts. When it ends, the
--     gear from before comes back.
--   * a talent specialization: once, when you change to it (nothing comes back).
-- The first rule of the list that applies wins. Rules share one "before": the gear the first of
-- them replaced. Going from one rule to another puts on that "before" with the new set over it, so
-- a slot the old rule changed and the new one doesn't goes back too. Equipping a set by hand ends
-- the rules' hold until the next change.
-- Buffs can't be read in combat (secret); nothing is swapped in combat either, so the rules are
-- checked again when it ends.
--
-- Ported from ItemRack Universal 4.60 (public domain) by Gello, Rottenbeer, Roadblock and Bl4ut0.

---@type string, EternityUIGearNamespace
local _, ns = ...
local E = EternityUI
local Data = ns.Data

---@class EternityUIGearAuto
---@field running boolean
---@field active EternityUIGearRule? the rule whose set is on
---@field base table<integer, string|integer>? the gear the rules replaced
---@field spec integer? the specialization last seen
local Auto = { running = false }
ns.Auto = Auto

local function secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

Auto.TYPES = { "mounted", "swim", "zone", "buff", "stance", "spec" }

--- The shapeshift form now (0: none) and its name, or nil when it can't be read.
---@return integer?, string?
function Auto.Form()
    local form = GetShapeshiftForm and GetShapeshiftForm()
    if type(form) ~= "number" or secret(form) then
        return nil
    end
    local name
    if form > 0 and GetShapeshiftFormInfo then
        local _, _, _, spellID = GetShapeshiftFormInfo(form)
        local getName = C_Spell and C_Spell.GetSpellName or _G.GetSpellInfo
        if type(spellID) == "number" and getName then
            name = getName(spellID)
        end
    end
    return form, name
end

--- Whether a stance rule matches a form (pure, for the tests): by index, or by the form's name.
---@param stance integer|string
---@param form integer
---@param name string?
---@return boolean
function Auto.StanceMatches(stance, form, name)
    if type(stance) == "number" then
        return stance == form
    end
    return name ~= nil and name == stance
end

local function aurasSecret()
    return C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() or false
end

--- The active talent group (1 or 2), or nil.
---@return integer?
function Auto.Spec()
    local get = _G.GetActiveTalentGroup or (C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup)
    local spec = get and get()
    return type(spec) == "number" and not secret(spec) and spec or nil
end

local function hasBuff(name)
    if aurasSecret() or not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then
        return nil
    end
    for i = 1, 40 do
        local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
        if not aura then
            return false
        end
        if not secret(aura.name) and aura.name == name then
            return true
        end
    end
    return false
end

local function zoneMatches(zones)
    for _, text in ipairs({ GetRealZoneText and GetRealZoneText(), GetSubZoneText and GetSubZoneText() }) do
        if type(text) == "string" and not secret(text) and zones[text] then
            return true
        end
    end
    return false
end

--- Whether a "while" rule applies now. nil when it can't be told (keeps the last state).
---@param rule EternityUIGearRule
---@return boolean?
function Auto.Applies(rule)
    if rule.type == "mounted" then
        return IsMounted() and true or false
    elseif rule.type == "swim" then
        return IsSwimming() and true or false
    elseif rule.type == "zone" then
        return zoneMatches(rule.zones or {})
    elseif rule.type == "buff" then
        return rule.buff and hasBuff(rule.buff) or false
    elseif rule.type == "stance" then
        local form, name = Auto.Form()
        if form == nil then
            return nil
        end
        return rule.stance ~= nil and Auto.StanceMatches(rule.stance, form, name)
    end
    return false
end

--- The first "while" rule that applies, given what each one answers (pure, for the tests).
---@param rules EternityUIGearRule[]
---@param applies fun(rule: EternityUIGearRule): boolean?
---@param active EternityUIGearRule?
---@return EternityUIGearRule?
function Auto.Pick(rules, applies, active)
    for _, rule in ipairs(rules) do
        if rule.on and rule.type ~= "spec" and Data:Get(rule.set) then
            local yes = applies(rule)
            if yes == nil then
                -- Can't tell: the rule keeps its last state.
                yes = rule == active
            end
            if yes then
                return rule
            end
        end
    end
    return nil
end

--- What to put on for a rule: the base with the rule's set over it (pure, for the tests).
---@param base table<integer, any>
---@param equip table<integer, any>
---@return table<integer, any>
function Auto.Compose(base, equip)
    local target = {}
    for slot, item in pairs(base) do
        target[slot] = item
    end
    for slot, item in pairs(equip) do
        if type(slot) == "number" then
            target[slot] = item
        end
    end
    return target
end

--- Rechecks the rules and swaps if the winner changed.
function Auto:Check()
    if not self.running or InCombatLockdown() then
        return
    end
    local char = Data:Char()
    if not char.eventsOn or ns.Module:Paused() then
        return
    end
    -- Specialization: once, on the change.
    local spec = Auto.Spec()
    if spec and self.spec and spec ~= self.spec then
        for _, rule in ipairs(char.events) do
            if rule.on and rule.type == "spec" and rule.spec == spec and Data:Get(rule.set) then
                self:Release()
                ns.Module:Equip(rule.set, "auto")
                break
            end
        end
    end
    self.spec = spec or self.spec

    local winner = Auto.Pick(char.events, Auto.Applies, self.active)
    if winner == self.active then
        return
    end
    local set = winner and Data:Get(winner.set)
    if winner and set then
        if not self.base then
            self.base = {}
        end
        -- Slots this set adds to the rules' hold keep what is worn now.
        local worn = ns.Swap.Equipped() or {}
        for slot in pairs(set.equip) do
            if type(slot) == "number" and self.base[slot] == nil then
                self.base[slot] = worn[slot] or 0
            end
        end
        self.active = winner
        ns.Module:EquipTarget(winner.set, Auto.Compose(self.base, set.equip), "auto")
    else
        local base = self.base
        self.active, self.base = nil, nil
        if base and next(base) then
            ns.Module:EquipTarget(nil, base, "restore")
        end
    end
end

--- A set put on by hand ends the rules' hold (they act again on their next change).
-- The active rule stays marked, so it isn't put on again until it ends and comes back.
function Auto:Release()
    self.base = nil
end

--- Whether the rules hold a slot's gear (for the window).
---@return boolean
function Auto:Holding()
    return self.active ~= nil
end

function Auto:Start()
    self.running = true
    self.spec = Auto.Spec()
    local check = function()
        self:CheckSoon()
    end
    for _, event in ipairs({
        "PLAYER_MOUNT_DISPLAY_CHANGED",
        "ZONE_CHANGED",
        "ZONE_CHANGED_INDOORS",
        "ZONE_CHANGED_NEW_AREA",
        "PLAYER_ENTERING_WORLD",
        "PLAYER_REGEN_ENABLED",
        "ACTIVE_TALENT_GROUP_CHANGED",
        "PLAYER_TALENT_UPDATE",
        "MIRROR_TIMER_START",
        "MIRROR_TIMER_STOP",
        "UPDATE_SHAPESHIFT_FORM",
        "UPDATE_SHAPESHIFT_FORMS",
    }) do
        E.Events.On(event, self, check)
    end
    E.Events.On("UNIT_AURA", self, function(_, unit)
        if unit == "player" then
            self:CheckSoon()
        end
    end)
    self:Refresh()
end

function Auto:Stop()
    self.running = false
    self.active, self.base = nil, nil
    if self.ticker then
        self.ticker:Cancel()
        self.ticker = nil
    end
end

--- Swimming has no event of its own: a light ticker runs while a swimming rule is on.
function Auto:Refresh()
    local needsTicker = false
    for _, rule in ipairs(Data:Char().events) do
        if rule.on and rule.type == "swim" then
            needsTicker = true
        end
    end
    if needsTicker and self.running and not self.ticker then
        self.ticker = C_Timer.NewTicker(1, function()
            self:Check()
        end)
    elseif not needsTicker and self.ticker then
        self.ticker:Cancel()
        self.ticker = nil
    end
    self:CheckSoon()
end

function Auto:CheckSoon()
    if self.pending then
        return
    end
    self.pending = true
    C_Timer.After(0.2, function()
        self.pending = nil
        self:Check()
    end)
end

--- A short text for a rule ("Mounted", "Zone: Warsong Gulch"...), for the window.
---@param rule EternityUIGearRule
---@return string
function Auto.Describe(rule)
    local L = ns.L
    if rule.type == "zone" then
        local names = {}
        for zone in pairs(rule.zones or {}) do
            names[#names + 1] = zone
        end
        table.sort(names)
        return L.RULE_ZONE .. ": " .. (#names > 0 and table.concat(names, ", ") or "—")
    elseif rule.type == "buff" then
        return L.RULE_BUFF .. ": " .. (rule.buff or "—")
    elseif rule.type == "spec" then
        return L.RULE_SPEC:format(rule.spec or 1)
    elseif rule.type == "swim" then
        return L.RULE_SWIM
    elseif rule.type == "stance" then
        local stance = rule.stance
        if stance == 0 then
            return L.RULE_STANCE .. ": " .. L.RULE_NO_FORM
        end
        return L.RULE_STANCE .. ": " .. (rule.stanceName or tostring(stance))
    end
    return L.RULE_MOUNTED
end
