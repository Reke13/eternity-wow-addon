-- EternityUI_Gear: the module. Equipment sets that go on with a click, a key, a command or by
-- themselves (Auto.lua), in combat too: what the game doesn't allow in a fight waits for its end
-- (Swap.lua), and a set's key swaps its weapons at once (Keys.lua).
--   * ItemRack: while it's loaded, this module doesn't fight it: no keys, no automatic sets, no
--     strip by the character frame. The window offers to bring its sets over and to turn it off.
--   * Blizzard's equipment manager: a set that went on whole is saved there too, by name (option),
--     so Eternity Bags marks its items, /equipset and macros know it, and Eternity Discs can hold
--     it. Only sets made here are changed or deleted there.
-- Disabling the module stops all of it; Blizzard's character frame was never touched.
--
-- Ported from ItemRack Universal 4.60 (public domain) by Gello, Rottenbeer, Roadblock and Bl4ut0.

---@type string, EternityUIGearNamespace
local addonName, ns = ...
local E = EternityUI
local L = ns.L
local Items, Plan, Data, Swap, Keys, Auto = ns.Items, ns.Plan, ns.Data, ns.Swap, ns.Keys, ns.Auto

---@class EternityUIGearModule: EternityUIModuleDefinition
---@field running boolean?
---@field window table?
local Module = {
    schema = ns.OptionsSchema,
    Data = Data,
    Plan = Plan,
    Items = Items,
    Swap = Swap,
    Auto = Auto,
    Keys = Keys,
    Notify = ns.Notify,
    Strip = ns.Strip,
    MinimapButton = ns.MinimapButton,
    Queue = ns.Queue,
    Tooltip = ns.Tooltip,
    Bank = ns.Bank,
}
ns.Module = Module

local function opt(path)
    return E.store:Get(addonName, path)
end
ns.opt = opt

local function print(text)
    _G.DEFAULT_CHAT_FRAME:AddMessage("|cff4fc3f7" .. L.TITLE .. "|r: " .. text)
end
ns.Print = print

--- Whether ItemRack is loaded (this module then leaves the automatic parts to it).
---@return boolean
function Module:ItemRackLoaded()
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or _G.IsAddOnLoaded
    return loaded and loaded("ItemRack") and true or false
end

--- Whether the automatic parts wait (ItemRack is loaded).
---@return boolean
function Module:Paused()
    return self:ItemRackLoaded()
end

-- Sets ----------------------------------------------------------------------------------------

--- The set worn now: the last one put on if it's still worn, or else the first worn one.
---@return string?
function Module:Current()
    local char = Data:Char()
    local worn = Swap.Equipped()
    if not worn then
        return char.current
    end
    if char.current and Data:Get(char.current) and Plan.IsWorn(Data:Get(char.current).equip, worn) then
        return char.current
    end
    local best, bestCount
    for _, entry in ipairs(Data:List()) do
        if Plan.IsWorn(entry.set.equip, worn) then
            local _, total = Plan.Count(entry.set.equip, worn)
            if not bestCount or total > bestCount then
                best, bestCount = entry.name, total
            end
        end
    end
    return best
end

