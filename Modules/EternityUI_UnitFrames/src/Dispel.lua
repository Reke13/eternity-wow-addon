-- EternityUI_UnitFrames: the dispellable debuff highlight (Shadowed Unit Frames' "aura
-- highlight"). A frame whose unit has a Magic, Curse, Disease or Poison debuff gets a border
-- inside its edges, a glow on them, or a tint of its health bar, in that type's color.
--   * Which types count (Dispel.Order): the ones switched on in General, only those the player
--     can dispel with the spells it knows (by class and talents; pet spells for the Felhunter)
--     unless "Any dispellable type" is picked, the one chosen first and then Magic, Curse,
--     Disease, Poison. The first one the unit has wins.
--   * While auras can be read, UNIT_AURA and its update info keep the frame's debuff types
--     (auraInstanceID -> type); a full read by index only for full updates and someone else
--     behind the token. A secret aura or a secret field is skipped, never compared.
--   * While auras are secret (C_Secrets.ShouldAurasBeSecret: in combat, battlegrounds and
--     arenas) addon code can't tell the types apart, so a small aura container of Blizzard's
--     (one group, at most one button) does it: the game colors our textures by the debuff's type
--     (AddDispelTypeTexture) and picks the debuff in its own order. Its buttons are locked to
--     addon code there (AuraBox.Locked): they're restyled once free. Containers are made out
--     of combat only.

---@type string, EternityUIUnitFramesNamespace
local addonName, ns = ...
local E = EternityUI
local Theme = E.Theme
local Style = ns.Style
local opt, U, secret, Plain = Style.Opt, Style.U, Style.Secret, Style.Plain

local MAX_AURAS = 40
local GLOW_ATLAS = "RaidFrame-AgroFrame"
local WHITE = "Interface\\Buttons\\WHITE8X8"

-- The four types in their default order, with their options.
local TYPES = { "Magic", "Curse", "Disease", "Poison" }
local OPTION = { Magic = "magic", Curse = "curse", Disease = "disease", Poison = "poison" }
local COLOR_OPTION = { Magic = "colorMagic", Curse = "colorCurse", Disease = "colorDisease", Poison = "colorPoison" }
-- The game's DebuffTypeColor, for clients that don't have it.
local DEFAULT_COLORS = {
    Magic = { 0.2, 0.6, 1 },
    Curse = { 0.6, 0, 1 },
    Disease = { 0.6, 0.4, 0 },
    Poison = { 0, 0.6, 0 },
}

-- What each class's dispel spells remove (Forever's own 1.x IDs). Pet spells: the Felhunter's
-- Devour Magic.
local SPELLS = {
    PRIEST = { [527] = { "Magic" }, [988] = { "Magic" }, [528] = { "Disease" }, [552] = { "Disease" } },
    PALADIN = { [1152] = { "Poison", "Disease" }, [4987] = { "Magic", "Poison", "Disease" } },
    DRUID = { [2782] = { "Curse" }, [8946] = { "Poison" }, [2893] = { "Poison" } },
    SHAMAN = { [526] = { "Poison" }, [2870] = { "Disease" }, [8166] = { "Poison" }, [8170] = { "Disease" } },
    MAGE = { [475] = { "Curse" } },
    WARLOCK = { [19505] = { "Magic" }, [19731] = { "Magic" }, [19734] = { "Magic" }, [19736] = { "Magic" } },
}

---@class EternityUIUnitFramesDispel
local Dispel = { TYPES = TYPES, SPELLS = SPELLS, DEFAULT_COLORS = DEFAULT_COLORS }
ns.Dispel = Dispel

local function try(fn, ...)
    if not fn then
        return nil
    end
    local ok, a = pcall(fn, ...)
    if ok then
        return a
    end
    return nil
end

-- What the player can dispel -------------------------------------------------------------------

local known -- { [type] = true }, once worked out

local function knows(id)
    if Plain(try(IsPlayerSpell, id), false) == true then
        return true
    end
    -- Pet spells (Devour Magic) are only "known" as the pet's.
    return Plain(try(IsSpellKnown, id, true), false) == true
end

--- The types the player's known spells dispel: { Magic = true, ... }.
---@return table<string, boolean>
function Dispel.Known()
    if not known then
        known = {}
        local _, class = UnitClass("player")
        local spells = (not secret(class) and SPELLS[class]) or {}
        for id, types in pairs(spells) do
            if knows(id) then
                for _, kind in ipairs(types) do
                    known[kind] = true
                end
            end
        end
    end
    return known
end

