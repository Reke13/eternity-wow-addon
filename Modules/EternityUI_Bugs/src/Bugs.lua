-- EternityUI_Bugs: collects the game's Lua errors, warnings and blocked actions (Recorder) and
-- lists them in a tab of the module's options (List). This file starts and stops them and tells
-- the player when one comes in.
-- Nothing of Blizzard's is replaced: its error window keeps working as before (the "Display Lua
-- errors" setting still decides whether it pops up), and disabling the module only stops the
-- collecting.

---@type string, EternityUIBugsNamespace
local addonName, ns = ...
local E = EternityUI
local L, Recorder, List, opt = ns.L, ns.Recorder, ns.List, ns.opt

local CHAT_EVERY = 10 -- seconds between chat notices: what comes in between waits for one line
local MESSAGE_LENGTH = 80
local MAX_GROUPS = 4 -- addons named in one line; the rest are added up

---@class EternityUIBugsModule: EternityUIModuleDefinition
local Module = {
    schema = ns.OptionsSchema,
    tabs = { { key = List.TAB, text = L.TAB, build = List.Build } },
}
-- Internals reachable from the tests.
Module.Recorder, Module.List = Recorder, List

local lastNotice = -math.huge
local pending ---@type table? errors waiting for the next chat line, by addon
local waiting = false -- a timer will print them

local function short(text)
    local line = text:match("^[^\n]*") or text
    -- The file path is long and the same for every error of an addon: keep its name and line.
    line = line:gsub("^Interface[/\\]AddOns[/\\]", "")
    if #line > MESSAGE_LENGTH then
        line = line:sub(1, MESSAGE_LENGTH - 3) .. "..."
    end
    return line
end

--- The name the chat gives an error's origin.
---@param entry EternityUIBugsEntry
---@return string
function Module.OriginName(entry)
    local addon = Recorder.Origin(entry)
    if addon == nil then
        return L.ORIGIN_UNKNOWN
    elseif addon == "Macro" then
        return L.ORIGIN_MACRO
    end
    return addon
end

--- "3 errors from WeakAuras, 1 from EternityUI_Bags": most errors first, the rest added up.
---@param groups { name: string, count: integer, order: integer }[]
---@return string
function Module.Summary(groups)
    local sorted = {}
    for i, group in ipairs(groups) do
        sorted[i] = group
    end
    table.sort(sorted, function(a, b)
        if a.count ~= b.count then
            return a.count > b.count
        end
        return a.order < b.order
    end)
    local shown = #sorted > MAX_GROUPS + 1 and MAX_GROUPS or #sorted
    local parts = {}
    for i = 1, shown do
        local group = sorted[i]
        local format = i > 1 and L.GROUP_MORE or group.count == 1 and L.GROUP_FIRST_one or L.GROUP_FIRST_other
        parts[i] = format:format(group.count, group.name)
    end
    if shown < #sorted then
        local rest = 0
        for i = shown + 1, #sorted do
            rest = rest + sorted[i].count
        end
        parts[#parts + 1] = L.GROUP_REST:format(rest, #sorted - shown)
    end
    return table.concat(parts, L.GROUP_SEPARATOR)
end

--- The chat line for what's waiting: one error says what it was, several are counted by addon.
---@param batch table
---@return string
function Module.ChatLine(batch)
    if batch.total == 1 then
        local entry, name = batch.entry, batch.groups[1].name
        if batch.isNew or entry.count == 1 then
            return L.NEW:format(name, short(entry.message))
        end
        return L.AGAIN:format(name, entry.count)
    end
    return L.GROUPED:format(Module.Summary(batch.groups))
end

local function flush()
    waiting = false
    local batch = pending
    pending = nil
    if not (batch and Recorder.running) then
        return
    end
    lastNotice = GetTime()
    print(Module.ChatLine(batch))
end

--- Counts an error for the chat. The first one in a while is said at once; the ones that come
--- in the next seconds wait and are said together in one line.
---@param entry EternityUIBugsEntry
---@param isNew boolean
function Module.Queue(entry, isNew)
    local batch = pending or { total = 0, groups = {}, byName = {} }
    pending = batch
    local name = Module.OriginName(entry)
    local group = batch.byName[name]
    if not group then
        group = { name = name, count = 0, order = #batch.groups + 1 }
        batch.groups[group.order] = group
        batch.byName[name] = group
    end
    group.count = group.count + 1
    batch.total = batch.total + 1
    batch.entry, batch.isNew = entry, isNew
    if waiting then
        return
    end
    local wait = lastNotice + CHAT_EVERY - GetTime()
    if wait <= 0 then
        flush()
    else
        waiting = true
        C_Timer.After(wait, flush)
    end
end

--- A new error (or a known one again): chat line, sound and the list, as the options say.
---@param entry EternityUIBugsEntry
---@param isNew boolean new this session
function Module.Notify(entry, isNew)
    List.Schedule()
    if opt("notify.chat") then
        Module.Queue(entry, isNew)
    end
    if isNew and opt("notify.sound") and SOUNDKIT then
        PlaySound(SOUNDKIT.RAID_WARNING, "Master")
    end
    if isNew and opt("notify.open") and not InCombatLockdown() and not List.IsShown() then
        List.Open()
    end
end

function Module:OnEnable()
    Recorder.onAdd = Module.Notify
    for _, event in ipairs(Recorder.EVENTS) do
        E.Events.On(event, self, Recorder.OnBlocked)
    end
    Recorder.Start()
    Recorder.Trim()
end

function Module:OnDisable()
    Recorder.onAdd = nil
    pending = nil
    Recorder.Stop()
end

function Module:OnConfigChanged(path)
    if path == nil or path == "capture.limit" then
        Recorder.Trim()
    end
    List.Apply()
end

_G.SLASH_ETERNITYBUGS1 = "/etbugs"
SlashCmdList.ETERNITYBUGS = function()
    List.Open()
end

E:RegisterModule(addonName, Module)
