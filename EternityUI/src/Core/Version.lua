-- Version check: Eternity tells the group and the guild which version it runs, so a player
-- learns once per session that someone has a newer one, and /et version lists who runs which.
--
-- Protocol (prefix "EternityVer"): "V:<major>.<minor>.<patch>" announces a version, and
-- "Q:<version>" announces one and asks the others for theirs. Every message carries the sender's
-- version, so a query is also an announce.
-- - Login: "V" to the guild. Whoever has a newer version answers (after a random wait, and not if
--   someone else already did), so the outdated player hears of it without the whole guild talking.
-- - Joining a guild: "V" there, answered the same way.
-- - Joining a group: "Q" there, and everyone answers once.
-- - /et version: "Q" to the group and the guild, then the list after a few seconds.
-- Sends are throttled per channel and kind, and never made in combat, during an encounter or while
-- chat messaging is locked down: they wait for it to end. Incoming data is checked before use:
-- secret values, unknown channels, wrong prefix, too long or malformed text are dropped.
---@type string, EternityUINamespace
local _, ns = ...
local Events = ns.Events
local Secret = ns.Secret
local L = ns.L

---@class EternityVersion
local Version = {}
ns.Version = Version

Version.PREFIX = "EternityVer"
Version.RELEASES = "https://github.com/jaimesares/eternity-wow-addon/releases"
EternityUI.RELEASES_URL = Version.RELEASES
-- Internal message: (version) when a version newer than ours, and than any heard before, is heard.
EternityUI.NEWER_VERSION = "ETERNITY_NEWER_VERSION"
Version.THROTTLE = 15 -- seconds between two sends of the same kind on the same channel
Version.LOGIN_DELAY = 10 -- seconds after login before the first announce
Version.LIST_DELAY = 5 -- seconds /et version waits for answers
Version.MAX_TEXT = 24
Version.MAX_NAME = 64
Version.MAX_KNOWN = 300

local CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true, GUILD = true }
-- Random wait before an answer: short in a group, longer in a guild, where many may answer.
local JITTER = { PARTY = { 1, 3 }, RAID = { 1, 4 }, INSTANCE_CHAT = { 1, 4 }, GUILD = { 2, 8 } }

local CORE = "EternityUI"
local INSTANCE_GROUP = 2 -- LE_PARTY_CATEGORY_INSTANCE: groups made by the dungeon or battleground finder

-- Session state. Reset() puts it back (tests).
local state

