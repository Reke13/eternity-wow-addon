-- The options window: a sidebar of pages and one page at a time. Pages build on first view.
-- A page is { key, title, note, Build(frame), Refresh() }. Esc closes through keyboard input
-- instead of UISpecialFrames, which taints. The window is resized by its bottom right corner; its
-- size and place are kept for the whole account, like the Mover's panels. It can be dragged partly
-- off the screen, but 100 px of it always show (Widgets.KeepReachable).
---@type string, table
local _, ns = ...
local L = ns.L
local E = EternityUI
local Shape = E.Shape
local Theme = E.Theme
local Widgets = E.Widgets

local WIDTH, HEIGHT = 1100, 700
local MIN_WIDTH, MIN_HEIGHT = 880, 520
-- As far as the screen goes, ultrawide ones too (the screen's own size is the real limit).
local MAX_WIDTH, MAX_HEIGHT = 8000, 4000
local GRIP = 16
local SIDEBAR = 232
-- Where the body starts at least: below the close button.
local TOP = 60

local Window = { pages = {}, pending = {} }
ns.Window = Window
E.OptionsWindow = Window

--- Wraps a layout that follows the window's size (an OnSizeChanged handler) so it waits while the
--- corner is dragged: then it runs once, on release, instead of on every frame of the drag.
---@param layout function
---@return function
function Window.Later(layout)
    return function(...)
        if Window.sizing then
            Window.pending[layout] = true
            return
        end
        layout(...)
    end
end

--- Adds a page to the sidebar, in call order.
---@param page table
function Window.AddPage(page)
    Window.pages[#Window.pages + 1] = page
end

--- Builds a page the first time it's needed.
---@param page table
function Window.Ensure(page)
    if not page.frame then
        page.frame = CreateFrame("Frame", nil, Window.chrome.body)
        page.frame:SetAllPoints()
        page.Build(page.frame)
    end
end

--- The title above the body. A page's note (its description) goes in the "i" beside the title,
--- with sections ({ title, text }, like the open tab's description) under it; status is a short
--- line shown under the title (the search's count). The body starts below them.
---@param title string
---@param note string?
---@param status string?
---@param sections table[]?
function Window.SetHeader(title, note, status, sections)
    local chrome = Window.chrome
    chrome.title:SetText(title)
    chrome.info:Set(title, note, sections)
    chrome.note:SetText(status or "")
    chrome.note:SetShown(status ~= nil and status ~= "")
    local top = 20 + chrome.title:GetStringHeight() + 14
    if chrome.note:IsShown() then
        top = top + 5 + chrome.note:GetStringHeight()
    end
    chrome.body:ClearAllPoints()
    chrome.body:SetPoint("TOPLEFT", SIDEBAR + 26, -math.max(TOP, math.ceil(top)))
    chrome.body:SetPoint("BOTTOMRIGHT", -26, 22)
    -- The open page's own button beside the close button (V2's preview), not during a search.
    local page = Window.current
    local action = status == nil and page and page.HeaderAction and page.HeaderAction()
    chrome.action.run = action and action.run
    chrome.action:SetShown(action ~= nil)
    if action then
        chrome.action.label:SetText(action.text)
        chrome.action:SetWidth(math.max(90, chrome.action.label:GetStringWidth() + 28))
    end
end

--- Rewrites the current page's header, for a page whose sections changed (another tab opened).
function Window.RefreshHeader()
    local page = Window.current
    if page and Window.chrome and not ns.Search.active then
        Window.SetHeader(page.title, page.note, nil, page.Sections and page.Sections())
    end
end

--- Shows a page, building it the first time.
---@param page table
function Window.Show(page)
    ns.Search.Close()
    Window.Ensure(page)
    for _, other in ipairs(Window.pages) do
        if other.frame then
            other.frame:SetShown(other == page)
        end
        other.nav:SetActive(other == page)
    end
    Window.RevealNav(page)
    Window.current = page
    Window.RefreshHeader()
    Window.Refresh()
end

-- The page list only stops at the top of an entry (or of the Modules caption): never with an entry
-- cut in half under the logo. The content gets room below the last entry for its last stop.

-- The highest stop that shows the end of the list.
local function lastStop(nav)
    local range = nav.listHeight - nav:GetHeight()
    for _, stop in ipairs(nav.stops) do
        if stop >= range then
            return stop
        end
    end
    return nav.stops[#nav.stops]
end

--- Scrolls the page list to a stop (the nearest one at or below offset).
---@param offset number
function Window.ScrollNav(offset)
    local nav = Window.chrome.nav
    if not nav or nav:GetHeight() <= 0 then
        return
    end
    local last = math.max(lastStop(nav), 0)
    local target = 0
    for _, stop in ipairs(nav.stops) do
        if stop <= offset + 0.5 and stop <= last then
            target = stop
        end
    end
    if nav.listHeight <= nav:GetHeight() then
        target = 0
    end
    nav:SetContentHeight(math.max(nav.listHeight, last + nav:GetHeight()))
    nav:SetVerticalScroll(target)
    nav:SetContentHeight(nav.child:GetHeight()) -- moves the thumb
end

--- Scrolls the page list so the page's entry is in view (it may be opened from elsewhere).
---@param page table
function Window.RevealNav(page)
    local nav = Window.chrome.nav
    local height = nav and nav:GetHeight() or 0
    if not page.navTop or height <= 0 then
        return
    end
    local top, bottom = page.navTop, page.navTop + page.nav:GetHeight()
    local offset = nav:GetVerticalScroll()
    if top < offset then
        Window.ScrollNav(top)
    elseif bottom > offset + height then
        -- The first stop that shows the entry's bottom.
        for _, stop in ipairs(nav.stops) do
            if stop + height >= bottom then
                Window.ScrollNav(stop)
                return
            end
        end
    end
end

--- Updates what the window shows from the current state.
function Window.Refresh()
    local page = Window.current
    if page and page.Refresh then
        page.Refresh()
    end
    Window.chrome.profile:SetText(L.PROFILE_LINE:format(E.store:GetProfileName()))
    Window.RefreshVersion()
end

--- Shows the newer version beside ours once the group or guild has told of one.
function Window.RefreshVersion()
    local chrome = Window.chrome
    if not chrome or not chrome.newer then
        return
    end
    local newer = E.NewerVersion and E.NewerVersion()
    chrome.newer:SetText(newer and L.NEW_VERSION:format(newer) or "")
    chrome.newerHover:SetShown(newer ~= nil)
end

if E.NEWER_VERSION then
    E.Events.Listen(E.NEWER_VERSION, Window, Window.RefreshVersion)
end

local function buildSidebar(frame)
    local chrome = Window.chrome
    local logo = Widgets.Text(frame, 23, "text")
    logo:SetPoint("TOPLEFT", 22, -20)
    logo:SetText("Eternity")
    local version = Widgets.Text(frame, 12, "muted")
    version:SetPoint("BOTTOMLEFT", logo, "BOTTOMRIGHT", 8, 3)
    version:SetText(E.version)
    chrome.version = version

    -- A newer version heard from the group or guild (core's Version.lua), in orange beside ours,
    -- with a tooltip that says where to get it.
    chrome.newer = Widgets.Text(frame, 12, { 1, 0.6, 0.2, 1 })
    chrome.newer:SetPoint("BOTTOMLEFT", version, "BOTTOMRIGHT", 6, 0)
    local hover = CreateFrame("Frame", nil, frame)
    hover:SetAllPoints(chrome.newer)
    hover:EnableMouse(true)
    Widgets.AttachTooltip(hover, function(tip)
        local newer = E.NewerVersion and E.NewerVersion()
        if newer then
            tip:SetTitle(L.NEW_VERSION_TITLE)
            tip:AddLine(L.NEW_VERSION_LINE:format(newer, E.version))
            tip:AddHint(E.RELEASES_URL)
        end
    end, "BOTTOM")
    chrome.newerHover = hover

    -- The active profile, on the logo's line and flush right; cut with "..." if it's long.
    chrome.profile = Widgets.Text(frame, 13, "muted")
    chrome.profile:SetPoint("BOTTOMLEFT", chrome.newer, "BOTTOMRIGHT", 8, 0)
    chrome.profile:SetPoint("RIGHT", frame, "LEFT", SIDEBAR - 16, 0)
    chrome.profile:SetJustifyH("RIGHT")
    chrome.profile:SetWordWrap(false)

    -- A thin accent line under the logo, fading out to the right.
    local divider = CreateFrame("Frame", nil, frame)
    divider:SetPoint("TOPLEFT", 22, -52)
    divider:SetPoint("TOPRIGHT", frame, "TOPLEFT", SIDEBAR - 16, -52)
    divider:SetHeight(E.Pixel.Size(frame) * 2)
    divider.texture = divider:CreateTexture(nil, "ARTWORK")
    divider.texture:SetAllPoints()
    divider.texture:SetTexture("Interface\\Buttons\\WHITE8X8")
    function divider:Paint()
        local a = Theme.accent
        self.texture:SetGradient("HORIZONTAL", CreateColor(a[1], a[2], a[3], 0.9), CreateColor(a[1], a[2], a[3], 0))
    end
    Widgets.Track(divider)

    local search = ns.Search.Build(frame, chrome.body)
    search:SetPoint("TOPLEFT", 16, -62)
    search:SetPoint("TOPRIGHT", frame, "TOPLEFT", SIDEBAR - 16, -62)

    -- The page list scrolls when it doesn't fit (many modules, or a small options scale).
    local nav = Widgets.Scroll(frame)
    nav:SetPoint("TOPLEFT", 0, -100)
    nav:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", SIDEBAR - 4, 16)
    chrome.nav = nav

    local y = 0
    nav.stops = { 0 }
    for _, page in ipairs(Window.pages) do
        if page.module and not chrome.section then
            if y ~= 0 then
                nav.stops[#nav.stops + 1] = -y
            end
            chrome.section = Widgets.Text(nav.child, 13, "muted")
            chrome.section:SetPoint("TOPLEFT", 22, y - 12)
            chrome.section:SetText(L.MODULES:upper())
            y = y - 34
        end
        page.nav = Widgets.Button(nav.child, page.title, "nav", function()
            Window.Show(page)
        end)
        page.nav:SetPoint("TOPLEFT", 12, y)
        page.nav:SetWidth(SIDEBAR - 24)
        page.navTop = -y
        if y ~= 0 and nav.stops[#nav.stops] ~= -y then
            nav.stops[#nav.stops + 1] = -y
        end
        y = y - 36
    end
    nav.listHeight = -y
    nav:SetContentHeight(-y)
    -- One entry per wheel step, always stopping at an entry's top.
    nav:SetScript("OnMouseWheel", function(self, delta)
        local offset = self:GetVerticalScroll()
        local index = 1
        for i, stop in ipairs(self.stops) do
            if stop <= offset + 0.5 then
                index = i
            end
        end
        index = math.max(1, math.min(#self.stops, index - delta))
        Window.ScrollNav(self.stops[index])
    end)
    nav:HookScript("OnSizeChanged", function()
        Window.ScrollNav(nav:GetVerticalScroll())
    end)

    local line = Widgets.Rect(frame, Theme.colors.line)
    line:SetPoint("TOPLEFT", SIDEBAR, 0)
    line:SetPoint("BOTTOMLEFT", SIDEBAR, 0)
    line:SetWidth(E.Pixel.Size(frame))
end

local function buildHeader(frame)
    local chrome = Window.chrome
    chrome.title = Widgets.Text(frame, 25, "text")
    chrome.title:SetPoint("TOPLEFT", SIDEBAR + 26, -20)
    chrome.info = Widgets.Info(frame)
    chrome.info:SetPoint("LEFT", chrome.title, "RIGHT", 8, 0)
    chrome.note = Widgets.Text(frame, 14, "muted")
    chrome.note:SetPoint("TOPLEFT", chrome.title, "BOTTOMLEFT", 0, -5)
    -- Up to the close button: a longer line wraps instead of running out of the window.
    chrome.note:SetWidth(WIDTH - SIDEBAR - 26 - 70) -- Window.Fit follows the window's width
    chrome.note:SetJustifyH("LEFT")
    chrome.note:SetWordWrap(true)

    local close = Widgets.Button(frame, "×", "ghost", function()
        frame:Hide()
    end)
    close:SetSize(34, 34)
    close:SetPoint("TOPRIGHT", -18, -18)
    chrome.action = Widgets.Button(frame, "", "ghost", function()
        if chrome.action.run then
            chrome.action.run()
        end
    end)
    chrome.action:SetHeight(34)
    chrome.action:SetPoint("RIGHT", close, "LEFT", -8, 0)
    chrome.action:Hide()

    chrome.body = CreateFrame("Frame", nil, frame)
    chrome.body:SetPoint("TOPLEFT", SIDEBAR + 26, -TOP)
    chrome.body:SetPoint("BOTTOMRIGHT", -26, 22)
end

-- The size kept for the window, within the bounds and the screen.
local function savedSize(frame)
    local size = E.store.raw.optionsSize
    local width = type(size) == "table" and tonumber(size.w) or WIDTH
    local height = type(size) == "table" and tonumber(size.h) or HEIGHT
    local ratio = UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
    local maxWidth = math.max(MIN_WIDTH, math.min(MAX_WIDTH, math.floor(UIParent:GetWidth() * ratio)))
    local maxHeight = math.max(MIN_HEIGHT, math.min(MAX_HEIGHT, math.floor(UIParent:GetHeight() * ratio)))
    return math.max(MIN_WIDTH, math.min(width, maxWidth)), math.max(MIN_HEIGHT, math.min(height, maxHeight))
end

--- What follows the window's size directly: the header's note wraps at its width. Cheap, so it
--- runs on every frame of a drag too.
function Window.Fit()
    local chrome, frame = Window.chrome, Window.frame
    if chrome and chrome.note and frame then
        chrome.note:SetWidth(math.max(frame:GetWidth() - SIDEBAR - 26 - 70, 100))
    end
end

-- How much bigger one unit of the window is than one unit of UIParent.
local function relativeScale(frame)
    return frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
end

-- Keeps where the window is: its top left corner from UIParent's, in UIParent units, so a
-- change of the window's own scale leaves the corner in place.
local function savePosition(frame)
    local left, top = frame:GetLeft(), frame:GetTop()
    if not (left and top) then
        return
    end
    local scale = relativeScale(frame)
    E.store.raw.optionsPoint = { x = left * scale, y = top * scale - UIParent:GetHeight() }
end

-- Puts the window where it was left (centered the first time), then back on the screen if that
-- spot is too far out for this screen or UI scale.
local function placeSaved(frame)
    local saved = E.store.raw.optionsPoint
    local x, y = type(saved) == "table" and tonumber(saved.x), type(saved) == "table" and tonumber(saved.y)
    frame:ClearAllPoints()
    if x and y then
        local scale = relativeScale(frame)
        frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x / scale, y / scale)
    else
        frame:SetPoint("CENTER")
    end
    Widgets.BringOnScreen(frame)
end

-- The layouts that waited for the end of a drag (Window.Later), then the open page.
local function settle()
    local pending = Window.pending
    Window.pending = {}
    for layout in pairs(pending) do
        layout()
    end
    Window.RefreshHeader()
    Window.Refresh()
end

-- The corner that resizes the window; its top left corner stays put while it's dragged. The size
-- follows the cursor through the grip's own OnUpdate rather than StartSizing, so the corner stays
-- under the cursor at any options scale. While it's dragged only anchored frames follow; the pages
-- lay themselves out again on release.
local function buildGrip(frame)
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(GRIP, GRIP)
    grip:SetPoint("BOTTOMRIGHT", -4, 4)
    grip:SetFrameLevel(frame:GetFrameLevel() + 50)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    local function follow()
        local sizing = Window.sizing
        if not sizing then
            return
        end
        local x, y = GetCursorPosition()
        local scale = frame:GetEffectiveScale()
        local width = math.max(MIN_WIDTH, math.min(x / scale + sizing.dx - sizing.left, sizing.maxWidth))
        local height = math.max(MIN_HEIGHT, math.min(sizing.top - (y / scale - sizing.dy), sizing.maxHeight))
        width, height = math.floor(width + 0.5), math.floor(height + 0.5)
        if width ~= sizing.width or height ~= sizing.height then
            sizing.width, sizing.height = width, height
            frame:SetSize(width, height)
        end
    end
    local function stop()
        if not Window.sizing then
            return
        end
        grip:SetScript("OnUpdate", nil)
        Window.sizing = nil
        local width, height = math.floor(frame:GetWidth() + 0.5), math.floor(frame:GetHeight() + 0.5)
        E.store.raw.optionsSize = { w = width, h = height }
        savePosition(frame)
        settle()
    end
    grip:SetScript("OnMouseDown", function(_, button)
        if button and button ~= "LeftButton" then
            return
        end
        local left, top, right, bottom = frame:GetLeft(), frame:GetTop(), frame:GetRight(), frame:GetBottom()
        if not (left and top and right and bottom) then
            return
        end
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        local x, y = GetCursorPosition()
        local scale = frame:GetEffectiveScale()
        local ratio = UIParent:GetEffectiveScale() / scale
        -- Where the cursor grabbed the corner, so the window doesn't jump to it; it never grows
        -- past the screen's right or bottom edge.
        Window.sizing = {
            left = left,
            top = top,
            dx = right - x / scale,
            dy = y / scale - bottom,
            maxWidth = math.max(MIN_WIDTH, math.min(MAX_WIDTH, UIParent:GetWidth() * ratio - left)),
            maxHeight = math.max(MIN_HEIGHT, math.min(MAX_HEIGHT, top)),
        }
        grip:SetScript("OnUpdate", follow)
    end)
    grip:SetScript("OnMouseUp", stop)
    grip:SetScript("OnHide", stop)
    return grip
end

local function build()
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:SetResizable(true)
    frame:SetResizeBounds(MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        self:SetUserPlaced(false)
        savePosition(self)
    end)
    frame:Hide()

    frame.shape = Shape.New(frame)
    frame.wallpaper = Theme.NewWallpaper(frame)
    function frame:Paint()
        Theme.PaintWindow(self.shape)
        Theme.PaintWallpaper(self.wallpaper, "window")
        self:SetScale(E.store:Get("EternityUI", "general.optionsScale"))
    end
    Widgets.Track(frame)

    -- Keys go on to the game except Esc, which can't be caught in combat.
    frame:EnableKeyboard(true)
    frame:SetScript("OnShow", function(self)
        E.Combat.Run(self, function()
            self:SetPropagateKeyboardInput(true)
        end)
        -- Opened from the Mover (an element's options): it must stay reachable above the Mover.
        ns.MoverScene.SetBehind(true)
    end)
    frame:SetScript("OnHide", function()
        ns.Search.Blur()
        ns.MoverScene.SetBehind(false)
    end)
    frame:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" and not InCombatLockdown() then
            self:SetPropagateKeyboardInput(false)
            self:Hide()
        end
    end)

    Window.frame = frame
    Window.chrome = {}
    ns.ModulePage.AddAll()
    buildHeader(frame)
    buildSidebar(frame)
    Window.grip = buildGrip(frame)
    Widgets.KeepReachable(frame)
    frame:SetSize(savedSize(frame))
    placeSaved(frame)
    Window.Fit()
    frame:HookScript("OnSizeChanged", Window.Fit)
    Window.RefreshVersion()
    Window.Show(Window.pages[1])
end

--- Opens the window on a module's page, optionally on a tab and a picked group.
---@param module string
---@param tab string?
---@param group string?
function Window.Open(module, tab, group)
    if not Window.frame then
        build()
    end
    Window.frame:Show()
    for _, page in ipairs(Window.pages) do
        if page.key == module then
            Window.Show(page)
            if page.Select then
                page.Select(tab, group)
            end
        end
    end
end

--- Puts the window in the middle of the screen, keeping its size, and keeps that spot.
function Window.Center()
    local frame = Window.frame
    if not frame then
        return
    end
    frame:ClearAllPoints()
    frame:SetPoint("CENTER")
    savePosition(frame)
end

--- Opens or closes the window.
function Window.Toggle()
    if not Window.frame then
        build()
    end
    Window.frame:SetShown(not Window.frame:IsShown())
    if Window.frame:IsShown() then
        Window.Refresh()
    end
end

E.Events.Listen(E.CONFIG_CHANGED, Window, function(_, _, path)
    if path == "general.optionsScale" and Window.frame then
        Window.frame:Paint()
        placeSaved(Window.frame)
    end
    -- Another layout or level for the modules' pages: the open one is laid out again now.
    local relayout = path == "general.optionsVersion"
        or path == "general.optionsLevel"
        or path == "general.optionsFieldShade"
    -- The core's rows (Widgets.Row) draw as V2 fields too, in pages and tabs modules draw.
    if path == "general.optionsVersion" or path == "general.optionsFieldShade" then
        Widgets.RepaintAll()
    end
    if Window.frame and Window.frame:IsShown() and path and (relayout or path:sub(1, 1) == "@") then
        Window.Refresh()
    end
end)
