-- Personalization: the General and Appearance tabs of the core, with a live preview beside them.
-- Each tab scrolls inside the window when its rows don't fit.
---@type string, table
local _, ns = ...
local L = ns.L
local E = EternityUI
local Shape = E.Shape
local Theme = E.Theme
local Widgets = E.Widgets

local CORE = "EternityUI"
local THEMES = {
    "midnight",
    "obsidian",
    "azeroth",
    "horde",
    "alliance",
    "holo",
    "frost",
    "neon",
    "nightcity",
    "void",
    "graphite",
    "bubblegum",
    "sakura",
    "fuchsia",
    "cottoncandy",
    "borahae",
}
local ROW = 44
local NOTE_GAP = 6
local FIELD_PAD = 12 -- a V2 field's inset on each side (Widgets.Row)
local LABEL_GAP = 16 -- between a label and its control
local LABEL_PAD = 16 -- above and below a label on more than one line
local SLIDER_READOUT = 50 -- a slider's room for its value on the right
local PREVIEW, PREVIEW_MIN, PREVIEW_GAP = 300, 220, 22 -- the preview's width, and its gap to the tabs
local TABS_MIN = 460 -- the tabs' width the preview narrows for, down to its least

local controls = {} -- option path -> control
local tabs = {}
local stacks = {}
local rows = {} -- in order, for the search
local selector
local startupToggle -- account wide, not in the store: refreshed apart
local least = {} -- control -> the narrowest it may get when its row is short of room
local left, right -- the tabs' column and the preview's

local function setter(path)
    return function(value)
        E.store:Set(CORE, path, value)
    end
end

local function percent(value)
    return string.format("%d%%", math.floor(value * 100 + 0.5))
end

local function factor(value)
    return string.format("%.2f", value)
end

-- A dropdown that gives way to its label in a narrow window, its choice cut short to fit.
local function dropdown(tab, choices, onSelect)
    local control = Widgets.Dropdown(tab, choices, onSelect)
    control.label:SetPoint("RIGHT", -28, 0)
    control.label:SetWordWrap(false)
    least[control] = 160
    return control
end