function Version.Reset()
    state = {
        notified = false, -- the newer-version line was shown this session
        newest = nil, -- { text, parts }: the newest version heard, when newer than ours
        known = {}, -- name -> { version = "0.11.0", parts = {...}, group = bool, guild = bool, at = time }
        count = 0,
        lastSent = {}, -- "CHANNEL:KIND" -> GetTime() of the last send
        queued = {}, -- "CHANNEL:KIND" -> true while a throttled send waits for its turn
        deferred = {}, -- "CHANNEL:KIND" -> true while a send waits for combat or a lockdown to end
        answers = {}, -- channel -> "reply" (to a query) or "newer" (we're newer than an announce)
        inGroup = false,
        inGuild = false,
    }
end
Version.Reset()

--- Sends one addon message. Tests replace it.
---@param prefix string
---@param text string
---@param channel string
function Version.Transmit(prefix, text, channel)
    if C_ChatInfo and C_ChatInfo.SendAddonMessage then
        C_ChatInfo.SendAddonMessage(prefix, text, channel)
    end
end

--- {major, minor, patch} from "0.11.0" or "v0.11.0"; nil if the text isn't exactly that.
---@param text any
---@return integer[]?
function Version.Parse(text)
    if type(text) ~= "string" or Secret.Is(text) or #text > 16 then
        return nil
    end
    local a, b, c = text:match("^v?(%d%d?%d?%d?)%.(%d%d?%d?%d?)%.(%d%d?%d?%d?)$")
    if not a then
        return nil
    end
    return { tonumber(a), tonumber(b), tonumber(c) }
end

--- -1, 0 or 1 as version a is older than, the same as or newer than b. Numbers, not strings:
--- 0.10.0 is newer than 0.9.0.
---@param a integer[]
---@param b integer[]
---@return integer
function Version.Compare(a, b)
    for i = 1, 3 do
        if a[i] ~= b[i] then
            return a[i] < b[i] and -1 or 1
        end
    end
    return 0
end

local function mine()
    return Version.Parse(EternityUI.version)
end

local function option(key)
    return ns.store ~= nil and ns.store:Get(CORE, "version." .. key) == true
end

--- True while nothing may be sent: combat, an encounter or a chat lockdown.
---@return boolean
function Version.Restricted()
    if InCombatLockdown() then
        return true
    end
    if IsEncounterInProgress and IsEncounterInProgress() then
        return true
    end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        return true
    end
    return false
end

--- The channel that reaches the whole group, or nil when not in one.
---@return string?
function Version.GroupChannel()
    if IsInGroup(INSTANCE_GROUP) then
        return "INSTANCE_CHAT"
    end
    if IsInRaid() then
        return "RAID"
    end
    if IsInGroup() then
        return "PARTY"
    end
    return nil
end

-- May this channel be used now, as far as the options and the player's situation go?
local function allowed(channel)
    if not option("enabled") then
        return false
    end
    if channel == "GUILD" then
        return option("guild") and IsInGuild() and true or false
    end
    return option("group") and Version.GroupChannel() == channel
end

local send

-- Sends now if the throttle allows; otherwise once, when it does.
local function throttled(channel, kind)
    local key = channel .. ":" .. kind
    local wait = (state.lastSent[key] or -math.huge) + Version.THROTTLE - GetTime()
    if wait <= 0 then
        state.lastSent[key] = GetTime()
        Version.Transmit(Version.PREFIX, kind .. ":" .. EternityUI.version, channel)
        return "sent"
    end
    if not state.queued[key] then
        state.queued[key] = true
        local session = state
        C_Timer.After(wait, function()
            if state == session then
                state.queued[key] = nil
                send(channel, kind)
            end
        end)
    end
    return "queued"
end

--- Sends the version on a channel: kind "V" announces, "Q" also asks. Returns what happened:
--- "sent", "queued" (throttle), "deferred" (combat or lockdown) or "off" (options, no channel).
---@param channel string
---@param kind "V"|"Q"
---@return string
function send(channel, kind)
    if not allowed(channel) or not mine() then
        return "off"
    end
    if Version.Restricted() then
        state.deferred[channel .. ":" .. kind] = true
        return "deferred"
    end
    return throttled(channel, kind)
end
Version.Send = send

--- Sends what waited for combat or a lockdown to end.
function Version.Flush()
    if Version.Restricted() then
        return
    end
    local waiting = state.deferred
    state.deferred = {}
    for key in pairs(waiting) do
        local channel, kind = key:match("^(.-):(.)$")
        if channel then
            send(channel, kind)
        end
    end
end

-- Answers on a channel after a random wait. A "newer" answer is dropped if someone else announces
-- a version at least as new meanwhile (handled in Version.Receive).
local function answer(channel, why)
    if state.answers[channel] == "reply" or state.answers[channel] == why then
        return
    end
    state.answers[channel] = why
    local range = JITTER[channel]
    local session = state
    C_Timer.After(range[1] + math.random() * (range[2] - range[1]), function()
        if state == session and state.answers[channel] then
            state.answers[channel] = nil
            send(channel, "V")
        end
    end)
end

local function notify(text)
    if state.notified or not option("notice") then
        return
    end
    state.notified = true
    ns.Print(L.VERSION_NEWER:format(text, EternityUI.version))
    print(L.VERSION_WHERE:format(Version.RELEASES))
end

-- Who sent it, without the realm when it's ours; nil if it can't be used.
local function senderName(sender)
    if type(sender) ~= "string" or Secret.Is(sender) or sender == "" or #sender > Version.MAX_NAME then
        return nil
    end
    local name = Ambiguate(sender, "none")
    if type(name) ~= "string" or Secret.Is(name) or name == "" or name:find("[|%c]") then
        return nil
    end
    return name
end

local function remember(name, text, parts, channel)
    local entry = state.known[name]
    if not entry then
        if state.count >= Version.MAX_KNOWN then
            return
        end
        state.count = state.count + 1
        entry = {}
        state.known[name] = entry
    end
    entry.version = text
    entry.parts = parts
    entry.at = GetTime()
    if channel == "GUILD" then
        entry.guild = true
    else
        entry.group = true
    end
end

--- Handles one addon message (CHAT_MSG_ADDON's first four values). Returns false when it was
--- dropped: secret, someone else's prefix, unknown channel, bad text or our own echo.
---@return boolean
function Version.Receive(prefix, text, channel, sender)
    if not Secret.Known(prefix, text, channel, sender) then
        return false
    end
    if prefix ~= Version.PREFIX or type(channel) ~= "string" or not CHANNELS[channel] then
        return false
    end
    if not option("enabled") then
        return false
    end
    if type(text) ~= "string" or #text > Version.MAX_TEXT then
        return false
    end
    local kind, versionText = text:match("^([VQ]):(%d[%d%.]*)$")
    local theirs = versionText and Version.Parse(versionText)
    local name = senderName(sender)
    local own = mine()
    if not theirs or not name or not own then
        return false
    end
    if name == UnitName("player") then
        return false
    end
    remember(name, versionText, theirs, channel)
    local order = Version.Compare(own, theirs)
    if kind == "Q" then
        answer(channel, "reply")
    elseif order > 0 then
        answer(channel, "newer")
    elseif state.answers[channel] == "newer" then
        -- Someone else already announced a version at least as new as ours.
        state.answers[channel] = nil
    end
    if order < 0 then
        if not state.newest or Version.Compare(theirs, state.newest.parts) > 0 then
            state.newest = { text = versionText, parts = theirs }
            Events.Send(EternityUI.NEWER_VERSION, versionText)
        end
        notify(versionText)
    end
    return true
end

-- Joining a group asks there, joining a guild announces; leaving forgets that it was in one.
local function checkGroup()
    local channel = Version.GroupChannel()
    local was = state.inGroup
    state.inGroup = channel ~= nil
    if channel and not was then
        send(channel, "Q")
    end
end

local function checkGuild()
    local inGuild = IsInGuild() and true or false
    local was = state.inGuild
    state.inGuild = inGuild
    if inGuild and not was then
        send("GUILD", "V")
    end
end

--- What the login does once the delay is over: announce to the guild, ask the group.
function Version.LoginAnnounce()
    state.inGuild = IsInGuild() and true or false
    if state.inGuild then
        send("GUILD", "V")
    end
    checkGroup()
end

local function colored(text, color)
    return "|cff" .. color .. text .. "|r"
end

-- One line per player: green when on our version, orange when older, purple when newer.
local function line(name, entry, own)
    if not entry then
        return L.VERSION_LINE:format(name, colored(L.VERSION_NONE, "808080"))
    end
    local order = Version.Compare(entry.parts, own)
    local color = order > 0 and "a78bfa" or (order < 0 and "ff9933" or "33cc66")
    return L.VERSION_LINE:format(name, colored(entry.version, color))
end

local function groupNames()
    local names = {}
    local raid = IsInRaid()
    local total = GetNumGroupMembers()
    for i = 1, total do
        local unit = raid and ("raid" .. i) or ("party" .. i)
        if not raid and i == total then
            break -- party1..party4 plus the player
        end
        local name = UnitName(unit)
        if type(name) == "string" and not Secret.Is(name) and not UnitIsUnit(unit, "player") then
            names[#names + 1] = name
        end
    end
    table.sort(names)
    return names
end

--- Prints the versions known this session: the group's members (with or without Eternity) and
--- the guild members heard from.
function Version.PrintList()
    local own = mine()
    ns.Print(L.VERSION_YOURS:format(EternityUI.version))
    if not own then
        return
    end
    local shown = {}
    if Version.GroupChannel() then
        print(L.VERSION_GROUP)
        for _, name in ipairs(groupNames()) do
            shown[name] = true
            print(line(name, state.known[name], own))
        end
    end
    local guild = {}
    for name, entry in pairs(state.known) do
        if entry.guild and not shown[name] then
            guild[#guild + 1] = name
        end
    end
    if #guild > 0 then
        table.sort(guild, function(a, b)
            local order = Version.Compare(state.known[a].parts, state.known[b].parts)
            if order ~= 0 then
                return order > 0
            end
            return a < b
        end)
        print(L.VERSION_GUILD)
        for _, name in ipairs(guild) do
            print(line(name, state.known[name], own))
        end
    end
    if not Version.GroupChannel() and #guild == 0 then
        print(L.VERSION_NOBODY)
    end
end

--- /et version: asks the group and the guild, then prints the list once they've had time to answer.
function Version.Command()
    if not option("enabled") then
        ns.Print(L.VERSION_OFF)
        Version.PrintList()
        return
    end
    local asked = false
    local group = Version.GroupChannel()
    for _, channel in ipairs({ group or false, "GUILD" }) do
        if channel then
            local result = send(channel, "Q")
            asked = asked or result == "sent" or result == "queued"
        end
    end
    if not asked then
        if Version.Restricted() then
            ns.Print(L.VERSION_RESTRICTED)
        end
        Version.PrintList()
        return
    end
    ns.Print(L.VERSION_ASKING:format(Version.LIST_DELAY))
    C_Timer.After(Version.LIST_DELAY, Version.PrintList)
end

--- The session's known versions, for tests.
function Version.Known()
    return state.known
end

--- The newest version heard this session when it's newer than ours ("0.12.0"), else nil. The
--- options window and the game's settings page show it beside the version.
---@return string?
function EternityUI.NewerVersion()
    return state.newest and state.newest.text or nil
end

--- True once the newer-version line was shown, for tests.
function Version.Notified()
    return state.notified
end

if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    C_ChatInfo.RegisterAddonMessagePrefix(Version.PREFIX)
end

Events.On("CHAT_MSG_ADDON", Version, function(_, prefix, text, channel, sender)
    Version.Receive(prefix, text, channel, sender)
end)

Events.Listen(EternityUI.READY, Version, function()
    C_Timer.After(Version.LOGIN_DELAY, function()
        Version.LoginAnnounce()
        Events.On("GROUP_ROSTER_UPDATE", Version, checkGroup)
        Events.On("PLAYER_GUILD_UPDATE", Version, checkGuild)
    end)
end)

Events.On("PLAYER_REGEN_ENABLED", Version, Version.Flush)
Events.On("ENCOUNTER_END", Version, Version.Flush)

-- Turning the check (or a channel) on announces there; the throttle keeps it from repeating.
Events.Listen(ns.CONFIG_CHANGED, Version, function(_, module, path, value)
    if module ~= CORE or value ~= true then
        return
    end
    if path == "version.enabled" or path == "version.guild" then
        if IsInGuild() then
            send("GUILD", "V")
        end
    end
    if path == "version.enabled" or path == "version.group" then
        local channel = Version.GroupChannel()
        if channel then
            send(channel, "V")
        end
    end
end)