--- Forgets what the player can dispel (spells learned, talents or pet changed).
function Dispel.Reset()
    known = nil
end

-- Options --------------------------------------------------------------------------------------

--- True when the frame shows the highlight.
---@param key string
---@return boolean
function Dispel.On(key)
    return (opt("dispel.enabled") and U(key, "Indicators", "dispel")) and true or false
end

--- The types a frame looks for, first the one that wins. Empty when it's off.
---@param key string
---@param anyType boolean? leave out the "only what I can dispel" filter (the preview)
---@return string[]
function Dispel.Order(key, anyType)
    local order = {}
    if not Dispel.On(key) then
        return order
    end
    local mine = not anyType and opt("dispel.filter") ~= "all"
    local can = mine and Dispel.Known() or nil
    local first
    for _, kind in ipairs(TYPES) do
        if OPTION[kind] == opt("dispel.priority") then
            first = kind
        end
    end
    local function add(kind)
        if opt("dispel." .. OPTION[kind]) and (not can or can[kind]) then
            order[#order + 1] = kind
        end
    end
    if first then
        add(first)
    end
    for _, kind in ipairs(TYPES) do
        if kind ~= first then
            add(kind)
        end
    end
    return order
end

--- A type's color: r, g, b (the opacity is the "Opacity" option).
---@param kind string
---@return number, number, number
function Dispel.Color(kind)
    if opt("dispel.customColors") then
        local c = Theme.RGBA(opt("dispel." .. COLOR_OPTION[kind]))
        return c[1], c[2], c[3]
    end
    local colors = _G.DebuffTypeColor
    local c = type(colors) == "table" and colors[kind]
    if type(c) == "table" and type(c.r) == "number" and type(c.g) == "number" and type(c.b) == "number" then
        return c.r, c.g, c.b
    end
    c = DEFAULT_COLORS[kind]
    return c[1], c[2], c[3]
end

-- Visuals --------------------------------------------------------------------------------------
-- The same set on our own holder (auras readable) and on each container button (secret auras):
-- four edges (border), a glow or a tint, anchored to the frame. Each look's textures are made the
-- first time it's used (a container has ten buttons).

-- The textures of a look ("border", "glow" or "tint"), made if they aren't yet.
local function texturesFor(v, style)
    local parent = v.parent
    if style == "glow" then
        if not v.glow then
            local glow = parent:CreateTexture(nil, "OVERLAY", nil, 1)
            local info = C_Texture and C_Texture.GetAtlasInfo and try(C_Texture.GetAtlasInfo, GLOW_ATLAS)
            if info then
                glow:SetAtlas(GLOW_ATLAS)
            else
                glow:SetTexture("Interface\\RaidFrame\\Raid-FrameHighlights")
                glow:SetTexCoord(0.0078125, 0.5546875, 0.0078125, 0.2734375)
            end
            glow:SetBlendMode("ADD")
            glow:Hide()
            v.glow = glow
        end
        return { v.glow }
    elseif style == "tint" then
        if not v.tint then
            local tint = parent:CreateTexture(nil, "OVERLAY", nil, 0)
            tint:SetTexture(WHITE)
            tint:Hide()
            v.tint = tint
        end
        return { v.tint }
    end
    if not v.edges then
        v.edges = {}
        for i = 1, 4 do
            local edge = parent:CreateTexture(nil, "OVERLAY", nil, 1)
            edge:SetTexture(WHITE)
            edge:Hide()
            v.edges[i] = edge
        end
    end
    return v.edges
end

-- Every texture made so far.
local function allTextures(v)
    local list = {}
    for _, edge in ipairs(v.edges or {}) do
        list[#list + 1] = edge
    end
    list[#list + 1] = v.glow
    list[#list + 1] = v.tint
    return list
end

-- Places the look's textures on the frame; returns them as a set (the others are hidden).
local function layoutVisuals(v, f)
    local style, size, alpha = opt("dispel.style"), opt("dispel.size") or 2, opt("dispel.alpha") or 1
    local wanted = texturesFor(v, style)
    if style == "glow" then
        local out = size * 1.5
        v.glow:ClearAllPoints()
        v.glow:SetPoint("TOPLEFT", f, "TOPLEFT", -out, out)
        v.glow:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", out, -out)
        v.glow:SetAlpha(alpha)
    elseif style == "tint" then
        v.tint:ClearAllPoints()
        v.tint:SetAllPoints(f.health)
        -- At half, so the bar still shows through.
        v.tint:SetAlpha(alpha * 0.5)
    else
        -- Inside the frame's edges (the threat border goes outside them).
        local e = v.edges
        for _, edge in ipairs(e) do
            edge:ClearAllPoints()
            edge:SetAlpha(alpha)
        end
        e[1]:SetPoint("TOPLEFT", f, "TOPLEFT")
        e[1]:SetPoint("TOPRIGHT", f, "TOPRIGHT")
        e[1]:SetHeight(size)
        e[2]:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT")
        e[2]:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT")
        e[2]:SetHeight(size)
        e[3]:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -size)
        e[3]:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, size)
        e[3]:SetWidth(size)
        e[4]:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -size)
        e[4]:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, size)
        e[4]:SetWidth(size)
    end
    local set = {}
    for _, texture in ipairs(wanted) do
        set[texture] = true
    end
    for _, texture in ipairs(allTextures(v)) do
        if not set[texture] then
            texture:Hide()
        end
    end
    v.wanted = set
    return set
