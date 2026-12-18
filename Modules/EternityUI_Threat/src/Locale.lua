-- EternityUI_Threat texts (enUS and esES). The options' texts live in options.json.

---The module's private table.
---@class EternityUIThreatNamespace
---@field OptionsSchema table schema generated from options.json (src/Generated/Options.lua)
---@field L table<string, string>
---@field Threat table reads the player's threat on a unit (Threat.lua)
---@field Marker table the threat widget drawn on a nameplate or the target display (Marker.lua)
---@field Plates table one marker per enemy nameplate, on Blizzard's or Plater's (Plates.lua)
---@field Module table

---@type string, EternityUIThreatNamespace
local _, ns = ...

ns.L = EternityUI.NewLocale({
    MOVER = "Threat: on your target",
}, {
    MOVER = "Amenaza: sobre tu objetivo",
})