-- A row in a tab. visible (optional) decides from the options whether it shows.
local function addRow(tab, path, label, control, visible)
    controls[path] = control
    -- Sliders and text boxes give way to their label in a narrow window (dropdowns: dropdown below).
    if control.bar then
        least[control] = 140
    elseif control:GetObjectType() == "EditBox" then
        least[control] = 160
    end
    local row = Widgets.Row(tab, label, control)
    row:SetHeight(ROW)
    stacks[tab] = stacks[tab] or {}
    table.insert(stacks[tab], { row = row, visible = visible })
    rows[#rows + 1] = { tab = tab, path = path, label = label, row = row }
end

local function buildGeneral(tab)
    addRow(
        tab,
        "general.themeAccent",
        L.THEME_ACCENT,
        Widgets.Toggle(tab, function(value)
            E.store:Set(CORE, "general.themeAccent", value)
            ns.Window.Refresh()
        end)
    )
    addRow(tab, "general.accentColor", L.ACCENT_COLOR, Widgets.Color(tab, setter("general.accentColor")), function()
        return not E.store:Get(CORE, "general.themeAccent")
    end)
    addRow(
        tab,
        "general.optionsScale",
        L.OPTIONS_SCALE,
        Widgets.Slider(tab, 0.7, 1.5, 0.05, factor, setter("general.optionsScale"))
    )
    -- How the modules' pages are laid out (ModulePage.lua and ListV2.lua). Same options either way.
    addRow(
        tab,
        "general.optionsVersion",
        L.OPTIONS_VERSION,
        dropdown(tab, {
            { "v1", L.OPTIONS_V1 },
            { "v2", L.OPTIONS_V2 },
        }, setter("general.optionsVersion"))
    )
    addRow(
        tab,
        "general.optionsFieldShade",
        L.OPTIONS_FIELD_SHADE,
        Widgets.Slider(tab, 0, 0.2, 0.01, percent, setter("general.optionsFieldShade")),
        function()
            return E.store:Get(CORE, "general.optionsVersion") == "v2"
        end
    )
    addRow(tab, "general.minimapEntry", L.MINIMAP_ENTRY, Widgets.Toggle(tab, setter("general.minimapEntry")))
    addRow(tab, "general.loadMessage", L.LOAD_MESSAGE, Widgets.Toggle(tab, setter("general.loadMessage")))
    -- Version check (core's Version.lua): the channels and the notice only matter while it's on.
    local function versionOn()
        return E.store:Get(CORE, "version.enabled")
    end
    addRow(
        tab,
        "version.enabled",
        L.VERSION_ENABLED,
        Widgets.Toggle(tab, function(value)
            E.store:Set(CORE, "version.enabled", value)
            ns.Window.Refresh()
        end)
    )
    addRow(tab, "version.group", L.VERSION_GROUP, Widgets.Toggle(tab, setter("version.group")), versionOn)
    addRow(tab, "version.guild", L.VERSION_GUILD, Widgets.Toggle(tab, setter("version.guild")), versionOn)
    addRow(tab, "version.notice", L.VERSION_NOTICE, Widgets.Toggle(tab, setter("version.notice")), versionOn)
    local note = Widgets.Input(tab, setter("general.profileNote"))
    note:SetWidth(240)
    note:SetMaxBytes(80)
    addRow(tab, "general.profileNote", L.PROFILE_NOTE, note)
    -- Startup metrics (core's Startup.lua): saved for the whole account, measured from the next
    -- load, so neither is a store option.
    startupToggle = Widgets.Toggle(tab, function(value)
        E.Startup.SetEnabled(value)
    end)
    addRow(tab, "general.startupMetrics", L.STARTUP_METRICS, startupToggle)
    controls["general.startupMetrics"] = nil
    local report = Widgets.Button(tab, L.STARTUP_OPEN, "ghost", function()
        E.StartupReport.Open()
    end)
    report:SetHeight(28)
    addRow(tab, "general.startupReport", L.STARTUP_ROW, report)
    controls["general.startupReport"] = nil
end

local function buildAppearance(tab)
    local themes = {}
    for i, key in ipairs(THEMES) do
        themes[i] = { key, L["THEME_" .. key] }
    end
    addRow(tab, "appearance.theme", L.THEME_LABEL, dropdown(tab, themes, setter("appearance.theme")))
    addRow(
        tab,
        "appearance.corners",
        L.CORNERS,
        dropdown(tab, {
            { "preset", L.PRESET },
            { "round", L.ROUND },
            { "soft", L.SOFT },
            { "sharp", L.SHARP },
        }, setter("appearance.corners"))
    )
    addRow(
        tab,
        "appearance.style",
        L.SURFACE,
        dropdown(tab, {
            { "preset", L.PRESET },
            { "glass", L.GLASS },
            { "flat", L.FLAT },
            { "neon", L.NEON },
        }, setter("appearance.style"))
    )
    addRow(
        tab,
        "appearance.font",
        L.FONT,
        dropdown(tab, {
            { "preset", L.PRESET },
            { "arialn", "Arial Narrow" },
            { "friz", "Friz Quadrata" },
            { "morpheus", "Morpheus" },
            { "skurri", "Skurri" },
            { "roboto", "Roboto" },
            { "opensans", "Open Sans" },
            { "quicksand", "Quicksand" },
            { "orbitron", "Orbitron" },
            { "cormorant", "Cormorant" },
        }, setter("appearance.font"))
    )
    addRow(
        tab,
        "appearance.fontScale",
        L.TEXT_SIZE,
        Widgets.Slider(tab, 0.8, 1.3, 0.05, factor, setter("appearance.fontScale"))
    )
    addRow(
        tab,
        "appearance.opacity",
        L.OPACITY,
        Widgets.Slider(tab, 0.6, 1, 0.02, percent, setter("appearance.opacity"))
    )
    addRow(tab, "appearance.pixelPerfect", L.PIXEL_PERFECT, Widgets.Toggle(tab, setter("appearance.pixelPerfect")))
    addRow(tab, "appearance.wallpaper", L.WALLPAPER, Widgets.Toggle(tab, setter("appearance.wallpaper")))
    addRow(
        tab,
        "appearance.wallpaperDim",
        L.WALLPAPER_DIM,
        Widgets.Slider(tab, 0.2, 0.9, 0.05, percent, setter("appearance.wallpaperDim"))
    )
    addRow(tab, "appearance.wallpaperOptions", L.WALLPAPER_OPTIONS, Widgets.Toggle(tab, setter("appearance.wallpaperOptions")))
    addRow(tab, "appearance.wallpaperChat", L.WALLPAPER_CHAT, Widgets.Toggle(tab, setter("appearance.wallpaperChat")))
    addRow(tab, "appearance.wallpaperQuests", L.WALLPAPER_QUESTS, Widgets.Toggle(tab, setter("appearance.wallpaperQuests")))
    addRow(tab, "appearance.wallpaperBags", L.WALLPAPER_BAGS, Widgets.Toggle(tab, setter("appearance.wallpaperBags")))
    -- How to make and place those images, with a request to paste into an AI (WallpaperGuide.lua).
    local guide = Widgets.Button(tab, L.GUIDE_OPEN, "ghost", function()
        ns.WallpaperGuide.Toggle()
    end)
    guide:SetHeight(28)
    addRow(tab, "appearance.wallpaperGuide", L.GUIDE_ROW, guide)
    -- A button, not an option: nothing to refresh from the store.
    controls["appearance.wallpaperGuide"] = nil
    addRow(tab, "appearance.portraits", L.PORTRAITS, Widgets.Toggle(tab, setter("appearance.portraits")))
    -- Under the last row shown (placed by refresh).
    local note = Widgets.Text(tab, 13, "muted")
    note:SetJustifyH("LEFT")
    note:SetText(L.PIXEL_PERFECT_NOTE:format(E.Pixel.PerfectScale()))
    tab.note = note
end

local function buildPreview(parent)
    local title = Widgets.Text(parent, 13, "muted")
    title:SetPoint("TOPLEFT")
    title:SetText(L.PREVIEW)

    local card = CreateFrame("Frame", nil, parent)
    card:SetPoint("TOPLEFT", 0, -24)
    card:SetPoint("TOPRIGHT", 0, -24)
    card:SetHeight(226)
    card.shape = Shape.New(card)

    local name = Widgets.Text(card, 18, "text")
    name:SetPoint("TOPLEFT", 18, -18)
    name:SetText(L.SAMPLE_NAME)
    local info = Widgets.Text(card, 14, "muted")
    info:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -4)
    info:SetText(L.SAMPLE_INFO)

    local health = card:CreateTexture(nil, "ARTWORK")
    health:SetPoint("TOPLEFT", 18, -76)
    health:SetSize(190, 16)
    local mana = card:CreateTexture(nil, "ARTWORK")
    mana:SetPoint("TOPLEFT", 18, -98)
    mana:SetSize(120, 8)

    local option = Widgets.Text(card, 15, "text")
    option:SetPoint("TOPLEFT", 18, -128)
    option:SetText(L.SAMPLE_OPTION)
    local toggle = Widgets.Toggle(card, function() end)
    toggle:SetPoint("TOPRIGHT", -18, -126)
    toggle:SetValue(true)

    local button = Widgets.Button(card, L.SAMPLE_BUTTON, "primary", function() end)
    button:SetPoint("BOTTOMLEFT", 18, 18)
    button:SetPoint("BOTTOMRIGHT", -18, 18)

    function card:Paint()
        Theme.PaintWindow(self.shape)
        health:SetColorTexture(Theme.accent[1], Theme.accent[2], Theme.accent[3], 1)
        local second = Theme.colors.accent2
        mana:SetColorTexture(second[1], second[2], second[3], 1)
    end
    Widgets.Track(card)

    local note = Widgets.Text(parent, 13, "muted")
    note:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -10)
    note:SetPoint("TOPRIGHT", card, "BOTTOMRIGHT", 0, -10)
    note:SetJustifyH("LEFT")
    note:SetText(L.PREVIEW_NOTE)
end

local function showTab(key)
    for name, tab in pairs(tabs) do
        tab:SetShown(name == key)
    end
end

local refresh -- below: lays the rows out again when a tab's size changes

local function build(frame)
    left = CreateFrame("Frame", nil, frame)
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMRIGHT", -(PREVIEW + PREVIEW_GAP), 0)

    selector = Widgets.Segmented(left, {
        { "general", L.TAB_GENERAL },
        { "appearance", L.TAB_APPEARANCE },
    }, showTab)
    selector:SetPoint("TOPLEFT")

    -- tabs[key] is the tab's scroll; its rows live in the scroll's child.
    for key, buildTab in pairs({ general = buildGeneral, appearance = buildAppearance }) do
        local scroll = Widgets.Scroll(left)
        scroll:SetPoint("TOPLEFT", 0, -42)
        scroll:SetPoint("BOTTOMRIGHT")
        tabs[key] = scroll
        buildTab(scroll.child)
        scroll:HookScript(
            "OnSizeChanged",
            ns.Window.Later(function()
                refresh()
            end)
        )
    end
    selector:SetValue("appearance")
    showTab("appearance")

    right = CreateFrame("Frame", nil, frame)
    right:SetPoint("TOPRIGHT")
    right:SetPoint("BOTTOMRIGHT")
    right:SetWidth(PREVIEW)
    buildPreview(right)
end

-- Fits a row in the tab's width: a dropdown, text box or slider narrows to leave its label room
-- (down to its least), and a label that still doesn't fit goes on to more lines, the row growing
-- to them. Returns the row's height.
local function fitRow(row, width)
    local field = E.store:Get(CORE, "general.optionsVersion") == "v2"
    local room = width - (field and 2 * FIELD_PAD or 0)
    local label, control = row.label, row.control
    label:SetWidth(0)
    local natural = math.ceil(label:GetStringWidth())
    if control then
        control.fullWidth = control.fullWidth or control:GetWidth()
        local size = control.fullWidth
        if least[control] then
            size = math.max(least[control], math.min(size, room - LABEL_GAP - natural))
            control:SetWidth(size)
            if control.bar then
                control.bar:GetParent():SetWidth(size - SLIDER_READOUT)
            end
        end
        room = room - LABEL_GAP - size
    end
    if natural <= room then
        return ROW
    end
    label:SetJustifyH("LEFT")
    label:SetWidth(math.max(room, 40))
    return math.max(ROW, math.ceil(label:GetStringHeight()) + 2 * LABEL_PAD)
end

function refresh()
    if startupToggle and E.Startup then
        startupToggle:SetValue(E.Startup.IsEnabled())
    end
    for path, control in pairs(controls) do
        if control.HasFocus and control:HasFocus() then
            control = nil
        end
        if control then
            local value = E.store:Get(CORE, path)
            if control.SetValue then
                control:SetValue(value)
            else
                control:SetText(value)
            end
        end
    end
    -- In a narrow window the preview gives the tabs some of its width.
    local preview = math.max(PREVIEW_MIN, math.min(PREVIEW, left:GetParent():GetWidth() - PREVIEW_GAP - TABS_MIN))
    if preview ~= right:GetWidth() then
        right:SetWidth(preview)
        left:SetPoint("BOTTOMRIGHT", -(preview + PREVIEW_GAP), 0)
    end
    for tab, stack in pairs(stacks) do
        -- The content is as wide as its scroll, less the scroll bar (the rows stretch to it).
        local scroll = tab:GetParent()
        tab:SetWidth(math.max(scroll:GetWidth() - 12, 1))
        local y = 0
        for _, entry in ipairs(stack) do
            local shown = not entry.visible or entry.visible()
            entry.row:SetShown(shown)
            if shown then
                entry.row:ClearAllPoints()
                entry.row:SetPoint("TOPLEFT", tab, "TOPLEFT", 0, y)
                entry.row:SetPoint("TOPRIGHT", tab, "TOPRIGHT", 0, y)
                entry.row.offset = -y
                local height = fitRow(entry.row, tab:GetWidth())
                entry.row:SetHeight(height)
                y = y - height
            end
        end
        local height = -y
        if tab.note then
            tab.note:ClearAllPoints()
            tab.note:SetPoint("TOPLEFT", tab, "TOPLEFT", 0, y - NOTE_GAP)
            tab.note:SetPoint("TOPRIGHT", tab, "TOPRIGHT", 0, y - NOTE_GAP)
            height = height + NOTE_GAP + math.ceil(tab.note:GetStringHeight()) + NOTE_GAP
        end
        scroll:SetContentHeight(height)
    end
end

local page = { key = "look", title = L.LOOK, note = L.LOOK_NOTE, Build = build, Refresh = refresh }
page.tabs = tabs -- for the tests

function page.Entries()
    ns.Window.Ensure(page)
    local entries = {}
    for _, row in ipairs(rows) do
        local key = row.tab == tabs.general.child and "general" or "appearance"
        entries[#entries + 1] = {
            label = row.label,
            path = row.path,
            tab = key,
            where = key == "general" and L.TAB_GENERAL or L.TAB_APPEARANCE,
        }
    end
    return entries
end

function page.Select(tab)
    if tab and tabs[tab] then
        selector:SetValue(tab)
        showTab(tab)
    end
end

function page.Reveal(path)
    for _, row in ipairs(rows) do
        if row.path == path and row.row:IsVisible() then
            -- Scrolled so the row shows, a row's height below the top when it can.
            row.tab:GetParent():ScrollTo((row.row.offset or 0) - ROW)
            ns.Search.Flash(row.row)
        end
    end
end

ns.Window.AddPage(page)