end

-- Our holder ----------------------------------------------------------------------------------

--- Builds the frame's highlight (once), hidden.
---@param f table
function Dispel.Create(f)
    local holder = CreateFrame("Frame", nil, f)
    holder:SetAllPoints(f)
    -- Over the bars and the threat border, under the texts and icons.
    holder:SetFrameLevel(f.health:GetFrameLevel() + 5)
    holder.visuals = { parent = holder }
    holder:Hide()
    f.dispel = holder
end

--- Shows a type's highlight on the frame (nil hides it).
---@param f table
---@param kind string?
function Dispel.Show(f, kind)
    local holder = f.dispel
    if not holder then
        return
    end
    if not kind or not OPTION[kind] then
        holder:Hide()
        holder.type = nil
        return
    end
    local v = holder.visuals
    local wanted = v.wanted or layoutVisuals(v, f)
    local r, g, b = Dispel.Color(kind)
    for _, texture in ipairs(allTextures(v)) do
        texture:SetVertexColor(r, g, b, 1)
        texture:SetShown(wanted[texture] == true)
    end
    holder.type = kind
    holder:Show()
end

-- Reading the auras (while they can be read) --------------------------------------------------

--- True while the game makes aura data secret to addons.
---@return boolean
function Dispel.Restricted()
    local secrets = C_Secrets
    if not (secrets and secrets.ShouldAurasBeSecret) then
        return false
    end
    local ok, value = pcall(secrets.ShouldAurasBeSecret)
    if not ok or secret(value) then
        return true
    end
    return value == true
end

-- The type of a debuff (one of the four), or nil: secret, untyped or not a debuff.
local function typeOf(aura)
    if secret(aura) or type(aura) ~= "table" then
        return nil
    end
    local name = aura.dispelName
    if secret(name) or type(name) ~= "string" or not OPTION[name] then
        return nil
    end
    local harmful = aura.isHarmful
    if secret(harmful) or harmful == false then
        return nil
    end
    return name
end

-- An aura's instance ID when it's plain.
local function idOf(aura)
    if secret(aura) or type(aura) ~= "table" then
        return nil
    end
    local id = aura.auraInstanceID
    if secret(id) or type(id) ~= "number" then
        return nil
    end
    return id
end

--- The unit's debuff types by instance ID, read whole; nil when the game won't hand them.
---@param unit string
---@return table<number, string>?
function Dispel.Scan(unit)
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then
        return nil
    end
    local types = {}
    for i = 1, MAX_AURAS do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HARMFUL")
        if not ok or secret(aura) then
            return nil
        end
        if aura == nil then
            break
        end
        local id = idOf(aura)
        if id then
            types[id] = typeOf(aura)
        end
    end
    return types
end

-- The type the frame shows from what it read, or nil.
local function choose(f)
    local types = f.dispelAuras
    if not types then
        return nil
    end
    local key = f.uf.key
    if opt("dispel.filter") ~= "all" then
        -- What I can dispel: on friends only. A secret answer counts as no.
        if Plain(try(UnitCanAssist, "player", f.unit), false) ~= true then
            return nil
        end
    end
    local present = {}
    for _, kind in pairs(types) do
        present[kind] = true
    end
    for _, kind in ipairs(Dispel.Order(key)) do
        if present[kind] then
            return kind
        end
    end
    return nil
end
Dispel.Choose = choose

-- The aura container (while auras are secret) --------------------------------------------------
-- One group of at most one button with every type the frame looks for: the game picks which
-- debuff (its unit frame order), since secret types can't be put in ours. The container makes its
-- buttons ten at a time, so one group only.

