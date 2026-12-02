-- EternityUI_Gear: the trinket queue. Each trinket slot can have an ordered list of trinkets; when
-- the one worn is spent (on cooldown) the first ready one of the list goes on.
--   * Ready: no cooldown, or only the 30 seconds every trinket gets when put on.
--   * The trinket worn stays while its effect lasts: its buff is on you, or it was used less than
--     its "wait after use" seconds ago. "Keep" pins it; "Priority" lets a trinket higher in the list
--     replace a ready one; a trinket with no use effect is replaced by a ready one above it.
--   * A trinket that isn't in the list was put on by you: it stays while it's ready.
--   * The game doesn't let trinkets swap in combat, so the queue only acts out of combat (it checks
--     again when a fight ends). It also waits while a set is being swapped, and leaves a slot that
--     an automatic set (Events) holds.
-- Pick is pure, so the tests drive it with their own cooldowns.
--
-- Ported from ItemRack Universal 4.60 (public domain) by Gello, Rottenbeer, Roadblock and Bl4ut0.

---@type string, EternityUIGearNamespace
local _, ns = ...
local E = EternityUI
local Items, Data = ns.Items, ns.Data

local EQUIP_LOCKOUT = 30 -- seconds of cooldown a trinket gets when it's put on
local CHECK_EVERY = 1

---@class EternityUIGearQueueEntry
---@field item string
---@field priority boolean?
---@field keep boolean?
---@field delay number? seconds after use it stays on

---@class EternityUIGearQueue
---@field running boolean
---@field ticker table?
local Queue = { running = false, SLOTS = { 13, 14 } }
ns.Queue = Queue

local function secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

--- This character's queues: { on, [13] = { on, items }, [14] = { on, items } }.
---@return table
function Queue.Data()
    local char = Data:Char()
    local q = type(char.queue) == "table" and char.queue or {}
    for _, slot in ipairs(Queue.SLOTS) do
        local s = type(q[slot]) == "table" and q[slot] or {}
        s.items = type(s.items) == "table" and s.items or {}
        q[slot] = s
    end
    char.queue = q
    return q
end

---@param list EternityUIGearQueueEntry[]
---@param item string?
---@return integer?
local function indexOf(list, item)
    if not item then
        return nil
    end
    for i, entry in ipairs(list) do
        if Items.Same(entry.item, item) then
            return i
        end
    end
    for i, entry in ipairs(list) do
        if Items.SameBase(entry.item, item) then
            return i
        end
    end
    return nil
end
Queue.IndexOf = indexOf

--- What the slot should change to, or nil to leave it (pure). state = {
---   worn = item?, carried = { item, ... } (in the bags), taken = { [item key] = true } (not to use),
---   cooldown = function(item) -> remaining, duration, startedAgo,
---   hasUse = function(item) -> boolean, buffOn = function(item) -> boolean }
---@param list EternityUIGearQueueEntry[]
---@param state table
---@return string?
function Queue.Pick(list, state)
    local function ready(item)
        local remaining, duration = state.cooldown(item)
        return remaining <= 0 or duration <= EQUIP_LOCKOUT
    end
    local worn = state.worn
    local current = indexOf(list, worn)
    local wornReady = worn == nil or ready(worn)
    if worn and current then
        local entry = list[current]
        if entry.keep then
            return nil
        end
        if state.buffOn(worn) then
            return nil
        end
        local delay = tonumber(entry.delay) or 0
        local _, _, startedAgo = state.cooldown(worn)
        if delay > 0 and startedAgo and startedAgo <= delay then
            return nil
        end
    elseif worn and wornReady then
        -- Not in the list: the player's own choice, kept while it's ready.
        return nil
    end
    local wornActive = worn ~= nil and state.hasUse(worn)
    for i, entry in ipairs(list) do
        if current and i == current and wornReady then
            return nil
        end
        local canSwap = not wornReady or not current or not wornActive or entry.priority
        if canSwap and not (worn and Items.Same(entry.item, worn)) and ready(entry.item) then
            for _, carried in ipairs(state.carried) do
                local key = Items.Key(carried)
                if Items.Same(carried, entry.item) and not (state.taken and state.taken[key]) then
                    return carried
                end
            end
        end
    end
    return nil
end

-- The game ------------------------------------------------------------------------------------

local function cooldown(item)
    local id = Items.ID(item)
    local get = C_Container and C_Container.GetItemCooldown or _G.GetItemCooldown
    local start, duration = 0, 0
    if id and get then
        start, duration = get(id)
    end
    if secret(start) or secret(duration) or type(start) ~= "number" or type(duration) ~= "number" then
        return nil
    end
    if duration <= 0 then
        return 0, 0, nil
    end
    local now = GetTime()
    return math.max(0, start + duration - now), duration, now - start
