-- EternityUI_UnitFrames: group and raid frames, on Blizzard's SecureGroupHeaderTemplate. The header
-- decides who goes in each button and shows or hides them, also in combat; we only style the
-- buttons. A new button is sized by the header's initialConfigFunction (restricted code) and
-- then calls back into Lua (CallMethod) to get its inside. All of a header's buttons are made
-- ahead of time, out of combat (startingIndex below 1), so none has to be made in combat: all
-- at once when the header is applied (prebuild). Only when that happens in combat are they made
-- after it, the ones in use first (one per frame) and the rest one every SLOW_GAP seconds.
-- Every attribute of a header is protected: they change only out of combat. The raid grouped by
-- group has one header per raid group, each in its own block (one header sorted by group fills
-- its columns straight on, so a group short of five took the next group's members).

---@type string, EternityUIUnitFramesNamespace
local addonName, ns = ...
local Style, Frame = ns.Style, ns.Frame
local U = Style.U

local MAX = { party = 5, raid = 40, grouppets = 40, tanks = 10 }
local BUDGET_MS = 6 -- time spent making buttons in one frame (at least one button)
local SLOW_GAP = 0.3 -- seconds between buttons of a header not in use yet
local SUBGROUPS, GROUP_SIZE = 8, 5 -- raid groups, and members in each
local BLOCK_GAP = 8 -- extra room between the blocks of two raid groups

---@class EternityUIUnitFramesGroups
local Groups = { headers = {} }
ns.Groups = Groups

-- The "Who counts as a tank" option -> the header's role filter.
Groups.TANK_ROLES = {
    marked = "MAINTANK,MAINASSIST",
    mainTanks = "MAINTANK",
    role = "TANK",
    all = "MAINTANK,MAINASSIST,TANK",
}

local POINTS = {
    down = { point = "TOP", x = 0, y = -1 },
    up = { point = "BOTTOM", x = 0, y = 1 },
    right = { point = "LEFT", x = 1, y = 0 },
    left = { point = "RIGHT", x = -1, y = 0 },
}

-- The usual way for new columns, across each way the frames grow.
local ACROSS = { down = "right", up = "right", right = "down", left = "down" }

--- Which way a header's frames grow and its new columns go (always across the frames: a choice
--- along them takes the usual one), and the holder's corner both start from.
---@param key string
---@return table directions { grow, column (from POINTS), corner }
function Groups.Directions(key)
    local name = U(key, "", "growth")
    if not POINTS[name] then
        name = "down"
    end
    local grow = POINTS[name]
    -- Only the raid and the pets have more than one column.
    local columnName = (key == "raid" or ns.ByKey[key].pets) and U(key, "", "columnGrowth") or nil
    local column = POINTS[columnName]
    if not column or (column.x == 0) == (grow.x == 0) then
        column = POINTS[ACROSS[name]]
    end
    local vertical = (grow.y > 0 or column.y > 0) and "BOTTOM" or "TOP"
    local horizontal = (grow.x < 0 or column.x < 0) and "RIGHT" or "LEFT"
    return { grow = grow, column = column, corner = vertical .. horizontal }
end

-- The snippet every new button runs: its size from the header, and its clicks.
local INITIAL = [[
    local header = self:GetParent()
    self:SetWidth(header:GetAttribute("etWidth"))
    self:SetHeight(header:GetAttribute("etHeight"))
    self:SetAttribute("*type1", "target")
    self:SetAttribute("*type2", "togglemenu")
    header:CallMethod("etInitialConfig", self:GetName())
]]

-- A secure group header in `holder`, for `def`, that lists up to `max` units.
local function newHeader(holder, def, name, max)
    -- The pets' header lists the pets of the group or raid instead of its members.
    local template = def.pets and "SecureGroupPetHeaderTemplate" or "SecureGroupHeaderTemplate"
    local header = CreateFrame("Frame", name, holder, template)
    header.def = def
    header.max = max
    function header.etInitialConfig(_, buttonName)
        local button = _G[buttonName]
        if button and InCombatLockdown() then
            -- Made in combat: this runs inside the header's secure update, which goes on to set
            -- the buttons' units; our code here would taint it and get those calls blocked. Its
            -- inside waits for the end of combat.
            EternityUI.Combat.Run("EternityUI_UnitFrames.build:" .. buttonName, function()
                header.etInitialConfig(header, buttonName)
            end)
            return
        end
        if button then
            button:RegisterForClicks("AnyUp")
            -- Timed apart in the startup report (/et startup) when the metrics are on.
            local startup = EternityUI.Startup
            if startup and startup.Measure then
                startup.Measure(addonName, "button: create", Frame.Build, button, def)
                startup.Measure(addonName, "button: style", Frame.Style, button)
            else
                Frame.Build(button, def)
                Frame.Style(button)
            end
        end
    end
    header:SetAttribute("template", "SecureUnitButtonTemplate")
    header:SetAttribute("initialConfigFunction", INITIAL)
    return header
