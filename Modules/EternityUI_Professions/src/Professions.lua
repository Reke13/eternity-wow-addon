-- EternityUI_Professions: the module. It follows the game's trade skill (TRADE_SKILL_SHOW and
-- CLOSE), keeps the open profession's snapshot up to date (Data.lua), shows the window (Ui.lua)
-- and the queue (Queue.lua, QueueUi.lua), and crafts.
--   * Replacing Blizzard's window: ProfessionsFrame is moved into the core's hidden parent
--     (E.Hider) while it isn't visible, as Eternity Bags does with the bank. Moving it while
--     visible would fire its OnHide, which closes the trade skill. Blizzard still shows, hides
--     and updates it; it just can't be seen. "Blizzard's window" gives it back for that visit,
--     and someone else's recipes (a link, the guild, an NPC) always open in it.
--   * Blizzard still calls ShowUIPanel on it when a profession opens. Parked, it is then shown
--     but not visible, and its close later never fires OnHide, so whoever follows it through
--     IsShown or "ProfessionsFrame.Hide" (ItemTree's "View in ItemTree" button) would think it
--     stays open. So it's closed again with HideUIPanel right away (out of combat): inside the
--     hidden parent its OnHide doesn't run, so the trade skill stays open, and the panel
--     manager frees its place.
--   * The professions book opens ProfessionsFrame with no trade skill: it's given back then too.
--   * Crafting calls C_TradeSkillUI.CraftRecipe from a button's OnClick, as Blizzard's Create
--     button does: it needs the player's click, and only works for the open profession.
--   * Switching professions (C_TradeSkillUI.OpenTradeSkill) never happens while a batch is
--     being crafted: the other profession is shown from its snapshot instead.
--   * The end of a batch isn't always announced (a batch can finish with no
--     UPDATE_TRADESKILL_CAST_STOPPED, a refused craft fires nothing), so while one is being
--     crafted the client is asked every so often: no cast and no recasts left means it's over.
-- Disabling the module gives ProfessionsFrame back, live.

---@type string, EternityUIProfessionsNamespace
local addonName, ns = ...
local E = EternityUI
local L = ns.L
local Data, Filters, Queue = ns.Data, ns.Filters, ns.Queue

local TS = Data.TS
local SWITCH_GRACE = 3 -- seconds a TRADE_SKILL_CLOSE is taken as part of a switch we asked for
local WATCH_INTERVAL = 0.5 -- seconds between checks that a batch is still being crafted
local WATCH_IDLE = 2 -- checks in a row with nothing being crafted before the batch is taken as over

---@class EternityUIProfessionsModule: EternityUIModuleDefinition
---@field running boolean?
---@field window EternityUIProfessionsWindow?
---@field queueWindow EternityUIProfessionsQueueWindow?
---@field viewed integer? skill line shown in the window
---@field crafting boolean? a batch is being crafted
---@field craftingRecipe integer?
---@field craftIdle integer? checks in a row that found nothing being crafted
---@field craftWatch boolean? the batch is being watched
---@field blizzardVisit boolean? this visit uses Blizzard's window
---@field switchingUntil number? GetTime() until which a close is part of a switch
---@field closePending boolean? close the profession when the batch ends
---@field bookShown boolean? ProfessionsFrame is showing the professions book
local Module = { schema = ns.OptionsSchema, Data = Data, Filters = Filters, Queue = Queue, Prices = ns.Prices }
ns.Module = Module

local function opt(path)
    return E.store:Get(addonName, path)
end

local function secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

--- Whether the player is casting right now (a secret answer counts as yes).
local function casting()
    if not UnitCastingInfo then
        return false
    end
    local ok, name = pcall(UnitCastingInfo, "player")
    return ok and (secret(name) or name ~= nil)
end

-- State the window reads --------------------------------------------------------------------

---@return EternityUIProfessionsFilterState
function Module:FilterState()
    return Filters.Complete(Data:Bind().filters)
end

---@return EternityUIProfessionsQueueEntry[]
function Module:QueueList()
    return Data:Char().queue
end