--- Puts on a target (a set's equip, or any slot -> item table) under a name.
---@param name string? the set (nil when gear from before comes back)
---@param equip table<integer, any>
---@param kind "manual"|"auto"|"restore"|"key"|nil
---@return "now"|"combat"
function Module:EquipTarget(name, equip, kind)
    local result = Swap.Request({ name = name, equip = equip, kind = kind or "manual" })
    if result == "combat" and kind ~= "auto" and kind ~= "restore" then
        print(L.AFTER_COMBAT:format(name or L.PREVIOUS_GEAR))
    end
    if self.window then
        self.window:Refresh()
    end
    return result
end

--- Puts a set on.
---@param name string
---@param kind "manual"|"auto"|"key"|nil
---@return boolean
function Module:Equip(name, kind)
    local set = Data:Get(name)
    if not set then
        print(L.NO_SET:format(tostring(name)))
        return false
    end
    local char = Data:Char()
    -- Remember what the set replaces, unless it's already on (then it stays what it was).
    if self:Current() ~= name then
        char.before[name] = Swap.Snapshot(set.equip)
    end
    if kind ~= "auto" then
        Auto:Release()
    end
    self:EquipTarget(name, set.equip, kind)
    return true
end

--- Takes a set off: what was worn before it comes back.
---@param name string?
---@return boolean
function Module:Unequip(name)
    name = name or self:Current()
    local char = Data:Char()
    local before = name and char.before[name]
    if not before or not next(before) then
        print(L.NOTHING_BEFORE:format(tostring(name or "?")))
        return false
    end
    Auto:Release()
    if char.current == name then
        char.current = nil
    end
    self:EquipTarget(nil, before, "restore")
    return true
end

--- Puts a set on, or takes it off when it's the one worn.
---@param name string
function Module:Toggle(name)
    if self:Current() == name and Swap.IsWorn(name) then
        self:Unequip(name)
    else
        self:Equip(name)
    end
end

--- A set's key was pressed out of combat.
---@param name string
function Module:KeyPressed(name)
    if opt("swap.keyToggle") then
        self:Toggle(name)
    else
        self:Equip(name, "key")
    end
end

--- Saves the gear worn now as a set. slots = { [slot] = true } picks the slots (all when nil);
--- an empty slot is saved as "empty".
---@param name string
---@param slots table<integer, boolean>?
---@param icon string|integer?
---@return EternityUIGearSet?
function Module:SaveWorn(name, slots, icon)
    local worn = Swap.Equipped()
    if not worn then
        return nil
    end
    local equip = {}
    for _, slot in ipairs(Items.SLOTS) do
        if not slots or slots[slot] then
            equip[slot] = worn[slot] or 0
        end
    end
    -- An empty ammo slot or shirt/tabard isn't worth a slot of its own unless picked.
    if not slots then
        for _, slot in ipairs({ 0, 4, 19 }) do
            if equip[slot] == 0 then
                equip[slot] = nil
            end
        end
    end
    local set = Data:Save(name, equip, icon)
    if set then
        local clean = Data.CleanName(name)
        Data:Char().current = clean
        self:Mirror(clean)
        self:SetsChanged()
    end
    return set
end

--- Something about the sets changed: keys, strip and window follow.
function Module:SetsChanged()
    if not self.running then
        return
    end
    if not self:Paused() then
        Keys:Build()
        Auto:Refresh()
        ns.Queue:Refresh()
    end
    if ns.Strip then
        ns.Strip:Refresh()
    end
    if ns.MinimapButton then
        ns.MinimapButton:Refresh()
    end
    if self.window then
        self.window:Refresh()
    end
end

---@param old string
---@param new string
---@return boolean
function Module:Rename(old, new)
    if not Data:Rename(old, new) then
        return false
    end
    new = Data.CleanName(new) or new
    local char = Data:Char()
    if char.mirrored and char.mirrored[old] then
        char.mirrored[new], char.mirrored[old] = true, nil
        local id = self:BlizzardSetID(old)
        if id then
            pcall(C_EquipmentSet.ModifyEquipmentSet, id, new)
        end
    end
    self:SetsChanged()
    return true
end

---@param name string
function Module:Delete(name)
    local char = Data:Char()
    if char.mirrored and char.mirrored[name] then
        local id = self:BlizzardSetID(name)
        if id and not InCombatLockdown() then
            pcall(C_EquipmentSet.DeleteEquipmentSet, id)
        end
        char.mirrored[name] = nil
    end
    Data:Delete(name)
    self:SetsChanged()
end

-- Blizzard's equipment manager ------------------------------------------------------------------

---@param name string
---@return integer?
function Module:BlizzardSetID(name)
    if not (C_EquipmentSet and C_EquipmentSet.GetEquipmentSetID) then
        return nil
    end
    local id = C_EquipmentSet.GetEquipmentSetID(name)
    return type(id) == "number" and id or nil
end

--- Saves a set in Blizzard's equipment manager while it's worn whole (option).
---@param name string?
function Module:Mirror(name)
    local set = name and Data:Get(name)
    if not (set and opt("swap.mirror") and C_EquipmentSet and C_EquipmentSet.CreateEquipmentSet) then
        return
    end
    if InCombatLockdown() or not Swap.IsWorn(name) then
        return
    end
    if C_EquipmentSet.CanUseEquipmentSets and not C_EquipmentSet.CanUseEquipmentSets() then
        return
    end
    local char = Data:Char()
    char.mirrored = type(char.mirrored) == "table" and char.mirrored or {}
    local id = self:BlizzardSetID(name)
    -- A Blizzard set of that name that wasn't made here is the player's: left alone.
    if id and not char.mirrored[name] then
        return
    end
    if not id and (C_EquipmentSet.GetNumEquipmentSets() or 0) >= (_G.MAX_EQUIPMENT_SETS_PER_PLAYER or 10) then
        return
    end
    C_EquipmentSet.ClearIgnoredSlotsForSave()
    for slot = 1, 19 do
        if set.equip[slot] == nil then
            C_EquipmentSet.IgnoreSlotForSave(slot)
        end
    end
    local icon = set.icon
    local ok
    if id then
        ok = pcall(C_EquipmentSet.SaveEquipmentSet, id, icon)
    else
        ok = pcall(C_EquipmentSet.CreateEquipmentSet, name, icon)
    end
    C_EquipmentSet.ClearIgnoredSlotsForSave()
    if ok then
        char.mirrored[name] = true
    end
end

-- Swaps ending ----------------------------------------------------------------------------------

function Module:OnSwapDone(job)
    local char = Data:Char()
    if job.name and job.kind ~= "restore" then
        char.current = job.name
    end
    local missing = job.missing or {}
    if job.name and #missing == 0 then
        self:Mirror(job.name)
    end
    -- The set's helm and cloak switches, as ItemRack keeps them.
    local set = job.name and job.kind ~= "restore" and Data:Get(job.name)
    if set and not InCombatLockdown() then
        if set.helm ~= nil and _G.ShowHelm then
            _G.ShowHelm(set.helm)
        end
        if set.cloak ~= nil and _G.ShowCloak then
            _G.ShowCloak(set.cloak)
        end
    end
    if ns.Notify then
        ns.Notify:SwapDone(job, self:Current())
    end
    if ns.Strip then
        ns.Strip:Refresh()
    end
    if ns.MinimapButton then
        ns.MinimapButton:Refresh()
    end
    if self.window then
        self.window:Refresh()
    end
end

-- ItemRack --------------------------------------------------------------------------------------

--- Brings ItemRack's sets over (it has to be loaded: its saved sets live in its own file).
---@return integer sets, integer rules
function Module:ImportItemRack()
    local sets, rules = Data:Import(_G.ItemRackUser, _G.ItemRackEvents)
    local queues = ns.Queue.Import(_G.ItemRackUser, _G.ItemRackItems)
    if sets == 0 and rules == 0 and queues == 0 then
        print(_G.ItemRackUser and L.IMPORT_NOTHING or L.IMPORT_NEEDS_ITEMRACK)
    else
        print(L.IMPORT_DONE:format(sets, rules))
        if queues > 0 then
            print(L.IMPORT_QUEUES:format(queues))
        end
    end
    self:SetsChanged()
    return sets, rules
end

--- Turns ItemRack off for this character (from the next /reload).
function Module:DisableItemRack()
    local disable = C_AddOns and C_AddOns.DisableAddOn or _G.DisableAddOn
    if not disable then
        return
    end
    local me = UnitName("player")
    disable("ItemRack", me)
    disable("ItemRackOptions", me)
    print(L.ITEMRACK_OFF)
end

-- Slash command ---------------------------------------------------------------------------------

local function findSet(text)
    text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if Data:Get(text) then
        return text
    end
    local lower = text:lower()
    for _, entry in ipairs(Data:List()) do
        if entry.name:lower() == lower then
            return entry.name
        end
    end
    return nil
end

function Module:Slash(input)
    input = input or ""
    local command, rest = input:match("^%s*(%S*)%s*(.-)%s*$")
    command = (command or ""):lower()
    if command == "" then
        self:ToggleWindow()
        return
    end
    if command == "equip" or command == "equipar" then
        local name = findSet(rest)
        if name then
            self:Equip(name)
        else
            print(L.NO_SET:format(rest))
        end
    elseif command == "toggle" or command == "alternar" then
        -- "toggle A, B" switches between two sets.
        local a, b = rest:match("^(.-)%s*,%s*(.+)$")
        if a then
            a, b = findSet(a), findSet(b)
            if a and b then
                self:Equip(self:Current() == a and b or a)
            end
        else
            local name = findSet(rest)
            if name then
                self:Toggle(name)
            else
                print(L.NO_SET:format(rest))
            end
        end
    elseif command == "unequip" or command == "quitar" then
        self:Unequip(findSet(rest))
    elseif command == "import" or command == "importar" then
        self:ImportItemRack()
    else
        print(L.SLASH_HELP)
    end
end

-- Window ----------------------------------------------------------------------------------------

function Module:Window()
    if not self.window then
        self.window = ns.Window.New(self)
    end
    return self.window
end

function Module:ToggleWindow()
    local window = self:Window()
    window.frame:SetShown(not window.frame:IsShown())
end

--- Opens the window on a set.
---@param name string?
function Module:OpenSet(name)
    local window = self:Window()
    window:Select(name)
    window.frame:Show()
end

-- Lifecycle -------------------------------------------------------------------------------------

function Module:OnEnable()
    self.running = true
    Data:Bind()
    Swap.onDone = function(job)
        self:OnSwapDone(job)
    end
    for _, event in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "ITEM_LOCK_CHANGED" }) do
        E.Events.On(event, self, function()
            if not self.running then
                return
            end
            Swap.OnInventoryChanged()
            if ns.Strip then
                ns.Strip:RefreshSoon()
            end
            if ns.MinimapButton then
                ns.MinimapButton:Refresh()
            end
            if self.window and self.window.frame:IsShown() then
                self.window:RefreshSoon()
            end
        end)
    end
    E.Events.On("BANKFRAME_OPENED", self, function()
        Swap.bankOpen = true
        if self.window then
            self.window:RefreshSoon()
        end
    end)
    E.Events.On("BANKFRAME_CLOSED", self, function()
        Swap.bankOpen = false
        if self.window then
            self.window:RefreshSoon()
        end
    end)
    if not self:Paused() then
        Keys:Start()
        Auto:Start()
        ns.Queue:Start()
    end
    ns.Tooltip:Start()
    if ns.Strip then
        ns.Strip:Start()
    end
    if ns.MinimapButton then
        ns.MinimapButton:Start()
    end
    if ns.Notify then
        ns.Notify:Start()
    end
    if self.window then
        self.window:Register()
    end
    _G.SLASH_ETERNITYGEAR1 = "/gear"
    _G.SLASH_ETERNITYGEAR2 = "/equipo"
    SlashCmdList.ETERNITYGEAR = function(input)
        self:Slash(input)
    end
    -- Macros: EquipSet("name") as ItemRack had, if nobody else uses those names.
    if not self:ItemRackLoaded() then
        _G.EternityUIGear = {
            Equip = function(name)
                return self:Equip(name)
            end,
            Unequip = function(name)
                return self:Unequip(name)
            end,
            Toggle = function(name)
                return self:Toggle(name)
            end,
            IsWorn = function(name)
                return Swap.IsWorn(name)
            end,
        }
    end
end

function Module:OnDisable()
    self.running = false
    Keys:Stop()
    Auto:Stop()
    ns.Queue:Stop()
    ns.Tooltip:Stop()
    if ns.Strip then
        ns.Strip:Stop()
    end
    if ns.MinimapButton then
        ns.MinimapButton:Stop()
    end
    if ns.Notify then
        ns.Notify:Stop()
    end
    if self.window then
        self.window.frame:Hide()
    end
end

function Module:OnConfigChanged()
    if not self.running then
        return
    end
    if ns.Strip then
        ns.Strip:Refresh()
    end
    if ns.MinimapButton then
        ns.MinimapButton:Refresh()
    end
    if ns.Notify then
        ns.Notify:Apply()
    end
    if self.window then
        self.window.frame:Paint()
        if self.window.frame:IsShown() then
            self.window.frame:SetScale(opt("window.scale") or 1)
        end
    end
end

E:RegisterModule(addonName, Module)