end

local function useSpell(item)
    local get = C_Item and C_Item.GetItemSpell or _G.GetItemSpell
    local name = get and get(Items.ID(item) or 0)
    return type(name) == "string" and not secret(name) and name or nil
end

local function buffOn(item)
    local name = useSpell(item)
    if not name or not (C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName) then
        return false
    end
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() then
        return true
    end
    return C_UnitAuras.GetAuraDataBySpellName("player", name, "HELPFUL") ~= nil
end

--- Whether any slot's queue is on.
---@return boolean
function Queue.AnyOn()
    local q = Queue.Data()
    if not q.on then
        return false
    end
    for _, slot in ipairs(Queue.SLOTS) do
        if q[slot].on and #q[slot].items > 0 then
            return true
        end
    end
    return false
end

--- Looks at both trinket slots and swaps what the queues ask for (out of combat only).
function Queue:Check()
    if not self.running or not Queue.AnyOn() then
        return
    end
    local Swap = ns.Swap
    if InCombatLockdown() or Swap.job or Swap.queued or Swap.Blocker() or ns.Module:Paused() then
        return
    end
    local inventory = Swap.Inventory()
    if not inventory then
        return
    end
    local carried = {}
    for _, entry in ipairs(inventory.bags) do
        if entry.equipLoc == "INVTYPE_TRINKET" and not entry.bind then
            carried[#carried + 1] = entry.item
        end
    end
    -- Cooldowns that can't be read leave the queue alone this time.
    local unreadable = false
    local state = {
        carried = carried,
        taken = {},
        cooldown = function(item)
            local remaining, duration, ago = cooldown(item)
            if remaining == nil then
                unreadable = true
                return 0, 0, nil
            end
            return remaining, duration, ago
        end,
        hasUse = function(item)
            return useSpell(item) ~= nil
        end,
        buffOn = buffOn,
    }
    local q = Queue.Data()
    local Auto = ns.Auto
    local held = Auto.active and Data:Get(Auto.active.set)
    local target = {}
    for _, slot in ipairs(Queue.SLOTS) do
        local s = q[slot]
        if s.on and #s.items > 0 and not (held and held.equip[slot] ~= nil) then
            state.worn = inventory.equipped[slot]
            local pick = Queue.Pick(s.items, state)
            if pick and not unreadable then
                target[slot] = pick
                state.taken[Items.Key(pick)] = true
            end
        end
    end
    if next(target) then
        ns.Module:EquipTarget(nil, target, "queue")
    end
end

function Queue:Refresh()
    local on = self.running and Queue.AnyOn()
    if on and not self.ticker then
        self.ticker = C_Timer.NewTicker(CHECK_EVERY, function()
            self:Check()
        end)
    elseif not on and self.ticker then
        self.ticker:Cancel()
        self.ticker = nil
    end
end

function Queue:Start()
    self.running = true
    E.Events.On("PLAYER_REGEN_ENABLED", self, function()
        C_Timer.After(0.5, function()
            self:Check()
        end)
    end)
    E.Events.On("BAG_UPDATE_COOLDOWN", self, function()
        self:Check()
    end)
    self:Refresh()
end

function Queue:Stop()
    self.running = false
    self:Refresh()
end

-- ItemRack ---------------------------------------------------------------------------------------

--- Copies ItemRack's queues for the trinket slots (up to its stop marker), with their options.
---@param user table? ItemRackUser
---@param items table? ItemRackItems (older ItemRack kept the options there, by item ID)
---@return integer how many queues came over
function Queue.Import(user, items)
    if type(user) ~= "table" or type(user.Queues) ~= "table" then
        return 0
    end
    local q = Queue.Data()
    local count = 0
    for _, slot in ipairs(Queue.SLOTS) do
        local source = user.Queues[slot]
        if type(source) == "table" and #q[slot].items == 0 then
            for _, raw in ipairs(source) do
                local id = type(raw) == "table" and raw.id or raw
                if id == 0 or id == "0" then
                    break
                end
                local item = Items.FromLink(tostring(id))
                if item then
                    local opts = type(raw) == "table" and raw
                        or (type(items) == "table" and items[Items.ID(item)])
                        or {}
                    q[slot].items[#q[slot].items + 1] = {
                        item = item,
                        priority = opts.priority and true or nil,
                        keep = opts.keep and true or nil,
                        delay = tonumber(opts.delay),
                    }
                end
            end
            if #q[slot].items > 0 then
                q[slot].on = type(user.QueuesEnabled) == "table" and user.QueuesEnabled[slot] and true or false
                count = count + 1
            end
        end
    end
    if count > 0 then
        q.on = user.EnableQueues ~= "OFF"
    end
    return count
end
