-- A test log: /etamenaza (or /etthreat) prints, while it's on, when the game sends threat news
-- about your target and how long after the previous one. It tells apart a slow game (news
-- every second or so) from a slow module. Only times and event names: in combat the threat
-- itself is secret.

---@type string, EternityUINameplatesNamespace
local _, ns = ...
local L = ns.L

local Probe = { on = false, last = nil, count = 0, total = 0, min = nil, max = nil }
ns.Probe = Probe

Probe.clock = GetTime
Probe.print = print

local function reset()
    Probe.last, Probe.count, Probe.total, Probe.min, Probe.max = nil, 0, 0, nil, nil
end

--- Prints the gaps seen so far, then starts again.
function Probe.Summary()
    if Probe.count < 2 then
        Probe.print(L.PROBE_NONE)
    else
        local gaps = Probe.count - 1
        Probe.print(L.PROBE_SUMMARY:format(Probe.count, Probe.total / gaps, Probe.min, Probe.max))
    end
    reset()
end

--- Prints whether the game hides the threat numbers asked through the target and through its
--- nameplate.
function Probe.Hidden()
    local secrets = _G.C_Secrets
    if not (secrets and secrets.ShouldUnitThreatValuesBeSecret) then
        return
    end
    local plate = C_NamePlate.GetNamePlateForUnit("target")
    local token = plate and plate.namePlateUnitToken
    local function word(mob)
        if not mob then
            return "-"
        end
        local ok, hidden = pcall(secrets.ShouldUnitThreatValuesBeSecret, "player", mob)
        if not ok or EternityUI.Secret.Is(hidden) then
            return "?"
        end
        return hidden and L.YES or L.NO
    end
    Probe.print(L.PROBE_HIDDEN:format(word("target"), word(token)))
end

--- Turns the log on or off; off prints the summary.
function Probe.Toggle()
    Probe.on = not Probe.on
    if Probe.on then
        reset()
        Probe.print(L.PROBE_ON)
    else
        Probe.Summary()
        Probe.print(L.PROBE_OFF)
    end
end

--- Records a threat event. Only the target's: the same news also arrives for its nameplate.
---@param event string
---@param unit string?
function Probe.Note(event, unit)
    if not Probe.on or unit ~= "target" then
        return
    end
    local now = Probe.clock()
    local gap = Probe.last and now - Probe.last
    Probe.last = now
    Probe.count = Probe.count + 1
    if gap then
        Probe.total = Probe.total + gap
        Probe.min = math.min(Probe.min or gap, gap)
        Probe.max = math.max(Probe.max or gap, gap)
        Probe.print(L.PROBE_GAP:format(event, gap))
    else
        Probe.print(L.PROBE_FIRST:format(event))
        Probe.Hidden()
    end
end

_G.SLASH_ETERNITYTHREAT1 = "/etamenaza"
_G.SLASH_ETERNITYTHREAT2 = "/etthreat"
SlashCmdList.ETERNITYTHREAT = Probe.Toggle
