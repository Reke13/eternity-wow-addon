-- EternityUI_Gear: puts sets on and takes them off in the game.
--   * Swapping is never done in combat (the game blocks it outside a secure action): a request
--     made in combat waits for its end in the core's combat queue (E.Combat.Run, one key, so only
--     the latest request runs). While dead, casting or with an item on the cursor it waits too.
--   * A swap works in passes: each pass takes a fresh look at the inventory, plans (Plan.lua) and
--     makes the moves that touch nothing locked or already moved in that pass. The next pass comes
--     when the game says items moved, or a moment later. It ends when nothing is left to move, or
--     after a few seconds with what couldn't be done.
--   * What was worn before a set is kept (Data before[name]) so the set can be taken off again.
--
-- Ported from ItemRack Universal 4.60 (public domain) by Gello, Rottenbeer, Roadblock and Bl4ut0.

---@type string, EternityUIGearNamespace
local _, ns = ...
local E = EternityUI
local Items, Plan, Data = ns.Items, ns.Plan, ns.Data

local COMBAT_KEY = "EternityUI_Gear.swap"
local PASS_DELAY = 0.15
local GIVE_UP = 6 -- seconds a swap may take before what's left is reported
local MAX_TRIES = 3 -- times the game may refuse a slot before it's given up
local WAIT_LIMIT = 120 -- seconds a swap waits for the player to be able to swap

---@class EternityUIGearSwap
---@field job table? the swap being done: { name, equip, kind, started, missing, done }
---@field queued table? the swap waiting for the end of combat
---@field onDone fun(job: table)? called when a swap ends
local Swap = {}
ns.Swap = Swap

local function secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local BagIndex = Enum and Enum.BagIndex or {}

