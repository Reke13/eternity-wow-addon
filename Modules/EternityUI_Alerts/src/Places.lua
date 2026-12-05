-- Where a rule may show: anywhere, or only in some dungeons, raids and zones, and never in others.
-- Places are saved by ID, never by name, so a rule works in any language: an instance by the ID
-- GetInstanceInfo gives (its map), a zone by its uiMapID. A zone also covers the maps inside it
-- (a city's floors, a cave), because the player's map is matched with its parents outside
-- instances.

---@type string, EternityUIAlertsNamespace
local _, ns = ...

---@class EternityUIAlertsPlace
---@field kind string "instance" or "zone"
---@field id number instance ID or uiMapID
---@field name string the name when it was added, for when the client can't name it

---@class EternityUIAlertsPlaces
---@field last table? the last place read while the player's map was known
local Places = {}
ns.Places = Places

Places.KINDS = { instance = true, zone = true }

-- Forever's dungeons and raids by instance ID, roughly by level. The client names them in its own
-- language (GetRealZoneText); the English names are only for when it can't.
Places.DUNGEONS = {
    { 389, "Ragefire Chasm" },
    { 36, "The Deadmines" },
    { 43, "Wailing Caverns" },
    { 33, "Shadowfang Keep" },
    { 48, "Blackfathom Deeps" },
    { 34, "The Stockade" },
    { 90, "Gnomeregan" },
    { 47, "Razorfen Kraul" },
    { 189, "Scarlet Monastery" },
    { 129, "Razorfen Downs" },
    { 70, "Uldaman" },
    { 209, "Zul'Farrak" },
    { 349, "Maraudon" },
    { 109, "Sunken Temple" },
    { 230, "Blackrock Depths" },
    { 229, "Blackrock Spire" },
    { 429, "Dire Maul" },
    { 289, "Scholomance" },
    { 329, "Stratholme" },
}
Places.RAIDS = {
    { 409, "Molten Core" },
    { 249, "Onyxia's Lair" },
    { 469, "Blackwing Lair" },
    { 309, "Zul'Gurub" },
    { 509, "Ruins of Ahn'Qiraj" },
    { 531, "Temple of Ahn'Qiraj" },
    { 533, "Naxxramas" },
}

-- The world map's top, whose continents list the zones.
local AZEROTH = 947
-- A map's parents are few; this only stops a broken chain from looping.
local MAX_DEPTH = 12

local function plain(value)
    return value ~= nil and not (issecretvalue and issecretvalue(value))
end

local function mapInfo(id)
    if not (C_Map and C_Map.GetMapInfo) then
        return nil
    end
    local ok, info = pcall(C_Map.GetMapInfo, id)
    return ok and type(info) == "table" and info or nil
end

local function mapType(name)
    return Enum and Enum.UIMapType and Enum.UIMapType[name]
end

--- The name of a place in the client's language, or the one it was saved with.
---@param place EternityUIAlertsPlace
---@return string
function Places.Name(place)
    if place.kind == "instance" then
        local ok, name = pcall(GetRealZoneText, place.id)
        if ok and type(name) == "string" and plain(name) and name ~= "" then
            return name
        end
    else
        local info = mapInfo(place.id)
        if info and type(info.name) == "string" and plain(info.name) and info.name ~= "" then
            return info.name
        end
    end
    if type(place.name) == "string" and place.name ~= "" then
        return place.name
    end
    return "#" .. tostring(place.id)
end

--- Where the player is: the instance's ID inside one, the best map and its parents. While the map
--- can't be read (a loading screen) the last place known stands.
---@return table { instance = number?, map = number?, zone = number?, maps = table<number, true> }
function Places.Current()
    local here = { maps = {} }
    if IsInInstance() then
        local id = select(8, GetInstanceInfo())
        if plain(id) and type(id) == "number" then
            here.instance = id
        end
    end
    local map
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, id = pcall(C_Map.GetBestMapForUnit, "player")
        map = ok and plain(id) and type(id) == "number" and id or nil
    end
    if not map and not here.instance and Places.last then
        return Places.last
    end
    here.map = map
    local zoneType = mapType("Zone")
    -- Inside an instance only its own map counts: a dungeon's map hangs from the zone outside, and
    -- a rule for that zone shouldn't follow the player in.
    local depth = here.instance and MAX_DEPTH - 1 or 0
    while map and map > 0 and not here.maps[map] and depth < MAX_DEPTH do
        here.maps[map] = true
        local info = mapInfo(map)
        if not here.zone and info and zoneType and info.mapType == zoneType then
            here.zone = map
        end
        map = info and plain(info.parentMapID) and info.parentMapID or nil
        depth = depth + 1
    end
    here.zone = here.zone or here.map
    Places.last = here
    return here
end

--- The place to add for "where I am": the instance inside one, otherwise the zone.
---@param here table? from Current
---@return EternityUIAlertsPlace?
function Places.Here(here)
    here = here or Places.Current()
    local place
    if here.instance then
        place = { kind = "instance", id = here.instance }
    elseif here.zone then
        place = { kind = "zone", id = here.zone }
    else
        return nil
    end
    place.name = Places.Name(place)
    return place
end

--- Whether the player is in a place.
---@param place EternityUIAlertsPlace
---@param here table from Current
---@return boolean
function Places.Matches(place, here)
    if place.kind == "instance" then
        return here.instance == place.id
    end
    return here.maps[place.id] == true
end

local function anyMatch(list, here)
    for _, place in ipairs(list or {}) do
        if Places.Matches(place, here) then
            return true
        end
    end
    return false
end

--- Whether a rule's places let it show here: never in one of notIn; with where "only", only in
--- one of onlyIn (an empty list limits nothing).
---@param rule EternityUIAlertsRule
---@param here table? from Current; nil when unknown
---@return boolean
function Places.Allows(rule, here)
    local only = rule.where == "only" and rule.onlyIn and #rule.onlyIn > 0
    if not here then
        return not only
    end
    if anyMatch(rule.notIn, here) then
        return false
    end
    if only then
        return anyMatch(rule.onlyIn, here)
    end
    return true
end

--- Whether a list has a place.
---@param list EternityUIAlertsPlace[]
---@param place EternityUIAlertsPlace
---@return boolean
function Places.Has(list, place)
    for _, each in ipairs(list) do
        if each.kind == place.kind and each.id == place.id then
            return true
        end
    end
    return false
end

--- A saved list cleaned up: a new table of valid places, once each.
---@param list any
---@return EternityUIAlertsPlace[]
function Places.Clean(list)
    local clean = {}
    if type(list) ~= "table" then
        return clean
    end
    for _, place in ipairs(list) do
        local id = type(place) == "table" and tonumber(place.id)
        if id and Places.KINDS[place.kind] then
            local copy = { kind = place.kind, id = math.floor(id), name = tostring(place.name or "") }
            if not Places.Has(clean, copy) then
                clean[#clean + 1] = copy
            end
        end
    end
    return clean
end

--- The curated dungeons or raids as places, named by the client.
---@param list table Places.DUNGEONS or Places.RAIDS
---@return EternityUIAlertsPlace[]
function Places.Instances(list)
    local places = {}
    for i, entry in ipairs(list) do
        local place = { kind = "instance", id = entry[1], name = entry[2] }
        place.name = Places.Name(place)
        places[i] = place
    end
    return places
end

local function byName(a, b)
    return a.name < b.name
end

--- The continents with their zones, by name: { { name, zones = places } }. Empty if the client
--- can't list maps.
---@return table[]
function Places.Continents()
    local continents = {}
    if not (C_Map and C_Map.GetMapChildrenInfo) then
        return continents
    end
    local continentType, zoneType = mapType("Continent"), mapType("Zone")
    local ok, children = pcall(C_Map.GetMapChildrenInfo, AZEROTH, continentType)
    if not ok or type(children) ~= "table" then
        return continents
    end
    for _, continent in ipairs(children) do
        local okZones, zones = pcall(C_Map.GetMapChildrenInfo, continent.mapID, zoneType)
        local places = {}
        for _, zone in ipairs(okZones and type(zones) == "table" and zones or {}) do
            if plain(zone.name) and zone.name ~= "" then
                places[#places + 1] = { kind = "zone", id = zone.mapID, name = zone.name }
            end
        end
        if #places > 0 then
            table.sort(places, byName)
            continents[#continents + 1] = { name = continent.name, zones = places }
        end
    end
    table.sort(continents, byName)
    return continents
end
