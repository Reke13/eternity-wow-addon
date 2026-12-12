-- /etbags taint: a diagnostic for blocked item use ("EternityUI_Bags was forbidden to call
-- UNKNOWN()"). A few seconds after the command it checks, for the bag item under the mouse,
-- every value Blizzard's ContainerFrameItemButton_OnClick reads before UseContainerItem: the
-- button's own methods and fields, and the globals and frame fields on that path. Anything an
-- addon wrote taints the click; issecurevariable names which addon did it.
-- Then it sweeps the button's fields and Blizzard's globals (two tables deep) for anything an
-- Eternity addon wrote, and keeps the whole report in EternityUIBagsDB.taintReport, to be read
-- from the saved variables after a /reload.
-- It only reads Blizzard's state: nothing of theirs is changed, hooked or stored.

---@type string, EternityUIBagsNamespace
local _, ns = ...
local L = ns.L

local Taint = {}
ns.Taint = Taint

local DELAY = 3
local SWEEP_DEPTH = 2 -- a global and its fields, and their fields
local SWEEP_LIMIT = 200 -- entries kept in the report
local PRINT_LIMIT = 15 -- lines printed in the chat

-- On the button (ContainerFrameItemButtonMixin and ItemButton).
local BUTTON_KEYS = {
    "OnClick",
    "GetBagID",
    "GetSlotAndBagID",
    "bagID",
    "OnModifiedClick",
    "GetItemLocation",
    "SetItemButtonTexture",
    "UpdateTooltip",
}

-- Globals the click path reads.
local GLOBALS = {
    "ContainerFrameItemButton_OnClick",
    "ContainerFrameItemButtonMixin",
    "MerchantFrame_ResetRefundItem",
    "MerchantFrame_SetRefundItem",
    "MerchantFrame",
    "BankFrame",
    "GuildBankFrame",
    "MailFrame",
    "TradeFrame",
    "AuctionHouseFrame",
    "AuctionFrame",
    "AzeriteRespecFrame",
    "RuneforgeFrame",
    "ItemUpgradeFrame",
    "ObliterumForgeFrame",
    "ChallengesKeystoneFrame",
    "StackSplitFrame",
    "ItemButtonUtil",
    "ItemLocation",
    "BankUtil_IsAccountBankDepositRefundable",
    "C_Container",
    "C_Spell",
    "C_Item",
    "C_Cursor",
    "SpellCanTargetItem",
    "SpellCanTargetItemID",
    "IsModifiedClick",
    "GetCursorInfo",
    "CursorHasItem",
    "EventRegistry",
}

-- Fields of Blizzard frames read on the path: { global, field }.
local FIELDS = {
    { "BankFrame", "BankPanel" },
    { "BankFrame", "GetActiveBankType" },
    { "MerchantFrame", "refundItem" },
    { "MerchantFrame", "selectedTab" },
    { "ItemButtonUtil", "MarkItemSelectionFromBag" },
    { "ItemButtonUtil", "ClearPendingItemSelectionSource" },
    { "C_Container", "UseContainerItem" },
}

local function check(found, label, secure, by)
    if not secure then
        found[#found + 1] = ("%s (%s)"):format(label, by or "?")
    end
end

--- Every tainted value on the click path of `button`, as "name (addon)".
---@param button table
---@return string[]
function Taint.Check(button)
    local found = {}
    for _, key in ipairs(BUTTON_KEYS) do
        check(found, "button." .. key, issecurevariable(button, key))
    end
    local parent = button.GetParent and button:GetParent()
    if parent then
        check(found, "parent.GetID", issecurevariable(parent, "GetID"))
    end
    for _, name in ipairs(GLOBALS) do
        check(found, name, issecurevariable(name))
    end
    for _, pair in ipairs(FIELDS) do
        local owner = _G[pair[1]]
        if type(owner) == "table" then
            check(found, pair[1] .. "." .. pair[2], issecurevariable(owner, pair[2]))
        end
    end
    local panel = _G.BankFrame and _G.BankFrame.BankPanel
    if type(panel) == "table" then
        check(found, "BankFrame.BankPanel.bankType", issecurevariable(panel, "bankType"))
    end
    return found
end

-- Sweep ---------------------------------------------------------------------------------------

local function ours(by)
    return type(by) == "string" and by:find("^EternityUI") ~= nil
end

-- An Eternity global (its saved variables, frames, slash commands) is ours to write, and so are
-- the globals wowlua's development builds add.
local function ownName(name)
    local upper = name:upper()
    return upper:find("^ETERNITY") ~= nil or upper:find("^SLASH_ETERNITY") ~= nil or upper:find("WOWLUA") ~= nil
end

-- Secret keys and values (Forever hands them out in instances and combat) can't be used as table
-- keys, compared or formatted, so the sweep skips them.
local function secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

-- The string keys of `t` and their values, or nil when the table can't be read. Secret keys and
-- values are left out.
local function entries(t)
    if type(t) ~= "table" then
        return nil
    end
    local okForbidden, forbidden = pcall(function()
        return t.IsForbidden ~= nil and t:IsForbidden()
    end)
    if not okForbidden or forbidden then
        return nil
    end
    local ok, list = pcall(function()
        local out = {}
        for k, v in pairs(t) do
            if not secret(k) and type(k) == "string" and not secret(v) then
                out[#out + 1] = { k, v }
            end
        end
        return out
    end)
    return ok and list or nil
end

--- The fields of `button` (but our own et* ones) that an addon wrote, as "button.key (addon)".
---@param button table
---@return string[]
function Taint.ButtonFields(button)
    local found = {}
    for _, kv in ipairs(entries(button) or {}) do
        local key = kv[1]
        if not key:find("^et") then
            check(found, "button." .. key, issecurevariable(button, key))
        end
    end
    table.sort(found)
    return found
end

--- Blizzard's globals, and their fields two tables deep, that an Eternity addon wrote, as
--- "path (addon)". Eternity's own globals and slash commands, and their fields, are left out.
---@return string[]
function Taint.Sweep()
    local found, seen = {}, {}
    local function visit(t, path, depth)
        if seen[t] or depth > SWEEP_DEPTH or #found >= SWEEP_LIMIT then
            return
        end
        seen[t] = true
        for _, kv in ipairs(entries(t) or {}) do
            local key, value = kv[1], kv[2]
            local secure, by = issecurevariable(t, key)
            if not secure then
                if ours(by) and not ownName(key) then
                    found[#found + 1] = ("%s.%s (%s)"):format(path, key, by)
                end
            elseif type(value) == "table" and not ownName(key) then
                visit(value, path .. "." .. key, depth + 1)
            end
        end
    end
    seen[_G] = true
    for _, kv in ipairs(entries(_G) or {}) do
        local name, value = kv[1], kv[2]
        local secure, by = issecurevariable(name)
        if not secure then
            if ours(by) and not ownName(name) then
                found[#found + 1] = ("%s (%s)"):format(name, by)
            end
        elseif type(value) == "table" and not ownName(name) then
            -- A table the game guards in some other way stops only its own branch of the sweep.
            pcall(visit, value, name, 1)
        end
        if #found >= SWEEP_LIMIT then
            break
        end
    end
    table.sort(found)
    return found
end

-- Command -------------------------------------------------------------------------------------

--- The bag item button under the mouse, or nil.
local function hovered()
    local focus = GetMouseFoci and GetMouseFoci()[1]
    if focus and focus.GetBagID and focus.GetID then
        return focus
    end
end

local function printList(lines)
    for i, line in ipairs(lines) do
        if i > PRINT_LIMIT then
            print(L.TAINT_MORE:format(#lines - PRINT_LIMIT))
            return
        end
        print("  " .. line)
    end
end

--- Runs the checks and keeps the report in the saved variables. Returns it.
---@param button table?
---@return table
function Taint.Report(button)
    local report = {
        time = time(),
        inCombat = InCombatLockdown() and true or false,
        clickPath = button and Taint.Check(button) or {},
        button = button and Taint.ButtonFields(button) or {},
        blizzard = Taint.Sweep(),
    }
    local db = ns.Inventory:Bind()
    if type(db) == "table" then
        db.taintReport = report
    end
    return report
end

function Taint.Run()
    print(L.TAINT_HOVER:format(DELAY))
    C_Timer.After(DELAY, function()
        local button = hovered()
        if not button then
            print(L.TAINT_NO_BUTTON)
        end
        local report = Taint.Report(button)
        if button then
            if #report.clickPath == 0 then
                print(L.TAINT_NONE)
            else
                print(L.TAINT_FOUND)
                printList(report.clickPath)
            end
        end
        if #report.blizzard == 0 then
            print(L.TAINT_SWEEP_NONE)
        else
            print(L.TAINT_SWEEP_FOUND)
            printList(report.blizzard)
        end
        print(L.TAINT_SAVED)
    end)
end

_G.SLASH_ETERNITYBAGS1 = "/etbags"
SlashCmdList.ETERNITYBAGS = function(msg)
    if (msg or ""):lower():match("^%s*taint") then
        Taint.Run()
    else
        print(L.TAINT_HELP)
    end
end
