-- EternityUI_Threat texts (enUS and esES). The options' texts live in options.json.

---The module's private table.
---@class EternityUIThreatNamespace
---@field OptionsSchema table schema generated from options.json (src/Generated/Options.lua)
---@field L table<string, string>
---@field Threat table reads the player's threat on a unit (Threat.lua)
---@field Marker table the threat widget drawn on a nameplate or the target display (Marker.lua)
---@field Plates table one marker per enemy nameplate, on Blizzard's or Plater's (Plates.lua)
---@field Preview table the options' example of nameplates and the target (Preview.lua)
---@field Module table

---@type string, EternityUIThreatNamespace
local _, ns = ...

ns.L = EternityUI.NewLocale({
    MOVER = "Threat: on your target",
    TAB_PREVIEW = "Preview",
    PREVIEW_HINT = "How your options look: sample enemies on Blizzard's and Plater's nameplates and a sample target frame.",
    PREVIEW_BLIZZARD = "Blizzard's nameplates",
    PREVIEW_PLATER = "Plater's nameplates",
    PREVIEW_PLATER_COLORS = "Plater colors the bar by threat",
    PREVIEW_TARGET = "Target",
    PREVIEW_FREE = "Placed with /etmove",
    PREVIEW_OFF = "Off",
    PREVIEW_TANK = "Example as a tank",
    PREVIEW_OTHER = "Example as damage or healer",
    MOB_1 = "Bandit",
    MOB_2 = "Ogre",
    MOB_3 = "Wolf",
}, {
    MOVER = "Amenaza: sobre tu objetivo",
    TAB_PREVIEW = "Vista previa",
    PREVIEW_HINT = "Cómo quedan tus opciones: enemigos de ejemplo en placas de Blizzard y de Plater y un marco de objetivo de ejemplo.",
    PREVIEW_BLIZZARD = "Placas de Blizzard",
    PREVIEW_PLATER = "Placas de Plater",
    PREVIEW_PLATER_COLORS = "Plater colorea la barra por amenaza",
    PREVIEW_TARGET = "Objetivo",
    PREVIEW_FREE = "Colocado con /etmove",
    PREVIEW_OFF = "Apagado",
    PREVIEW_TANK = "Ejemplo como tanque",
    PREVIEW_OTHER = "Ejemplo como daño o sanador",
    MOB_1 = "Bandido",
    MOB_2 = "Ogro",
    MOB_3 = "Lobo",
})