local GROUP = "dispel"

-- Points a container button's textures at the frame, in the look and colors of the options.
local function paintButton(f, button)
    local v = button.etVisuals
    if not v then
        return
    end
    for texture in pairs(v.added or {}) do
        pcall(button.RemoveDispelTypeTexture, button, texture)
        texture:Hide()
    end
    local wanted = layoutVisuals(v, f)
    local map
    if opt("dispel.customColors") and CreateColor then
        map = {}
        for _, kind in ipairs(TYPES) do
            local r, g, b = Dispel.Color(kind)
            map[kind] = CreateColor(r, g, b, 1)
        end
    end
    local styles = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
    v.added = {}
    for texture in pairs(wanted) do
        local ok = pcall(button.AddDispelTypeTexture, button, texture, {
            style = styles and styles.PreserveAsset,
            showWhenHarmful = true,
            customDispelColorMap = map,
        })
        v.added[texture] = ok or nil
    end
end

-- Styles a container button now, or once the game lets addon code touch it again (it's locked
-- while auras are secret: AuraBox.Locked). fresh: the button is in its initializeFrame.
local function styleButton(f, button, fresh)
    ns.AuraBox.WhenFree(button, fresh, function()
        paintButton(f, button)
    end)
end

local function initializeButton(f, button)
    if ns.AuraBox.Locked(button, true) then
        return
    end
    button:SetSize(1, 1)
    pcall(button.EnableMouse, button, false)
    button.etVisuals = { parent = button }
    f.dispelButtons = f.dispelButtons or {}
    f.dispelButtons[#f.dispelButtons + 1] = button
    styleButton(f, button, true)
end

--- What the container's group gets: whether it's on, the game's filter (RAID: what the player
--- can dispel) and the types it takes.
---@param key string
---@return table
function Dispel.Group(key)
    local order = Dispel.Order(key)
    local types = {}
    for _, kind in ipairs(order) do
        types[kind] = true
    end
    return {
        enabled = #order > 0,
        filter = opt("dispel.filter") ~= "all" and "HARMFUL|RAID" or "HARMFUL",
        candidate = { includeDispelTypes = types },
    }
end

-- Makes the frame's container (once, out of combat). False when there's none.
local function ensureContainer(f)
    if f.dispelContainer then
        return true
    end
    if f.previewOnly or not f.unit or ns.AuraBox.missing or Dispel.noContainer then
        return false
    end
    if InCombatLockdown() or not Dispel.On(f.uf.key) then
        return false
    end
    if
        C_AddOns
        and C_AddOns.LoadAddOn
        and C_AddOns.IsAddOnLoaded
        and not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer")
    then
        pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer")
    end
    local ok, container = pcall(CreateFrame, "AuraContainer", nil, f, "CustomAuraContainerTemplate")
    if not ok or not container or not container.AddAuraGroup then
        Dispel.noContainer = true
        return false
    end
    container:SetPoint("CENTER", f, "CENTER")
    container:SetSize(1, 1)
    -- Its buttons' textures at our holder's height: over the bars, under the texts.
    container:SetFrameLevel(f.dispel:GetFrameLevel())
    f.dispelContainer = container
    local group = Dispel.Group(f.uf.key)
    local methods, directions = AuraContainerSortMethod or {}, AuraContainerSortDirection or {}
    local added = pcall(container.AddAuraGroup, container, GROUP, group.filter, {
        maxFrameCount = 1,
        candidateFilters = group.candidate,
        sortMethod = methods.UnitFrameDebuff or 2,
        sortDirection = directions.Normal or 0,
        initializeFrame = function(button)
            initializeButton(f, button)
        end,
        layout = { elementWidth = 1, elementHeight = 1, elementSpacing = 0, lineSpacing = 0, layoutIndex = 1 },
    })
    if not added then
        container:Hide()
        f.dispelContainer = nil
        Dispel.noContainer = true
        return false
    end
    container:SetAuraGroupEnabled(GROUP, false)
    container:Hide()
    pcall(container.SetUnit, container, f.unit)
    return true
end