--- The player's normal bags (backpack and bags 1-4).
---@return integer[]
function Swap.Bags()
    local list = {}
    for bag = BagIndex.Backpack or 0, BagIndex.Bag_4 or 4 do
        list[#list + 1] = bag
    end
    return list
end

--- The bank's bags while it's open (its tabs, or the old bank and its bags).
---@return integer[]
function Swap.BankBags()
    local list = {}
    if not Swap.bankOpen then
        return list
    end
    local types = Enum and Enum.BankType
    if C_Bank and C_Bank.FetchPurchasedBankTabData and types and types.Character then
        for _, tab in ipairs(C_Bank.FetchPurchasedBankTabData(types.Character) or {}) do
            list[#list + 1] = tab.ID
        end
    end
    if #list == 0 then
        if BagIndex.Bank then
            list[#list + 1] = BagIndex.Bank
        end
        for bag = (BagIndex.BankBag_1 or 6), (BagIndex.BankBag_7 or 12) do
            list[#list + 1] = bag
        end
    end
    return list
end

local equipLocCache = {}

--- The INVTYPE_* of an item (stored form, link or ID), or nil.
---@param item string|integer?
---@return string?
function Swap.EquipLoc(item)
    local id = Items.ID(item)
    if not id then
        return nil
    end
    local cached = equipLocCache[id]
    if cached ~= nil then
        return cached or nil
    end
    local getInstant = C_Item and C_Item.GetItemInfoInstant or _G.GetItemInfoInstant
    local loc = getInstant and select(4, getInstant(id))
    if type(loc) ~= "string" or secret(loc) then
        return nil
    end
    equipLocCache[id] = loc ~= "" and loc or false
    return loc ~= "" and loc or nil
end

--- Whether putting on a bag item would bind it (bind on equip, not bound yet). The game asks the
--- player to confirm that, so a swap never does it: the item is reported instead.
---@param info table C_Container.GetContainerItemInfo's answer
---@return boolean
function Swap.WouldBind(info)
    if info.isBound ~= false then
        return false
    end
    local getInfo = C_Item and C_Item.GetItemInfo or _G.GetItemInfo
    if not getInfo then
        return false
    end
    local bindType = select(14, getInfo(info.hyperlink))
    return bindType == 2 and not secret(bindType)
end

local function containerItem(bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if type(info) ~= "table" or secret(info.hyperlink) then
        return nil
    end
    return info
end

local function scanContainers(bags, list, free)
    for _, bag in ipairs(bags) do
        local slots = C_Container.GetContainerNumSlots(bag) or 0
        local family = 0
        if free and C_Container.GetContainerNumFreeSlots then
            local _, f = C_Container.GetContainerNumFreeSlots(bag)
            family = type(f) == "number" and not secret(f) and f or 0
        end
        for slot = 1, slots do
            local info = containerItem(bag, slot)
            if info then
                local item = Items.FromLink(info.hyperlink)
                local loc = item and Swap.EquipLoc(item)
                if item and loc and #Items.SlotsFor(loc) > 0 then
                    list[#list + 1] = {
                        bag = bag,
                        slot = slot,
                        item = item,
                        equipLoc = loc,
                        locked = info.isLocked,
                        bind = Swap.WouldBind(info),
                    }
                end
            elseif free and family == 0 then
                free[#free + 1] = { bag = bag, slot = slot }
            end
        end
    end
end

--- What is worn now: { [slot] = item }. nil when the client hides it (secret).
---@return table<integer, string>?
function Swap.Equipped()
    local worn = {}
    for _, slot in ipairs(Items.SLOTS) do
        local link = GetInventoryItemLink("player", slot)
        if secret(link) then
            return nil
        end
        worn[slot] = Items.FromLink(link)
    end
    return worn
end

--- The inventory as Plan.Build reads it.
---@return table?
function Swap.Inventory()
    local equipped = Swap.Equipped()
    if not equipped then
        return nil
    end
    local inventory = { equipped = equipped, bags = {}, free = {}, bank = {}, equipLoc = Swap.EquipLoc }
    scanContainers(Swap.Bags(), inventory.bags, inventory.free)
    scanContainers(Swap.BankBags(), inventory.bank, nil)
    return inventory
end

-- Moves ---------------------------------------------------------------------------------------

local function bagLocked(bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    return type(info) == "table" and info.isLocked and true or false
end

local function slotLocked(slot)
    return IsInventoryItemLocked(slot) and true or false
end

-- Whether a move touches something locked or already moved this pass.
local function blocked(move, touched)
    local spots = { "s" .. move.slot }
    if move.from then
        spots[#spots + 1] = "s" .. move.from
    end
    if move.bag then
        spots[#spots + 1] = "b" .. move.bag .. ":" .. move.bagSlot
    end
    for _, spot in ipairs(spots) do
        if touched[spot] then
            return true
        end
    end
    if slotLocked(move.slot) or move.from and slotLocked(move.from) then
        return true
    end
    if move.kind == "bag" and bagLocked(move.bag, move.bagSlot) then
        return true
    end
    return false, spots
end

--- Makes one move. Returns false if the game didn't take it.
---@param move EternityUIGearMove
---@return boolean
function Swap.Do(move)
    ClearCursor()
    if move.kind == "bag" then
        C_Container.PickupContainerItem(move.bag, move.bagSlot)
        if not CursorHasItem() then
            return false
        end
        local canGo = C_PaperDollInfo and C_PaperDollInfo.CursorCanGoInSlot
        if canGo and not canGo(move.slot) then
            ClearCursor()
            return false
        end
        PickupInventoryItem(move.slot)
    elseif move.kind == "swap" then
        PickupInventoryItem(move.from)
        if not CursorHasItem() then
            return false
        end
        PickupInventoryItem(move.slot)
    elseif move.kind == "unequip" then
        PickupInventoryItem(move.slot)
        if not CursorHasItem() then
            return false
        end
        C_Container.PickupContainerItem(move.bag, move.bagSlot)
    end
    -- Whatever the game refused stays on the cursor: it goes back where it was.
    if CursorHasItem() then
        ClearCursor()
        return false
    end
    return true
end

-- The swap ------------------------------------------------------------------------------------

--- Why a swap can't happen right now, or nil.
---@return string?
function Swap.Blocker()
    if InCombatLockdown() then
        return "combat"
    end
    if UnitIsDeadOrGhost("player") then
        return "dead"
    end
    if UnitCastingInfo and UnitCastingInfo("player") or UnitChannelInfo and UnitChannelInfo("player") then
        return "casting"
    end
    if CursorHasItem() or (GetCursorInfo and GetCursorInfo()) then
        return "cursor"
    end
    return nil
end

local function finish(job)
    if Swap.job ~= job then
        return
    end
    Swap.job = nil
    if Swap.ticker then
        Swap.ticker:Cancel()
        Swap.ticker = nil
    end
    if Swap.onDone then
        Swap.onDone(job)
    end
end

--- One pass of the swap being done (see the note at the top).
function Swap.Pass()
    local job = Swap.job
    if not job then
        return
    end
    if InCombatLockdown() then
        -- A fight started halfway: the rest waits for its end.
        Swap.job = nil
        Swap.Request(job)
        return
    end
    local inventory = Swap.Inventory()
    if not inventory then
        return
    end
    local planned, missing = Plan.Build(job.equip, inventory)
    job.missing = missing
    -- A slot the game refused a few times is given up (an off hand without dual wield...); the rest
    -- goes on.
    job.failures = job.failures or {}
    local moves, listed = {}, {}
    for _, entry in ipairs(missing) do
        listed[entry.slot] = true
    end
    local function refuse(move)
        if not listed[move.slot] then
            listed[move.slot] = true
            missing[#missing + 1] =
                { slot = move.slot, item = move.item or inventory.equipped[move.slot], where = "refused" }
        end
    end
    for _, move in ipairs(planned) do
        if (job.failures[move.slot] or 0) >= MAX_TRIES then
            refuse(move)
        else
            moves[#moves + 1] = move
        end
    end
    if #moves == 0 then
        job.done = #planned == 0
        finish(job)
        return
    end
    local now = GetTime()
    if Swap.Blocker() then
        -- Waiting for the player (dead, casting, an item on the cursor) doesn't count, for a while.
        if now - job.requested < WAIT_LIMIT then
            job.started = now
            return
        end
    end
    if now - job.started > GIVE_UP then
        -- What is still to move is what the game wouldn't take.
        for _, move in ipairs(moves) do
            refuse(move)
        end
        job.done = false
        finish(job)
        return
    end
    if Swap.Blocker() then
        return
    end
    local touched = {}
    for _, move in ipairs(moves) do
        local isBlocked, spots = blocked(move, touched)
        if isBlocked then
            break
        end
        if not Swap.Do(move) then
            job.failures[move.slot] = (job.failures[move.slot] or 0) + 1
            break
        end
        for _, spot in ipairs(spots) do
            touched[spot] = true
        end
        -- A move that changes the off hand or two-hander can move other things: plan again next pass.
        if move.slot == 16 or move.slot == 17 then
            break
        end
    end
end

local function startTicker()
    if Swap.ticker then
        return
    end
    Swap.ticker = C_Timer.NewTicker(PASS_DELAY, Swap.Pass)
end

--- Starts a swap now (out of combat). job = { name, equip, kind = "equip"|"unequip"|"auto" }.
---@param job table
function Swap.Start(job)
    if Swap.job then
        -- A newer request replaces the one in progress; what moved already stays.
        Swap.job = nil
    end
    job.started = GetTime()
    job.requested = job.started
    job.queued = nil
    Swap.queued = nil
    Swap.job = job
    Swap.Pass()
    if Swap.job == job then
        startTicker()
    end
end

--- Asks for a swap: now, or when the fight ends.
---@param job table
---@return "now"|"combat"
function Swap.Request(job)
    if InCombatLockdown() then
        job.queued = true
        Swap.queued = job
        E.Combat.Run(COMBAT_KEY, function()
            Swap.Start(job)
        end)
        return "combat"
    end
    Swap.Start(job)
    return "now"
end

--- Events that mean items moved: the next pass comes at once.
-- Each of our own moves fires these events too, so one pass at most every PASS_DELAY: a pass
-- per event would retry a refused move every frame.
function Swap.OnInventoryChanged()
    if Swap.job and not Swap.soon then
        Swap.soon = true
        C_Timer.After(PASS_DELAY, function()
            Swap.soon = false
            Swap.Pass()
        end)
    end
end

--- The set's slots as worn now (to take it off later): { [slot] = item or 0 }.
---@param equip table<integer, any>
---@return table<integer, string|integer>
function Swap.Snapshot(equip)
    local worn = Swap.Equipped() or {}
    local before = {}
    for slot in pairs(equip) do
        if type(slot) == "number" then
            before[slot] = worn[slot] or 0
        end
    end
    return before
end

--- Whether the set is worn as saved.
---@param name string
---@return boolean
function Swap.IsWorn(name)
    local set = Data:Get(name)
    local worn = Swap.Equipped()
    return set ~= nil and worn ~= nil and Plan.IsWorn(set.equip, worn)
end