end

--- The header and its holder (what the Mover moves) for "party" or "raid".
---@param def EternityUIUnitFramesUnit
---@return table holder
function Groups.New(def)
    local holder = CreateFrame("Frame", "EternityUIUnitFrames_" .. def.key, UIParent)
    holder:SetSize(10, 10)
    holder:SetPoint("CENTER", def.x, def.y)
    holder.header = newHeader(holder, def, "EternityUIUnitFrames_" .. def.key .. "Header", MAX[def.key])
    holder.active = { holder.header }
    Groups.headers[def.key] = holder
    return holder
end

-- The raid by group: one header per raid group, made the first time it's needed (out of combat).
local function subgroupHeaders(holder)
    if not holder.groups then
        local def = holder.header.def
        holder.groups = {}
        for group = 1, SUBGROUPS do
            local name = "EternityUIUnitFrames_" .. def.key .. "Group" .. group
            holder.groups[group] = newHeader(holder, def, name, GROUP_SIZE)
        end
    end
    return holder.groups
end

--- Where the raid's groups go when it's grouped by group: one block per group, side by side the
--- way new columns go, a new line of blocks after "Most columns". Out of the options of `key`.
---@param key string
---@return table layout
function Groups.SubgroupLayout(key)
    local width, height, gap = U(key, "", "width"), U(key, "", "height"), U(key, "", "gap")
    local dirs = Groups.Directions(key)
    local per = math.max(1, math.min(U(key, "", "perColumn"), GROUP_SIZE))
    local inner = math.ceil(GROUP_SIZE / per) -- columns inside one block
    local across = math.max(1, math.min(U(key, "", "columns"), SUBGROUPS))
    -- A block's frames grow along one side and its columns along the other.
    local long, wide = per, inner
    if dirs.grow.x ~= 0 then
        long, wide = inner, per
    end
    return {
        dirs = dirs,
        per = per,
        inner = inner,
        across = across, -- blocks in one line
        lines = math.ceil(SUBGROUPS / across),
        blockW = wide * width + (wide - 1) * gap,
        blockH = long * height + (long - 1) * gap,
        blockGap = gap + BLOCK_GAP,
    }
end

--- The offset of group `group`'s block from the holder's starting corner.
---@param layout table from Groups.SubgroupLayout
---@param group integer 1 to 8
---@return number x, number y
function Groups.SubgroupOffset(layout, group)
    local slot = (group - 1) % layout.across
    local line = math.floor((group - 1) / layout.across)
    local grow, column = layout.dirs.grow, layout.dirs.column
    local x = (column.x * slot + grow.x * line) * (layout.blockW + layout.blockGap)
    local y = (column.y * slot + grow.y * line) * (layout.blockH + layout.blockGap)
    return x, y
end

