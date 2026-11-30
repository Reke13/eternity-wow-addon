-- EternityUI_Bags: what a supply crate or a crafting writ gives when its quest is handed in: money,
-- items (a Coin Pouch), currencies (Merchant's Favor) and reputation. Shown in their tooltip.
--   * The writs and the sealed crates start a quest: the bags say which (GetContainerItemQuestInfo),
--     and so does the quest's window when it's opened from the item (QUEST_DETAIL).
--   * The quest's money, items and currencies are read from the game by quest
--     (GetQuestLogRewardMoney, GetQuestLogRewardInfo, C_QuestLog.GetQuestRewardCurrencies), and
--     saved from its window (offer and hand-in) for when the game doesn't give them.
--   * No API gives a quest's reputation before it's handed in: the "Reputation with ... increased by"
--     messages right after the hand-in are saved for that quest.
--   * An empty crate becomes a sealed crate once filled: when a crate leaves the bags as an item that
--     starts a quest comes in, the two are linked, and the crate shows its sealed crate's reward.
-- Everything is saved for the whole account in EternityUIBagsDB.rewards.

---@type string, EternityUIBagsNamespace
local _, ns = ...
local L = ns.L

---@class EternityUIBagsRewards
local Rewards = {}
ns.Rewards = Rewards

-- How close (seconds) a reputation or currency gain has to be to a hand-in to count as its reward.
Rewards.PAIR_GAP = 3

local function secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local function number(value)
    if secret(value) or type(value) ~= "number" then
        return nil
    end
    return value
end

local function text(value)
    if secret(value) or type(value) ~= "string" or value == "" then
        return nil
    end
    return value
end

--- The saved rewards: quests[questID] = { money, items = { {id, count} }, currencies = { [id] = n },
--- factions = { [name] = n } }, items[itemID] = questID, crates[crateID] = sealed crate itemID,
--- seen[crateID] = true for the crates whose tooltip was shown.
function Rewards.Bind()
    local db = ns.Inventory:Bind()
    local saved = type(db.rewards) == "table" and db.rewards or {}
    for _, key in ipairs({ "quests", "items", "crates", "seen" }) do
        saved[key] = type(saved[key]) == "table" and saved[key] or {}
    end
    db.rewards = saved
    return saved
end

-- Reading the game --------------------------------------------------------------------------

local function itemIDOf(link)
    link = text(link)
    return link and tonumber(link:match("item:(%d+)")) or nil
end

-- Currencies from a list of QuestRewardCurrencyInfo, into `into` ([id] = amount).
local function addCurrencies(into, list)
    if type(list) ~= "table" then
        return
    end
    for _, info in ipairs(list) do
        local id = type(info) == "table" and number(info.currencyID)
        local amount = id and (number(info.totalRewardAmount) or number(info.baseRewardAmount))
        if amount and amount > 0 then
            into[id] = amount
        end
    end
end

local function isEmpty(reward)
    return not reward.money and #reward.items == 0 and next(reward.currencies) == nil
end

local requested = {}

--- What the game says a quest gives, by its ID: money, items and currencies (no reputation). Nil
--- when it says nothing (the quest isn't loaded: it's asked for, the next tooltip may have it).
---@param questID integer
---@return table?
function Rewards.Live(questID)
    local reward = { items = {}, currencies = {} }
    if _G.GetQuestLogRewardMoney then
        local ok, money = pcall(_G.GetQuestLogRewardMoney, questID)
        money = ok and number(money)
        reward.money = money and money > 0 and money or nil
    end
    if _G.GetNumQuestLogRewards and _G.GetQuestLogRewardInfo then
        local ok, count = pcall(_G.GetNumQuestLogRewards, questID)
        for i = 1, ok and number(count) or 0 do
            local _, _, quantity, _, _, id = _G.GetQuestLogRewardInfo(i, questID)
            id = number(id)
            if id then
                reward.items[#reward.items + 1] = { id, number(quantity) or 1 }
            end
        end
    end
    local currencies = C_QuestLog and C_QuestLog.GetQuestRewardCurrencies
    if currencies then
        local ok, list = pcall(currencies, questID)
        addCurrencies(reward.currencies, ok and list)
    end
    if isEmpty(reward) then
        if not requested[questID] and C_QuestLog and C_QuestLog.RequestLoadQuestByID then
            requested[questID] = true
            pcall(C_QuestLog.RequestLoadQuestByID, questID)
        end
        return nil
    end
    return reward
end

--- What the open quest window says its quest gives (the offer or the hand-in): money, items and
--- currencies. Nil when it gives none of them.
---@return table?
function Rewards.FromWindow()
    local reward = { items = {}, currencies = {} }
    local money = _G.GetRewardMoney and number(_G.GetRewardMoney())
    reward.money = money and money > 0 and money or nil
    if _G.GetNumQuestRewards and _G.GetQuestItemLink then
        for i = 1, number(_G.GetNumQuestRewards()) or 0 do
            local id = itemIDOf(_G.GetQuestItemLink("reward", i))
            local count = _G.GetQuestItemInfo and select(3, _G.GetQuestItemInfo("reward", i))
            if id then
                reward.items[#reward.items + 1] = { id, number(count) or 1 }
            end
        end
    end
    local info = C_QuestOffer and C_QuestOffer.GetQuestRewardCurrencyInfo
    if info then
        local list = {}
        -- No count of them in this client: read until there's none.
        for i = 1, 10 do
            local ok, currency = pcall(info, "reward", i)
            if not ok or type(currency) ~= "table" then
                break
            end
            list[#list + 1] = currency
        end
        addCurrencies(reward.currencies, list)
    end
    return not isEmpty(reward) and reward or nil
end

-- Learning ----------------------------------------------------------------------------------

--- Saves what a quest's window says it gives (keeps the reputation saved before).
---@param questID integer
---@param reward table
function Rewards.Learn(questID, reward)
    local quests = Rewards.Bind().quests
    local saved = quests[questID] or {}
    saved.money, saved.items, saved.currencies = reward.money, reward.items, reward.currencies
    quests[questID] = saved
end

--- Saves a reputation gain of a quest's hand-in (the last one counts: a bonus can change it).
---@param questID integer
---@param faction string
---@param amount integer
function Rewards.LearnFaction(questID, faction, amount)
    local quests = Rewards.Bind().quests
    local saved = quests[questID] or { items = {}, currencies = {} }
    saved.factions = saved.factions or {}
    saved.factions[faction] = amount
    quests[questID] = saved
end

-- "Reputation with %s increased by %d." as a pattern: the faction and the amount.
local function factionPattern()
    local format = text(_G.FACTION_STANDING_INCREASED)
    if not format then
        return nil
    end
    local pattern = format:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    pattern = pattern:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
    return "^" .. pattern
end

--- The faction and the amount of a "Reputation with ... increased by ..." message, or nil.
---@param message string
---@return string? faction
---@return integer? amount
function Rewards.ParseFaction(message)
    message = text(message)
    local pattern = message and factionPattern()
    if not pattern then
        return nil
    end
    local faction, amount = message:match(pattern)
    if not faction then
        return nil
    end
    return faction, tonumber(amount)
end

-- Gains that came before a hand-in ({ time, faction, amount }), and the last hand-in.
local recent, lastTurnIn = {}, nil

local function now()
    return GetTime()
end

--- A reputation message: saved for the quest handed in right before, or kept a moment for the
--- hand-in that comes right after.
---@param message string
function Rewards.OnFactionMessage(message)
    local faction, amount = Rewards.ParseFaction(message)
    if not faction or not amount then
        return
    end
    if lastTurnIn and now() - lastTurnIn.time <= Rewards.PAIR_GAP then
        Rewards.LearnFaction(lastTurnIn.questID, faction, amount)
        return
    end
    recent[#recent + 1] = { time = now(), faction = faction, amount = amount }
    while #recent > 5 do
        table.remove(recent, 1)
    end
end

--- A quest handed in: its money, and the reputation messages that came just before.
---@param questID integer
---@param money integer?
function Rewards.OnTurnIn(questID, money)
    questID = number(questID)
    if not questID then
        return
    end
    lastTurnIn = { questID = questID, time = now() }
    local saved = Rewards.Bind().quests[questID]
    money = number(money)
    if money and money > 0 then
        saved = saved or { items = {}, currencies = {} }
        saved.money = money
        Rewards.Bind().quests[questID] = saved
    end
    for _, gain in ipairs(recent) do
        if now() - gain.time <= Rewards.PAIR_GAP then
            Rewards.LearnFaction(questID, gain.faction, gain.amount)
        end
    end
    recent = {}
end

--- The quest window opened (from an item, the offer; or the hand-in): which item starts the
--- quest, and what the window says it gives.
---@param startItemID integer?
function Rewards.OnQuestWindow(startItemID)
    local questID = _G.GetQuestID and number(_G.GetQuestID())
    if not questID or questID == 0 then
        return
    end
    startItemID = number(startItemID)
    if startItemID and startItemID > 0 then
        Rewards.Bind().items[startItemID] = questID
    end
    local reward = Rewards.FromWindow()
    if reward then
        Rewards.Learn(questID, reward)
    end
end

-- The quest-starting items and the seen crates in the bags at the last scan: [itemID] = count.
local lastStarters, lastCrates = nil, nil

--- Reads which bag items start a quest, and links a crate that just left the bags to the
--- quest-starting item that just came in (the crate filled into its sealed crate).
function Rewards.ScanBags()
    local container = C_Container
    if not container or not container.GetContainerItemQuestInfo then
        return
    end
    local saved = Rewards.Bind()
    local starters, crates = {}, {}
    for _, bag in ipairs(ns.Inventory.PlayerBags()) do
        for slot = 1, container.GetContainerNumSlots(bag) or 0 do
            local id = number(container.GetContainerItemID(bag, slot))
            if id then
                local info = container.GetContainerItemInfo(bag, slot)
                local count = type(info) == "table" and number(info.stackCount) or 1
                local quest = container.GetContainerItemQuestInfo(bag, slot)
                local questID = type(quest) == "table" and number(quest.questID)
                if questID and questID > 0 then
                    saved.items[id] = questID
                    starters[id] = (starters[id] or 0) + count
                elseif saved.seen[id] then
                    crates[id] = (crates[id] or 0) + count
                end
            end
        end
    end
    if lastStarters then
        local gone, came = {}, {}
        for id, count in pairs(lastCrates) do
            if (crates[id] or 0) < count then
                gone[#gone + 1] = id
            end
        end
        for id, count in pairs(starters) do
            if count > (lastStarters[id] or 0) then
                came[#came + 1] = id
            end
        end
        -- Only when it's clear: one crate out, one sealed crate in.
        if #gone == 1 and #came == 1 then
            saved.crates[gone[1]] = came[1]
        end
    end
    lastStarters, lastCrates = starters, crates
end

-- The tooltip --------------------------------------------------------------------------------

--- What a quest gives: what the game says now, with what was saved (the reputation always is).
---@param questID integer
---@return table?
function Rewards.Of(questID)
    local saved = Rewards.Bind().quests[questID]
    local live = Rewards.Live(questID)
    if not saved and not live then
        return nil
    end
    local base = live or saved
    return {
        money = base.money or (saved and saved.money),
        items = base.items or {},
        currencies = base.currencies or {},
        factions = saved and saved.factions or {},
    }
end

--- The quest an item's hand-in counts for: the quest it starts, or for an empty crate the one its
--- sealed crate starts. Nil when it isn't known yet.
---@param itemID integer
---@return integer?
function Rewards.QuestOf(itemID)
    local saved = Rewards.Bind()
    if saved.items[itemID] then
        return saved.items[itemID]
    end
    local sealed = saved.crates[itemID]
    return sealed and saved.items[sealed] or nil
end

local function currencyText(id)
    local info = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(id)
    local name = type(info) == "table" and text(info.name) or L.CURRENCY_N:format(id)
    local icon = type(info) == "table" and number(info.iconFileID)
    return icon and ("|T" .. icon .. ":0|t " .. name) or name
end

local function moneyText(money)
    local coins = _G.GetCoinTextureString
    return coins and coins(money) or tostring(money)
end

--- The reward lines of a crate or a writ: what its hand-in gives, or that it hasn't been seen yet.
--- Nothing for an item that starts no quest and isn't a crate.
---@param tip GameTooltip
---@param itemID integer
---@param data table? the tooltip data
---@return boolean added
function Rewards.AddLines(tip, itemID, data)
    local saved = Rewards.Bind()
    local questID = Rewards.QuestOf(itemID)
    local crate = saved.seen[itemID] or (not questID and ns.Supplies.Needs(itemID, tip, data) ~= nil)
    if crate and not saved.seen[itemID] then
        saved.seen[itemID] = true
    end
    if not questID and not crate then
        return false
    end
    local reward = questID and Rewards.Of(questID)
    tip:AddLine(" ")
    tip:AddLine(L.REWARD_TITLE, 1, 0.82, 0)
    if not reward then
        tip:AddLine(crate and L.REWARD_UNKNOWN_CRATE or L.REWARD_UNKNOWN, 0.6, 0.6, 0.6, true)
        return true
    end
    if reward.money then
        tip:AddLine(moneyText(reward.money), 1, 1, 1)
    end
    for _, item in ipairs(reward.items) do
        local count = item[2] > 1 and (item[2] .. " × ") or ""
        tip:AddLine(count .. ns.Supplies.MaterialText(item[1]), 1, 1, 1)
    end
    local ids = {}
    for id in pairs(reward.currencies) do
        ids[#ids + 1] = id
    end
    table.sort(ids)
    for _, id in ipairs(ids) do
        tip:AddLine(reward.currencies[id] .. " × " .. currencyText(id), 1, 1, 1)
    end
    local factions = {}
    for name in pairs(reward.factions) do
        factions[#factions + 1] = name
    end
    table.sort(factions)
    for _, name in ipairs(factions) do
        tip:AddLine(L.REWARD_REPUTATION:format(reward.factions[name], name), 0.25, 1, 0.25)
    end
    if #factions == 0 then
        tip:AddLine(L.REWARD_NO_REPUTATION, 0.6, 0.6, 0.6, true)
    end
    return true
end

-- Events -------------------------------------------------------------------------------------

local EVENTS = { "QUEST_DETAIL", "QUEST_COMPLETE", "QUEST_TURNED_IN", "CHAT_MSG_COMBAT_FACTION_CHANGE" }

--- Follows the quest windows, the hand-ins and the reputation messages.
function Rewards.Install()
    if Rewards.events then
        return
    end
    local events = CreateFrame("Frame")
    for _, event in ipairs(EVENTS) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event, ...)
        if not Rewards.active then
            return
        end
        if event == "QUEST_DETAIL" then
            Rewards.OnQuestWindow(...)
        elseif event == "QUEST_COMPLETE" then
            Rewards.OnQuestWindow(nil)
        elseif event == "QUEST_TURNED_IN" then
            local questID, _, money = ...
            Rewards.OnTurnIn(questID, money)
        else
            Rewards.OnFactionMessage((...))
        end
    end)
    Rewards.events = events
end
