-- Reads the module's options. A full apply reads thousands of them (every button reads the same
-- button and bar options and turns the same colors into numbers), so while a pass runs
-- (Settings.Pass) each option is read from the store once and each color resolved once. Any
-- change to the module's options during a pass empties the caches (Settings.Forget, from
-- OnConfigChanged), so a pass never sees an old value.

---@type string, EternityUIActionBarsNamespace
local addonName, ns = ...
local E = EternityUI

---@class EternityUIActionBarsSettings
local Settings = {}
ns.Settings = Settings

-- The caches of the pass running (path -> value, color -> { r, g, b, a }), or nil outside a pass.
local cache, colors
-- Stands for nil in the cache (an option the group doesn't have, like "all.buttons").
local NONE = {}

--- The option's effective value.
---@param path string
---@return any
function Settings.Get(path)
    if not cache then
        return (E.store:Get(addonName, path))
    end
    local value = cache[path]
    if value == nil then
        value = E.store:Get(addonName, path)
        cache[path] = value == nil and NONE or value
        return value
    end
    if value == NONE then
        return nil
    end
    return value
end

--- A color option's value ("#RRGGBB[AA]" or a theme color like "@accent") as r, g, b, a.
---@param hex string
---@return number, number, number, number
function Settings.Color(hex)
    if not colors then
        return E.Theme.Color(hex)
    end
    local color = colors[hex]
    if not color then
        color = { E.Theme.Color(hex) }
        colors[hex] = color
    end
    return color[1], color[2], color[3], color[4]
end

--- Runs fn(...) as one pass, reading each option once; passes inside it join it.
---@param fn function
---@return any, any
function Settings.Pass(fn, ...)
    if cache then
        return fn(...)
    end
    cache, colors = {}, {}
    local ok, a, b = pcall(fn, ...)
    cache, colors = nil, nil
    if not ok then
        error(a, 0)
    end
    return a, b
end

--- Empties the cache of the pass running (an option changed).
function Settings.Forget()
    if cache then
        cache, colors = {}, {}
    end
end