-- One block per raid group (header with only that group), each at its own place: a group short
-- of five leaves a hole instead of taking the next group's members, and it doesn't move when
-- someone joins in combat.
local function configureSubgroups(holder)
    local def = holder.header.def
    local key = def.key
    local gap = U(key, "", "gap")
    local layout = Groups.SubgroupLayout(key)
    local grow, column, corner = layout.dirs.grow, layout.dirs.column, layout.dirs.corner
    for group, header in ipairs(subgroupHeaders(holder)) do
        header:SetAttribute("etWidth", U(key, "", "width"))
        header:SetAttribute("etHeight", U(key, "", "height"))
        header:SetAttribute("point", grow.point)
        header:SetAttribute("xOffset", grow.x * gap)
        header:SetAttribute("yOffset", grow.y * gap)
        header:SetAttribute("showRaid", true)
        header:SetAttribute("showParty", U(key, "", "showSolo"))
        header:SetAttribute("showSolo", U(key, "", "showSolo"))
        header:SetAttribute("showPlayer", true)
        header:SetAttribute("groupBy", nil)
        header:SetAttribute("groupingOrder", nil)
        header:SetAttribute("groupFilter", tostring(group))
        header:SetAttribute("unitsPerColumn", layout.per)
        header:SetAttribute("maxColumns", layout.inner)
        header:SetAttribute("columnSpacing", gap)
        header:SetAttribute("columnAnchorPoint", column.point)
        local x, y = Groups.SubgroupOffset(layout, group)
        header:ClearAllPoints()
        header:SetPoint(corner, holder, corner, x, y)
    end
    -- The holder covers every block, for the Mover.
    local blocksW, blocksH = layout.across, layout.lines
    if column.x == 0 then
        blocksW, blocksH = layout.lines, layout.across
    end
    holder:SetSize(
        blocksW * layout.blockW + (blocksW - 1) * layout.blockGap,
        blocksH * layout.blockH + (blocksH - 1) * layout.blockGap
    )
    holder:SetScale(U(key, "", "scale"))
    return holder.groups
end

-- The header's attributes from the options. Returns the headers to show.
local function configure(holder)
    local header, def = holder.header, holder.header.def
    local key = def.key
    if key == "raid" and U(key, "", "groupBy") == "group" then
        return configureSubgroups(holder)
    end
    local width, height = U(key, "", "width"), U(key, "", "height")
    local gap = U(key, "", "gap")
    header:SetAttribute("etWidth", width)
    header:SetAttribute("etHeight", height)
    local dirs = Groups.Directions(key)
    local grow = dirs.grow
    header:SetAttribute("point", grow.point)
    header:SetAttribute("xOffset", grow.x * gap)
    header:SetAttribute("yOffset", grow.y * gap)
    header:ClearAllPoints()
    header:SetPoint(dirs.corner, holder, dirs.corner)
    local columns, perColumn = 1, MAX[key]
    if def.pets then
        header:SetAttribute("showParty", U(key, "", "inParty"))
        header:SetAttribute("showRaid", U(key, "", "inRaid"))
        header:SetAttribute("showPlayer", U(key, "", "showOwn"))
        header:SetAttribute("showSolo", U(key, "", "showOwn"))
        perColumn = U(key, "", "perColumn")
        columns = U(key, "", "columns")
        header:SetAttribute("unitsPerColumn", perColumn)
        header:SetAttribute("maxColumns", columns)
        header:SetAttribute("columnSpacing", gap)
        header:SetAttribute("columnAnchorPoint", dirs.column.point)
    elseif def.tanks then
        -- The raid's tanks, by the header's role filter: main tanks and assists as the raid marks
        -- them, and those whose group role is tank.
        header:SetAttribute("showRaid", true)
        header:SetAttribute("showParty", U(key, "", "showSolo"))
        header:SetAttribute("showPlayer", true)
        header:SetAttribute("showSolo", false)
        header:SetAttribute("groupBy", nil)
        header:SetAttribute("groupingOrder", nil)
        header:SetAttribute("groupFilter", nil)
        header:SetAttribute("roleFilter", Groups.TANK_ROLES[U(key, "", "roles")] or Groups.TANK_ROLES.marked)
        header:SetAttribute("strictFiltering", false)
        header:SetAttribute("unitsPerColumn", MAX[key])
        header:SetAttribute("maxColumns", 1)
        perColumn = 4 -- the Mover's block: room for a few (the header lists up to MAX)
    elseif key == "party" then
        header:SetAttribute("showParty", true)
        header:SetAttribute("showPlayer", U(key, "", "showPlayer"))
        -- In a raid the header lists your raid group as a party (it is one): showRaid would list
        -- the first five of the whole raid instead. Whether it shows there is up to raidDriver.
        header:SetAttribute("showRaid", false)
        header:SetAttribute("showSolo", false)
        -- In a raid, at most one column of five.
        header:SetAttribute("unitsPerColumn", 5)
        header:SetAttribute("maxColumns", 1)
    else
        header:SetAttribute("showRaid", true)
        header:SetAttribute("showParty", U(key, "", "showSolo"))
        header:SetAttribute("showSolo", U(key, "", "showSolo"))
        header:SetAttribute("showPlayer", true)
        -- By group has a header per group (configureSubgroups).
        if U(key, "", "groupBy") == "class" then
            header:SetAttribute("groupBy", "CLASS")
            header:SetAttribute("groupingOrder", "WARRIOR,PALADIN,HUNTER,ROGUE,PRIEST,SHAMAN,MAGE,WARLOCK,DRUID,DEATHKNIGHT,MONK,DEMONHUNTER,EVOKER")
            header:SetAttribute("groupFilter", "1,2,3,4,5,6,7,8")
        else
            header:SetAttribute("groupBy", nil)
            header:SetAttribute("groupingOrder", nil)
            header:SetAttribute("groupFilter", "1,2,3,4,5,6,7,8")
        end
        perColumn = U(key, "", "perColumn")
        columns = U(key, "", "columns")
        header:SetAttribute("unitsPerColumn", perColumn)
        header:SetAttribute("maxColumns", columns)
        header:SetAttribute("columnSpacing", gap)
        header:SetAttribute("columnAnchorPoint", dirs.column.point)
    end
    -- The holder covers the whole block, for the Mover.
    local rows = math.max(1, math.min(perColumn, MAX[key]))
    columns = math.max(1, math.min(columns, math.ceil(MAX[key] / rows)))
    local long, wide = rows, columns
    if grow.x ~= 0 then
        long, wide = columns, rows
    end
    holder:SetSize(wide * width + (wide - 1) * gap, long * height + (long - 1) * gap)
    holder:SetScale(U(key, "", "scale"))
    return { header }
