-- EternityUI_Gear: what the player is told when a swap ends.
--   * A toast with the set's icon and name (its place is set with the Mover), and a sound if asked.
--   * What couldn't be put on, said in the chat with where it is: the bank, another character's
--     bags, bank or mailbox (from what Eternity Bags remembers, when it's installed), or nowhere.
--
-- Ported from ItemRack Universal 4.60 (public domain) by Gello, Rottenbeer, Roadblock and Bl4ut0.

---@type string, EternityUIGearNamespace
local addonName, ns = ...
local E = EternityUI
local L = ns.L
local Items, Data = ns.Items, ns.Data
local Theme, Widgets, Shape = E.Theme, E.Widgets, E.Shape

local KEY = addonName .. ".toast"
local SHOW_FOR = 2.2
local FADE = 0.6

---@class EternityUIGearNotify
---@field frame table?
---@field running boolean
local Notify = { running = false }
ns.Notify = Notify

local function opt(path)
    return E.store:Get(addonName, path)
end

local function secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

-- Where an item is -------------------------------------------------------------------------

--- Where the other places Eternity Bags remembers hold an item: { "Bank", "Name (bags)" ... }.
--- This character's bank counts too while it's closed. Pure over the saved table (tests).
---@param db table? EternityUIBagsDB
---@param itemID integer
---@param realm string
---@param me string
---@return string[]
function Notify.Where(db, itemID, realm, me)
    local found = {}
    if type(db) ~= "table" or type(db.realms) ~= "table" then
        return found
    end
    local places = { { "bank", L.WHERE_BANK }, { "bags", L.WHERE_BAGS }, { "mail", L.WHERE_MAIL } }
    local names = {}
    for realmName, chars in pairs(db.realms) do
        if type(chars) == "table" then
            for name in pairs(chars) do
                names[#names + 1] = { realmName, name }
            end
        end
    end
    table.sort(names, function(a, b)
        return a[2] < b[2]
    end)
    for _, pair in ipairs(names) do
        local char = db.realms[pair[1]][pair[2]]
        local mine = pair[1] == realm and pair[2] == me
        for _, place in ipairs(places) do
            local items = type(char) == "table" and char[place[1]]
            local count = type(items) == "table" and tonumber(items[itemID]) or 0
            -- This character's bags are what the swap looked at already.
            if count and count > 0 and not (mine and place[1] ~= "bank") then
                if mine then
                    found[#found + 1] = L.WHERE_MY_BANK
                else
                    found[#found + 1] = pair[2] .. " (" .. place[2] .. ")"
                end
            end
        end
    end
    return found
end

local function itemText(item)
    local id = Items.ID(item)
    local name, link = nil, nil
    local getInfo = C_Item and C_Item.GetItemInfo or _G.GetItemInfo
    if getInfo then
        name, link = getInfo(Items.ItemString(item))
    end
    if type(link) == "string" and not secret(link) then
        return link
    end
    return name or ("item " .. tostring(id))
end

--- The chat lines for what a swap couldn't put on.
---@param missing EternityUIGearMissing[]
---@return string[]
function Notify.MissingLines(missing)
    local lines = {}
    local db = _G.EternityUIBagsDB
    local realm = E.RealmName and E.RealmName() or "?"
    local me = UnitName("player")
    for _, entry in ipairs(missing) do
        local where
        if entry.where == "space" then
            where = L.MISSING_SPACE
        elseif entry.where == "bind" then
            where = L.MISSING_BIND
        elseif entry.where == "refused" then
            where = L.MISSING_REFUSED
        elseif entry.where == "bank" then
            where = L.WHERE_MY_BANK
        else
            local places = Notify.Where(db, Items.ID(entry.item) or 0, realm, me)
            where = #places > 0 and table.concat(places, ", ") or L.WHERE_NOWHERE
        end
        lines[#lines + 1] = L.MISSING_LINE:format(itemText(entry.item), where)
    end
    return lines
end

-- Toast ----------------------------------------------------------------------------------------

function Notify:Frame()
    if self.frame then
        return self.frame
    end
    local f = CreateFrame("Frame", "EternityUIGearToast", UIParent)
    f:SetSize(240, 52)
    f:SetFrameStrata("HIGH")
    f:Hide()
    f.shape = Shape.New(f)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(36, 36)
    f.icon:SetPoint("LEFT", 8, 0)
    f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.title = Widgets.Text(f, 12, "muted")
    f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, -1)
    f.title:SetPoint("RIGHT", -10, 0)
    f.title:SetJustifyH("LEFT")
    f.name = Widgets.Text(f, 15, "text")
    f.name:SetPoint("BOTTOMLEFT", f.icon, "BOTTOMRIGHT", 10, 1)
    f.name:SetPoint("RIGHT", -10, 0)
    f.name:SetJustifyH("LEFT")
    function f.Paint(frame)
        Theme.PaintWindow(frame.shape)
        -- The accent as a thin border: it reads as Eternity's at a glance.
        local window = Theme.colors.window
        Shape.Paint(frame.shape, math.min(Theme.radius, 8), { window[1], window[2], window[3], 0.95 }, Theme.accent)
    end
    Widgets.Track(f)
    f:SetScript("OnUpdate", function(frame)
        local age = GetTime() - (frame.shownAt or 0)
        if age > SHOW_FOR + FADE then
            frame:Hide()
        elseif age > SHOW_FOR then
            frame:SetAlpha(1 - (age - SHOW_FOR) / FADE)
        end
    end)
    self.frame = f
    self:Register()
    return f
end

function Notify:Register()
    E.Mover.Register({
        key = KEY,
        owner = addonName,
        label = L.TOAST_MOVER,
        frame = self:Frame(),
        point = "TOP",
        x = 0,
        y = -160,
        openOptions = function()
            E:OpenOptions(addonName)
        end,
    })
end

---@param icon string|integer?
---@param title string
---@param name string
function Notify:Toast(icon, title, name)
    local f = self:Frame()
    f.icon:SetTexture(icon or ns.DEFAULT_ICON)
    f.title:SetText(title)
    f.name:SetText(name)
    f:SetScale(opt("notify.scale") or 1)
    f.shownAt = GetTime()
    f:SetAlpha(1)
    f:Show()
end

-- Swaps ----------------------------------------------------------------------------------------

---@param job table
---@param current string?
function Notify:SwapDone(job, current)
    if not self.running then
        return
    end
    local missing = job.missing or {}
    local name = job.name
    if opt("notify.toast") and (job.kind ~= "auto" or opt("notify.auto")) then
        if name then
            local set = Data:Get(name)
            self:Toast(set and set.icon, #missing > 0 and L.TOAST_PARTIAL or L.TOAST_EQUIPPED, name)
        elseif job.kind == "restore" then
            local set = current and Data:Get(current)
            self:Toast(set and set.icon or 134400, L.TOAST_RESTORED, current or L.PREVIOUS_GEAR)
        end
        if opt("notify.sound") and SOUNDKIT then
            PlaySound(SOUNDKIT.PUT_DOWN_SMALL_CHAIN or 1189)
        end
    end
    if #missing > 0 and opt("notify.missing") and job.kind ~= "queue" then
        ns.Print(L.MISSING_HEADER:format(name or L.PREVIOUS_GEAR))
        for _, line in ipairs(Notify.MissingLines(missing)) do
            _G.DEFAULT_CHAT_FRAME:AddMessage("   " .. line)
        end
    end
end

function Notify:Start()
    self.running = true
    self:Frame()
    self:Register()
end

function Notify:Stop()
    self.running = false
    if self.frame then
        self.frame:Hide()
    end
end

function Notify:Apply()
    if self.frame then
        self.frame:Paint()
    end
end
