-- EternityUI_Gear: a key per set. Each set with a key gets a secure button bound to it with
-- SetOverrideBindingClick (no change to the player's own bindings).
--   * Out of combat the button only calls the module (equip, or toggle).
--   * In combat the game only lets a secure action swap weapons: the button's macro puts on the
--     set's main hand, off hand and ranged (/equipslot), and the rest of the set waits for the end
--     of the fight. "/stopmacro [nocombat]" keeps the macro out of it otherwise.
--   * The buttons, their macros and the bindings only change out of combat (queued until then).
--   * Clicks: the button listens to both phases and acts on the release (useOnKeyDown = false), the
--     same as Eternity Discs; the insecure part ignores the press.
--
-- Ported from ItemRack Universal 4.60 (public domain) by Gello, Rottenbeer, Roadblock and Bl4ut0.

---@type string, EternityUIGearNamespace
local _, ns = ...
local E = EternityUI
local Items, Data = ns.Items, ns.Data

---@class EternityUIGearKeys
---@field owner table? owner of the override bindings
---@field buttons table[]
---@field running boolean
local Keys = { buttons = {}, running = false }
ns.Keys = Keys

--- The macro that swaps the set's weapons in combat ("" when it has none, or one is an empty slot).
---@param equip table<integer, any>
---@return string
function Keys.WeaponMacro(equip)
    local lines = { "/stopmacro [nocombat]" }
    for slot = 16, 18 do
        local item = equip[slot]
        if item ~= nil then
            if Items.IsEmpty(item) or not Items.ID(item) then
                return ""
            end
            lines[#lines + 1] = "/equipslot " .. slot .. " " .. Items.ItemString(item)
        end
    end
    return #lines > 1 and table.concat(lines, "\n") or ""
end

local function button(index)
    local b = Keys.buttons[index]
    if b then
        return b
    end
    b = CreateFrame("Button", "EternityUIGearKey" .. index, UIParent, "SecureActionButtonTemplate")
    b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    b:SetAttribute("useOnKeyDown", false)
    b:SetAttribute("type", "macro")
    b:SetScript("PostClick", function(self, _, down)
        if down or not self.setName then
            return
        end
        local module = ns.Module
        if InCombatLockdown() then
            -- The weapons went on through the macro; the rest after the fight.
            module:Equip(self.setName)
        else
            module:KeyPressed(self.setName)
        end
    end)
    Keys.buttons[index] = b
    return b
end

--- Binds every set's key. Out of combat only.
function Keys:Apply()
    if not self.owner then
        self.owner = CreateFrame("Frame", "EternityUIGearKeys", UIParent)
    end
    ClearOverrideBindings(self.owner)
    for _, b in ipairs(self.buttons) do
        b.setName = nil
        b:SetAttribute("macrotext", "")
    end
    if not self.running then
        return
    end
    local count = 0
    for _, entry in ipairs(Data:List()) do
        local key = entry.set.key
        if type(key) == "string" and key ~= "" then
            count = count + 1
            local b = button(count)
            b.setName = entry.name
            b:SetAttribute("macrotext", Keys.WeaponMacro(entry.set.equip))
            SetOverrideBindingClick(self.owner, false, key, b:GetName(), "LeftButton")
        end
    end
end

--- Rebuilds the keys (after combat if needed).
function Keys:Build()
    E.Combat.Run(self, function()
        self:Apply()
    end)
end

function Keys:Start()
    self.running = true
    self:Build()
end

function Keys:Stop()
    self.running = false
    self:Build()
end

--- The set that already uses a key, if any.
---@param key string
---@return string?
function Keys.Owner(key)
    for _, entry in ipairs(Data:List()) do
        if entry.set.key == key then
            return entry.name
        end
    end
    return nil
end