end

local queue = {} -- headers whose buttons are still being made, in order
local builder
local nextSlow = 0 -- GetTime() when the next button not in use may be made

-- Makes one more of a header's buttons (out of combat, with the header shown): for a moment it
-- lists that many units ahead of the real ones. True once it has all it can have (the options
-- may allow fewer than MAX).
local function buildOne(header)
    local count = (header.made or 0) + 1
    header.made = count
    header:SetAttribute("startingIndex", -count + 1)
    header:SetAttribute("startingIndex", 1)
    if count >= header.max or not header:GetAttribute("child" .. count) then
        header.built = true
    end
    return header.built
end

-- Drops the headers done or switched off.
local function prune()
    for i = #queue, 1, -1 do
        local header = queue[i]
        if header.built or not header:IsShown() then
            header.queued = nil
            table.remove(queue, i)
        end
    end
end

--- True when a header's buttons may be needed now: your group, or the raid while you're in one.
---@param key string
---@return boolean
function Groups.InUse(key)
    if key == "party" then
        return true
    elseif key == "raid" or key == "tanks" then
        return IsInRaid() and true or false
    end
    return IsInGroup() and true or false -- the group's pets
end

-- The first header still making buttons: one in use, or else (urgent false) any.
local function nextHeader(urgent)
    prune()
    for _, header in ipairs(queue) do
        if Groups.InUse(header.def.key) then
            return header
        end
    end
    if urgent then
        return nil
    end
    return queue[1]
end

local function work()
    local start = debugprofilestop()
    repeat
        local header = nextHeader(true)
        if not header then
            break
        end
        buildOne(header)
    until debugprofilestop() - start >= BUDGET_MS
    -- Nothing in use is waiting: one button not in use, now and then.
    if not nextHeader(true) and GetTime() >= nextSlow then
        local header = nextHeader(false)
        if header then
            buildOne(header)
            nextSlow = GetTime() + SLOW_GAP
        end
    end
end

local function step()
    if InCombatLockdown() then
        return -- protected: it goes on after combat
    end
    if not nextHeader(false) then
        builder:SetScript("OnUpdate", nil)
        return
    end
    -- Shows in the startup report (/et startup) when the metrics are on.
    local startup = EternityUI.Startup
    if startup and startup.Measure then
        startup.Measure(addonName, "group buttons", work)
    else
        work()
    end
end

-- Makes all of a header's buttons in one go (out of combat, with the header shown).
local function buildAll(header)
    local max = header.max
    header.made = max
    header:SetAttribute("startingIndex", -max + 1)
    header:SetAttribute("startingIndex", 1)
    header.built = true
end

