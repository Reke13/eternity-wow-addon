-- EternityUI_Nameplates texts (enUS and esES). The options' texts live in options.json.

---The module's private table.
---@class EternityUINameplatesNamespace
---@field OptionsSchema table schema generated from options.json (src/Generated/Options.lua)
---@field L table<string, string>
---@field Threat table reads the player's threat on a unit (Threat.lua)
---@field Marker table the threat widget drawn on a nameplate or the target display (Marker.lua)
---@field Who table the name of an enemy's target on its nameplate (Who.lua)
---@field Plates table one marker per enemy nameplate, on Blizzard's or Plater's (Plates.lua)
---@field Probe table the /etthreat test log of the game's threat news (Probe.lua)
---@field Preview table the options' example of nameplates and the target (Preview.lua)
---@field Module table

---@type string, EternityUINameplatesNamespace
local _, ns = ...

ns.L = EternityUI.NewLocale({
    MOVER = "Nameplates: threat on your target",
    TAB_THREAT = "Threat",
    TAB_WHO = "Enemy's target",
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
    PREVIEW_ALLY = "Ally",
    PROBE_ON = "Threat log on: fight something you target. /etthreat again to stop.",
    PROBE_OFF = "Threat log off.",
    PROBE_FIRST = "Threat: %s (first)",
    PROBE_GAP = "Threat: %s +%.2f s",
    PROBE_SUMMARY = "Threat: %d updates from the game, every %.2f s on average (%.2f to %.2f s).",
    PROBE_NONE = "Threat: not enough updates from the game to measure.",
    PROBE_HIDDEN = "Threat: numbers hidden through the target: %s; through its nameplate: %s.",
    YES = "yes",
    NO = "no",
}, {
    MOVER = "Placas de nombre: amenaza de tu objetivo",
    TAB_THREAT = "Amenaza",
    TAB_WHO = "Objetivo del enemigo",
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
    PREVIEW_ALLY = "Aliado",
    PROBE_ON = "Registro de amenaza activo: pelea con algo que tengas de objetivo. /etamenaza otra vez para pararlo.",
    PROBE_OFF = "Registro de amenaza apagado.",
    PROBE_FIRST = "Amenaza: %s (primero)",
    PROBE_GAP = "Amenaza: %s +%.2f s",
    PROBE_SUMMARY = "Amenaza: %d avisos del juego, cada %.2f s de media (de %.2f a %.2f s).",
    PROBE_NONE = "Amenaza: no hay avisos suficientes del juego para medir.",
    PROBE_HIDDEN = "Amenaza: números ocultos por el objetivo: %s; por su placa: %s.",
    YES = "sí",
    NO = "no",
})