-- Switches the container's group on (secret auras) or off, with the options as they are.
local function useContainer(f, on)
    if not on and not f.dispelSecret then
        return -- already off
    end
    if not f.dispelContainer and not (on and ensureContainer(f)) then
        return
    end
    local container = f.dispelContainer
    local group = Dispel.Group(f.uf.key)
    if on then
        container:SetAuraGroupFilterString(GROUP, group.filter)
        container:SetAuraGroupCandidateFilters(GROUP, group.candidate)
    end
    container:SetAuraGroupEnabled(GROUP, (on and group.enabled) and true or false)
    container:SetShown(on and true or false)
    if on and f.unit then
        if container.GetUnit and container:GetUnit() ~= f.unit then
            pcall(container.SetUnit, container, f.unit)
        elseif container.UpdateAllAuras then
            pcall(container.UpdateAllAuras, container)
        end
    end
    f.dispelSecret = on and true or false
end

-- Updates --------------------------------------------------------------------------------------

--- Places and styles the highlight from the options (and the container's buttons).
---@param f table
function Dispel.Layout(f)
    if not f.dispel then
        return
    end
    layoutVisuals(f.dispel.visuals, f)
    for _, button in ipairs(f.dispelButtons or {}) do
        styleButton(f, button)
    end
    -- Made ahead, out of combat, so it's there when auras turn secret.
    if f.unit and not f.previewOnly then
        ensureContainer(f)
    end
    Dispel.Update(f, true)
end

--- The frame's highlight from the unit as it is now.
---@param f table
---@param full boolean? read the auras again
function Dispel.Update(f, full)
    if not f.dispel or f.previewOnly then
        return
    end
    if not f.unit or not Dispel.On(f.uf.key) then
        f.dispelAuras = nil
        Dispel.Show(f, nil)
        if f.dispelSecret then
            useContainer(f, false)
        end
        return
    end
    if Dispel.Restricted() then
        -- Nothing readable: the container shows it, if the frame has one.
        f.dispelAuras = nil
        Dispel.Show(f, nil)
        useContainer(f, true)
        return
    end
    useContainer(f, false)
    ensureContainer(f)
    if full or not f.dispelAuras then
        f.dispelAuras = Dispel.Scan(f.unit)
    end
    Dispel.Show(f, choose(f))
end

--- UNIT_AURA for the frame's unit: only what changed, from the event's update info.
---@param f table
---@param info table?
function Dispel.OnAura(f, info)
    if not f.dispel or not f.unit or not Dispel.On(f.uf.key) then
        return
    end
    if Dispel.Restricted() then
        if not f.dispelSecret then
            Dispel.Update(f)
        end
        return
    end
    local types = f.dispelAuras
    if
        f.dispelSecret
        or not types
        or secret(info)
        or type(info) ~= "table"
        or Plain(info.isFullUpdate, true) ~= false
    then
        Dispel.Update(f, true)
        return
    end
    local added, updated, removed = info.addedAuras, info.updatedAuraInstanceIDs, info.removedAuraInstanceIDs
    if secret(added) or secret(updated) or secret(removed) then
        Dispel.Update(f, true)
        return
    end
    for _, aura in ipairs(type(added) == "table" and added or {}) do
        local id = idOf(aura)
        if id then
            types[id] = typeOf(aura)
        end
    end
    for _, id in ipairs(type(updated) == "table" and updated or {}) do
        if not secret(id) and type(id) == "number" then
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, f.unit, id)
            if not ok then
                Dispel.Update(f, true)
                return
            end
            types[id] = typeOf(aura)
        end
    end
    for _, id in ipairs(type(removed) == "table" and removed or {}) do
        if not secret(id) and type(id) == "number" then
            types[id] = nil
        end
    end
    Dispel.Show(f, choose(f))
end

--- On the frames' timer: someone else behind the token, or back in view, reads the auras again.
---@param f table
function Dispel.Poll(f)
    if not f.dispel or not f.unit then
        return
    end
    local guid, visible = UnitGUID(f.unit), UnitIsVisible(f.unit)
    if secret(guid) or secret(visible) then
        return
    end
    local stamp = f.unit .. ":" .. tostring(guid) .. ":" .. tostring(visible)
    if stamp ~= f.dispelStamp then
        f.dispelStamp = stamp
        Dispel.Update(f, true)
    end
end

--- The preview's example: a type's highlight, if the options show it there.
---@param f table
---@param index integer the sample's number (picks the type, in turns)
function Dispel.Sample(f, index)
    if not (f.dispel and opt("dispel.preview")) then
        Dispel.Show(f, nil)
        return
    end
    local order = Dispel.Order(f.uf.key, true)
    if #order == 0 or not index then
        Dispel.Show(f, nil)
        return
    end
    -- One sample in three clean, the others in turns of the types switched on.
    if index % 3 == 0 then
        Dispel.Show(f, nil)
        return
    end
    Dispel.Show(f, order[((index - 1) % #order) + 1])
end