-- Makes a header's buttons. Out of combat, all at once: an empty button is cheap (its auras and
-- 3D portrait come when they're used), and one go hands the group's members out once. Making
-- them a few per frame moved every member to another button at each step, about 20 ms each
-- time in a group. In combat they're queued and made over the frames after it.
local function prebuild(header)
    if header.built or header.queued then
        return
    end
    if not InCombatLockdown() then
        local startup = EternityUI.Startup
        if startup and startup.Measure then
            startup.Measure(addonName, "group buttons", buildAll, header)
        else
            buildAll(header)
        end
        return
    end
    header.queued = true
    queue[#queue + 1] = header
    builder = builder or CreateFrame("Frame")
    builder:SetScript("OnUpdate", step)
end

--- Headers still making their buttons.
---@return integer
function Groups.Pending()
    local count = 0
    for _, header in ipairs(queue) do
        if not header.built then
            count = count + 1
        end
    end
    return count
end

--- Makes every queued button now (out of combat). For the tests.
function Groups.FinishBuilding()
    while not InCombatLockdown() do
        local header = nextHeader(false)
        if not header then
            break
        end
        buildOne(header)
    end
end

--- Applies the options to a group header (out of combat): attributes, sizes, shown or not.
-- Every header of a holder made so far: the single one and the raid's per group.
local function allHeaders(holder)
    local all = { holder.header }
    for _, header in ipairs(holder.groups or {}) do
        all[#all + 1] = header
    end
    return all
end

-- Blizzard's header only adds anchors to the buttons it shows, it never clears them: after a
-- change of layout the old ones stayed (frames stretched or out of place until a /reload). So
-- while the options go in it waits ("_ignore", which its own code checks), then its buttons lose
-- their anchors and it lays them out once, with all the new attributes.
local function holdLayout(holder)
    for _, header in ipairs(allHeaders(holder)) do
        header:SetAttribute("_ignore", true)
    end
end

local function releaseLayout(holder)
    for _, header in ipairs(allHeaders(holder)) do
        for i = 1, header.max do
            local button = header:GetAttribute("child" .. i)
            if not button then
                break
            end
            button:ClearAllPoints()
        end
        header:SetAttribute("_ignore", nil)
        -- Any other attribute makes a shown header lay its buttons out again (a hidden one does
        -- it when shown).
        header.etLayouts = (header.etLayouts or 0) + 1
        header:SetAttribute("etLayout", header.etLayouts)
    end
end

-- The group frame in a raid: the header shows your raid group there, as a party, whatever its
-- attributes say. Unless "Also in a raid" is on, a state driver hides it while you're in a raid,
-- so the game shows and hides it, in combat too. Changed only out of combat, as the header.
local VISIBILITY = "[group:raid] hide; show"

local function dropRaidDriver(holder)
    if holder.raidDriver then
        UnregisterStateDriver(holder.header, "visibility")
        holder.raidDriver = nil
    end
end

local function raidDriver(holder)
    local def = holder.header.def
    if def.key == "party" and not U(def.key, "", "showInRaid") then
        RegisterStateDriver(holder.header, "visibility", VISIBILITY)
        holder.raidDriver = true
    end
end

function Groups.Apply(holder, enabled)
    -- Back to shown or hidden by us; the buttons are made with the header shown (prebuild).
    dropRaidDriver(holder)
    holdLayout(holder)
    local active = configure(holder)
    local shown = {}
    for _, header in ipairs(active) do
        shown[header] = true
    end
    -- The headers of the other way of grouping, hidden.
    for _, header in ipairs(allHeaders(holder)) do
        if not (enabled and shown[header]) then
            header:Hide()
        end
    end
    releaseLayout(holder)
    holder.active = active
    if not enabled then
        return
    end
    for _, header in ipairs(active) do
        header:Show()
        prebuild(header)
    end
    for _, button in ipairs(Groups.Buttons(holder)) do
        if button.uf then
            Frame.Style(button)
        end
    end
    raidDriver(holder)
end

--- The buttons made so far in a holder's headers in use, in order (group 1's first).
---@param holder table
---@return table buttons
function Groups.Buttons(holder)
    local list = {}
    for _, header in ipairs(holder.active or { holder.header }) do
        for i = 1, header.max do
            local button = header:GetAttribute("child" .. i)
            if not button then
                break
            end
            list[#list + 1] = button
        end
    end
    return list
end