--- The skill line of the open profession, when it's the player's own.
---@return integer?
function Module:OpenID()
    if Data.OwnTradeSkillOpen() then
        return Data.OpenProfessionID()
    end
    return nil
end

---@return EternityUIProfessionsSnapshot?
function Module:ViewedSnapshot()
    return self.viewed and Data:Snapshot(self.viewed) or nil
end

--- Whether the window shows the open profession (it can craft), not a saved one.
---@return boolean
function Module:IsViewLive()
    return self.viewed ~= nil and self.viewed == self:OpenID()
end

--- The tabs: the player's professions with a crafting window.
---@return table[]
function Module:ProfessionList()
    local list = Data:Professions()
    -- An open profession the client didn't list (or a snapshot) still gets its tab.
    local seen = {}
    for _, profession in ipairs(list) do
        seen[profession.id] = profession
        local snapshot = Data:Snapshot(profession.id)
        if snapshot then
            if (profession.maxSkill or 0) <= 0 then
                profession.skill, profession.maxSkill = snapshot.skill, snapshot.maxSkill
            end
        end
    end
    local open = self:OpenID()
    local snapshot = open and Data:Snapshot(open)
    if snapshot and not seen[open] then
        list[#list + 1] = { id = open, name = snapshot.name, icon = snapshot.icon }
    end
    return list
end

--- Crafts of a recipe the counted reagents allow (the filters' source).
---@param recipe EternityUIProfessionsRecipe
---@return integer
function Module:CountFor(recipe)
    local source = self:FilterState().source
    return Data.Craftable(recipe, function(item)
        return Data.Have(item, source)
    end)
end

--- Crafts the client can make right now (the open profession's own count, from the bags).
---@param recipe EternityUIProfessionsRecipe
---@return integer
function Module:CraftableNow(recipe)
    if TS.GetCraftableCount and self:IsRecipeOpen(recipe.id) then
        local n = TS.GetCraftableCount(recipe.id)
        if type(n) == "number" and not secret(n) then
            return n
        end
    end
    return Data.Craftable(recipe, function(item)
        return Data.Have(item, "bags")
    end)
end

--- Whether a recipe belongs to the open profession.
---@param recipeID integer
---@return boolean
function Module:IsRecipeOpen(recipeID)
    local open = self:OpenID()
    if not open then
        return false
    end
    local _, snapshot = Data:Recipe(recipeID)
    return snapshot ~= nil and snapshot.id == open
end

--- What the filters ask, for one snapshot.
---@param snapshot EternityUIProfessionsSnapshot?
---@return table
function Module:FilterContext(snapshot)
    local source = self:FilterState().source
    local counts = {}
    local function have(item)
        local n = counts[item]
        if not n then
            n = Data.Have(item, source)
            counts[item] = n
        end
        return n
    end
    return {
        have = have,
        craftable = function(recipe)
            return Data.Craftable(recipe, have)
        end,
        item = Data.Item,
        itemName = Data.ItemName,
        favorite = function(recipeID)
            return Data:IsFavorite(recipeID)
        end,
        topCategory = function(categoryID)
            return snapshot and Data.TopCategory(snapshot, categoryID) or categoryID
        end,
        now = time(),
    }
end

-- Queue -------------------------------------------------------------------------------------

---@return EternityUIProfessionsPlan
function Module:Plan()
    local open = self:OpenID()
    return Queue.Plan(self:QueueList(), {
        open = open,
        crafting = self.crafting or false,
        recipe = function(recipeID)
            return (Data:Recipe(recipeID))
        end,
        craftable = function(recipe)
            return self:CraftableNow(recipe)
        end,
        unmet = function(recipeID)
            return Data.UnmetRequirements(recipeID)
        end,
    })
end

--- The "Craft next" button's text for a plan.
---@param plan EternityUIProfessionsPlan
---@return string
function Module:PlanLabel(plan)
    if plan.action == "craft" then
        local entry = self:QueueList()[plan.index]
        return L.NEXT_CRAFT:format(plan.count, entry and entry.name or "?")
    elseif plan.action == "open" then
        local snapshot = Data:Snapshot(plan.profession)
        return L.NEXT_OPEN:format(snapshot and snapshot.name or "?")
    elseif plan.action == "wait" then
        local left = TS.GetRemainingRecasts and TS.GetRemainingRecasts()
        if type(left) == "number" and not secret(left) and left > 0 then
            return L.NEXT_WAIT_LEFT:format(left)
        end
        return L.NEXT_WAIT
    end
    return L.CRAFT_NEXT
end

function Module:Enqueue(recipe, count)
    local _, snapshot = Data:Recipe(recipe.id)
    if not snapshot then
        return
    end
    Queue.Add(self:QueueList(), recipe, snapshot.id, count)
    if opt("queue.window") then
        self:ShowQueue(true)
    end
    self:RefreshAll()
end

function Module:QueueSetCount(index, count)
    Queue.SetCount(self:QueueList(), index, count)
    self:RefreshAll()
end

function Module:QueueMove(index, delta)
    Queue.Move(self:QueueList(), index, delta)
    self:RefreshAll()
end

function Module:ClearQueue()
    local list = self:QueueList()
    for i = #list, 1, -1 do
        list[i] = nil
    end
    self:RefreshAll()
end

--- "Craft next": does what the plan says. Runs from a click (the button or /click).
function Module:CraftNext()
    if not self.running then
        return
    end
    local plan = self:Plan()
    if plan.action == "craft" then
        local entry = self:QueueList()[plan.index]
        local recipe = entry and Data:Recipe(entry.recipe)
        if recipe then
            self:Craft(recipe, plan.count)
        end
    elseif plan.action == "open" then
        self:OpenProfession(plan.profession)
    end
end

-- Crafting ----------------------------------------------------------------------------------

--- Crafts count of a recipe of the open profession (from a click).
---@param recipe EternityUIProfessionsRecipe
---@param count integer
function Module:Craft(recipe, count)
    if self.crafting or not self:IsRecipeOpen(recipe.id) or not TS.CraftRecipe then
        return
    end
    count = math.max(1, math.min(count or 1, self:CraftableNow(recipe)))
    if count < 1 or self:CraftableNow(recipe) < 1 then
        return
    end
    self.crafting, self.craftingRecipe = true, recipe.id
    TS.CraftRecipe(recipe.id, count, {}, nil)
    self:WatchCraft()
    self:RefreshAll()
end

--- Watches the batch being crafted until it ends (see the header).
function Module:WatchCraft()
    self.craftIdle = 0
    if self.craftWatch then
        return
    end
    self.craftWatch = true
    local function tick()
        if self.running and self.crafting then
            self:CheckCraftEnded()
        end
        if self.running and self.crafting then
            C_Timer.After(WATCH_INTERVAL, tick)
        else
            self.craftWatch = nil
        end
    end
    C_Timer.After(WATCH_INTERVAL, tick)
end

--- One check of the batch: it's over once nothing is cast and nothing is left, twice in a row
--- (a craft takes a moment to start after the click).
function Module:CheckCraftEnded()
    if not self.crafting then
        return
    end
    local left = TS.GetRemainingRecasts and TS.GetRemainingRecasts() or 0
    if secret(left) or left > 0 or casting() then
        self.craftIdle = 0
        return
    end
    self.craftIdle = (self.craftIdle or 0) + 1
    if self.craftIdle >= WATCH_IDLE then
        self:OnCraftStopped()
    end
end

--- The batch ended (finished, interrupted or failed).
function Module:OnCraftStopped()
    if not self.crafting then
        return
    end
    self.crafting, self.craftingRecipe, self.craftIdle = false, nil, 0
    if self.closePending then
        self.closePending = nil
        if TS.CloseTradeSkill and not (self.window and self.window.frame:IsShown()) then
            TS.CloseTradeSkill()
        end
    end
    self:RefreshAll()
end

--- Opens one of the player's professions (from a click), unless a batch is being crafted.
---@param id integer skill line
function Module:OpenProfession(id)
    if self.crafting or not TS.OpenTradeSkill then
        return
    end
    if id == self:OpenID() then
        self:SelectProfession(id)
        return
    end
    self.viewed = id
    self.switchingUntil = GetTime() + SWITCH_GRACE
    TS.OpenTradeSkill(id)
    self:RefreshAll()
end

--- A tab was clicked: show that profession; open it for real when nothing is being crafted.
---@param id integer
function Module:SelectProfession(id)
    self.viewed = id
    if id ~= self:OpenID() and not self.crafting and TS.OpenTradeSkill then
        self:OpenProfession(id)
        return
    end
    self:RefreshAll()
end

-- Windows -----------------------------------------------------------------------------------

function Module:Window()
    if not self.window then
        self.window = ns.Window.New(self)
    end
    return self.window
end

function Module:QueueWindow()
    if not self.queueWindow then
        self.queueWindow = ns.QueueWindow.New(self, self:Window())
    end
    return self.queueWindow
end

--- Whether the player wants the docked queue shown (it is, by default).
---@return boolean
function Module:QueueWanted()
    return opt("queue.window") and Data:Bind().window.queue ~= false
end

--- Shows or hides the docked queue, and remembers it. The professions window then keeps the queue
--- on screen too.
function Module:ShowQueue(show)
    show = show and true or false
    Data:Bind().window.queue = show
    self:QueueWindow().frame:SetShown(show)
    self:Window().frame:SetClampRectInsets(0, show and -ns.QueueWindow.REACH or 0, 0, 0)
    self:RefreshAll()
end

function Module:ToggleQueue()
    self:ShowQueue(not self:QueueWindow().frame:IsShown())
end

function Module:RefreshAll()
    if self.window then
        self.window:Refresh()
    end
    if self.queueWindow then
        self.queueWindow:Refresh()
    end
end

local pending = false
--- Refreshes once at the end of the frame (events often come in bursts).
function Module:RefreshSoon(rescan)
    self.rescan = self.rescan or rescan
    if pending then
        return
    end
    pending = true
    C_Timer.After(0.1, function()
        pending = false
        if not self.running then
            return
        end
        if self.rescan then
            self.rescan = false
            Data:Scan()
        end
        self:RefreshAll()
    end)
end

--- The window was closed (its button or Esc): the profession closes too, unless a batch is still
--- being crafted (then when it ends), or we're switching professions.
function Module:OnWindowHidden()
    if not self.running or self.syncing then
        return
    end
    if not Data.OwnTradeSkillOpen() then
        return
    end
    if self.crafting and opt("queue.keepOpen") then
        self.closePending = true
        return
    end
    if TS.CloseTradeSkill then
        TS.CloseTradeSkill()
    end
end

--- Shows or hides the window without the close side effects.
function Module:SetWindowShown(show)
    local window = self:Window()
    self.syncing = true
    window.frame:SetShown(show and true or false)
    self.syncing = false
end

-- Blizzard's window -------------------------------------------------------------------------

local function blizzardFrame()
    return _G.ProfessionsFrame
end

--- Parks or gives back ProfessionsFrame as the options and this visit want. It's parked only
--- while it can't be seen (see the file's header).
function Module:ApplyBlizzard()
    local frame = blizzardFrame()
    if not frame then
        return
    end
    self:HookBlizzard(frame)
    local want = self.running and opt("window.replace") and not self.blizzardVisit and not self.bookShown
    if want and not E.Hider.IsHidden(frame) and not frame:IsVisible() then
        E.Hider.Hide(frame, addonName)
    elseif not want and E.Hider.IsHidden(frame) then
        E.Hider.Restore(frame, addonName)
    end
end

--- Whether ProfessionsFrame is parked for our window (not the book, not a Blizzard visit).
---@return boolean
function Module:Parked()
    local frame = blizzardFrame()
    return frame ~= nil
            and self.running
            and opt("window.replace")
            and not self.blizzardVisit
            and not self.bookShown
            and E.Hider.IsHidden(frame)
        or false
end

--- Closes ProfessionsFrame again when Blizzard shows it parked (see the file's header).
function Module:CloseParked()
    E.Combat.Run("EternityUI_Professions.closeParked", function()
        local frame = blizzardFrame()
        if frame and self:Parked() and frame:IsShown() and not frame:IsVisible() then
            HideUIPanel(frame)
        end
    end)
end

--- Gives Blizzard's window back on screen: after CloseParked it's no longer shown.
function Module:ShowBlizzard()
    local frame = blizzardFrame()
    if not frame then
        return
    end
    E.Combat.Run("EternityUI_Professions.showBlizzard", function()
        if not frame:IsShown() and Data.OwnTradeSkillOpen() then
            ShowUIPanel(frame)
        end
    end)
end

function Module:HookBlizzard(frame)
    if self.hooked then
        return
    end
    self.hooked = true
    -- The professions book (no trade skill open: the profession ID is 0) is Blizzard's, visible.
    -- Show is hooked as well as OnShow: inside the hidden parent OnShow may not fire.
    local function book()
        if self.running and not Data.OpenProfessionID() and E.Hider.IsHidden(frame) then
            self.bookShown = true
            E.Hider.Restore(frame, addonName)
        end
    end
    frame:HookScript("OnShow", book)
    hooksecurefunc(frame, "Show", function()
        book()
        -- Shown inside the hidden parent (by ShowUIPanel): closed again on the next frame, out of
        -- the panel manager's own call.
        if self:Parked() then
            C_Timer.After(0, function()
                self:CloseParked()
            end)
        end
    end)
    frame:HookScript("OnHide", function()
        if not self.running then
            return
        end
        self.bookShown = nil
        if not self.blizzardVisit then
            self:ApplyBlizzard()
        end
    end)
end

--- "Blizzard's window": Blizzard's for the rest of this visit.
function Module:UseBlizzard()
    if not Data.OwnTradeSkillOpen() then
        return
    end
    self.blizzardVisit = true
    self:SetWindowShown(false)
    self:ApplyBlizzard()
    self:ShowBlizzard()
end

-- Trade skill events -------------------------------------------------------------------------

function Module:OnTradeSkillShow()
    self.switchingUntil = nil
    if Data.ForeignTradeSkillOpen() then
        -- Someone else's recipes: Blizzard's window, as it is.
        self.blizzardVisit = true
        self:ApplyBlizzard()
        self:SetWindowShown(false)
        return
    end
    local frame = blizzardFrame()
    if frame and frame:IsVisible() and not E.Hider.IsHidden(frame) then
        -- Opened from Blizzard's own window (the book's tabs): it stays.
        self.blizzardVisit = true
    end
    if self.blizzardVisit or not opt("window.replace") then
        self:ApplyBlizzard()
        return
    end
    self:ApplyBlizzard()
    -- Blizzard has just shown it: closed now, before anything a frame later (ItemTree's button)
    -- looks at it.
    self:CloseParked()
    local snapshot = Data:Scan()
    self.viewed = snapshot and snapshot.id or self:OpenID() or self.viewed
    self:SetWindowShown(true)
    self:ShowQueue(self:QueueWanted())
    self:RefreshAll()
end

function Module:OnTradeSkillClose()
    if self.switchingUntil and GetTime() < self.switchingUntil then
        -- Part of a switch we asked for: the next TRADE_SKILL_SHOW follows.
        self:RefreshAll()
        return
    end
    self.blizzardVisit = nil
    self.closePending = nil
    self:SetWindowShown(false)
    self:ApplyBlizzard()
end

function Module:OnSpellcast(event, unit, _, spellID)
    if unit ~= "player" or secret(spellID) then
        return
    end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        if Queue.Consume(self:QueueList(), spellID) or spellID == self.craftingRecipe then
            self:RefreshSoon(false)
        end
    elseif spellID == self.craftingRecipe then
        -- Interrupted or failed: the batch is over.
        self:OnCraftStopped()
    end
end

-- Lifecycle ---------------------------------------------------------------------------------

function Module:OnEnable()
    self.running = true
    Data:Bind()
    local events = {
        TRADE_SKILL_SHOW = function()
            self:OnTradeSkillShow()
        end,
        TRADE_SKILL_CLOSE = function()
            self:OnTradeSkillClose()
        end,
        TRADE_SKILL_LIST_UPDATE = function()
            self:RefreshSoon(true)
        end,
        TRADE_SKILL_DATA_SOURCE_CHANGED = function()
            self:RefreshSoon(true)
        end,
        NEW_RECIPE_LEARNED = function()
            self:RefreshSoon(true)
        end,
        SKILL_LINES_CHANGED = function()
            self:RefreshSoon(Data.OwnTradeSkillOpen())
        end,
        BAG_UPDATE_DELAYED = function()
            self:RefreshSoon(false)
        end,
        GET_ITEM_INFO_RECEIVED = function()
            self:RefreshSoon(false)
        end,
        TRADE_SKILL_CRAFT_BEGIN = function(_, recipeID)
            -- Also a craft started elsewhere (Blizzard's window, a macro).
            self.crafting = true
            if recipeID ~= nil and not secret(recipeID) then
                self.craftingRecipe = recipeID
            end
            self:WatchCraft()
            self:RefreshSoon(false)
        end,
        UPDATE_TRADESKILL_CAST_STOPPED = function()
            self:OnCraftStopped()
        end,
        ADDON_LOADED = function(_, name)
            if name == "Blizzard_Professions" then
                self:ApplyBlizzard()
            end
        end,
    }
    for event, fn in pairs(events) do
        E.Events.On(event, self, fn)
    end
    for _, event in ipairs({ "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED" }) do
        E.Events.On(event, self, function(name, ...)
            self:OnSpellcast(name, ...)
        end)
    end
    self:ApplyBlizzard()
    if self.window then
        self.window:Register()
    end
    -- The macro button: /click EternityUIProfessionsCraftNext.
    if not self.clickButton then
        local button = CreateFrame("Button", "EternityUIProfessionsCraftNext", UIParent)
        button:Hide()
        button:SetScript("OnClick", function()
            self:CraftNext()
        end)
        self.clickButton = button
    end
    _G.SLASH_ETERNITYPROFESSIONS1 = "/etprof"
    SlashCmdList.ETERNITYPROFESSIONS = function(input)
        input = string.lower(input or "")
        if input == "queue" or input == "cola" then
            self.viewed = self:OpenID() or self.viewed or (self:ProfessionList()[1] or {}).id
            self:SetWindowShown(true)
            self:ShowQueue(true)
            return
        end
        -- Without a profession open, the window shows what was saved.
        local window = self:Window()
        if window.frame:IsShown() then
            window.frame:Hide()
            return
        end
        self.viewed = self:OpenID() or self.viewed or (self:ProfessionList()[1] or {}).id
        self:SetWindowShown(true)
    end
    -- A profession open when the module starts (enabled from the options).
    if Data.OwnTradeSkillOpen() then
        self:OnTradeSkillShow()
    end
end

function Module:OnDisable()
    self.running = false
    E.Hider.RestoreAll(addonName)
    -- A profession open: Blizzard's window takes it over, on screen.
    self:ShowBlizzard()
    if self.window then
        self:SetWindowShown(false)
    end
    if self.queueWindow then
        self.queueWindow.frame:Hide()
    end
    self.blizzardVisit, self.bookShown, self.closePending = nil, nil, nil
end

function Module:OnConfigChanged(path)
    if not self.running then
        return
    end
    if path == nil or path == "window.replace" then
        if not opt("window.replace") and self.window and self.window.frame:IsShown() and Data.OwnTradeSkillOpen() then
            -- Blizzard's window takes over the open profession.
            self:SetWindowShown(false)
            self:ApplyBlizzard()
            self:ShowBlizzard()
        end
        self:ApplyBlizzard()
    end
    if self.window and self.window.frame:IsShown() then
        self.window.frame:SetScale(opt("window.scale") or 1)
    end
    -- Repaint: the shadow follows its option.
    if self.window then
        self.window.frame:Paint()
    end
    if self.queueWindow then
        self.queueWindow.frame:Paint()
    end
    self:RefreshAll()
end

E:RegisterModule(addonName, Module)
