<#
.SYNOPSIS
    Generates EternityUI_Bags' src\Generated\Writs.lua: every crafting writ, the item its quest
    asks for and the recipe that makes that item.
.DESCRIPTION
    No API gives a writ's quest or its item before the quest is accepted, and C_TradeSkillUI only
    answers for the open profession, so the writ tooltip reads this table first. It's built from
    the client's own DB2 tables, downloaded as CSV from wago.tools for one build:
      * ItemSparse: the writs ("Craftsman's Writ: Heavy Mithril Axe", "Craftsman's Writ - ...")
        and every item's name, to find the item each writ names.
      * SpellEffect (Effect 24, Create Item) and SkillLineAbility: the profession recipes that make
        an item, with their profession, the skill they turn orange at and turn grey at.
      * SpellName: a recipe's name, when the writ names the recipe rather than its item.
      * SpellReagents: each recipe's reagents and counts.
      * SkillLine (enUS and esES): the professions' names.
    A writ whose named item isn't found by its name (or its recipe's) is matched through
    $Overrides below, checked by hand; anything still unmatched is reported and left out.
    Run it again when the Forever build changes.
.EXAMPLE
    .\Modules\EternityUI_Bags\tools\Gen-Writs.ps1 -Build 1.60.1.71139
#>
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Build)
$ErrorActionPreference = 'Stop'

$out = Join-Path $PSScriptRoot '..\src\Generated\Writs.lua'
$CREATE_ITEM = '24'

# Writs whose name doesn't match their item's (nor its recipe's) name: writ ID -> item ID.
$Overrides = @{
    '264011' = '3391'  # Elixir of Ogre's Strength: the item is "Elixir of Ogre Strength"
    '264116' = '9224'  # Potion of Demonslaying: the item is "Potion of Demon Slaying"
    '264089' = '10498' # Gyromatic Micro-Adjuster: spelled "Micro-Adjustor"
}

function Get-Table([string]$name, [string[]]$columns, [string]$locale) {
    $url = "https://wago.tools/db2/$name/csv?build=$Build"
    if ($locale) { $url += "&locale=$locale" }
    Write-Host "  $name ($url)"
    $response = Invoke-WebRequest -Uri $url -UseBasicParsing -Headers @{ 'User-Agent' = 'Eternity-tools' }
    $text = [System.Text.Encoding]::UTF8.GetString($response.RawContentStream.ToArray())
    $rows = @($text | ConvertFrom-Csv)
    if ($rows.Count -eq 0) { throw "wago.tools has no rows of $name for build $Build." }
    foreach ($column in $columns) {
        if (-not ($rows[0].PSObject.Properties.Name -contains $column)) {
            throw "wago.tools doesn't know the layout of $name for build $Build (no column $column)."
        }
    }
    return $rows
}

function Get-Key([string]$name) { return $name.Trim().ToLowerInvariant() }

function Get-LuaString([string]$text) {
    return '"' + ($text -replace '\\', '\\' -replace '"', '\"') + '"'
}

Write-Host "Reading DB2 tables for $Build"
$items = Get-Table 'ItemSparse' @('ID', 'Display_lang')
$effects = Get-Table 'SpellEffect' @('SpellID', 'Effect', 'EffectItemType')
$abilities = Get-Table 'SkillLineAbility' @('Spell', 'SkillLine', 'TrivialSkillLineRankLow', 'TrivialSkillLineRankHigh')
$spellNames = Get-Table 'SpellName' @('ID', 'Name_lang')
$reagentRows = Get-Table 'SpellReagents' @('SpellID', 'Reagent_0', 'ReagentCount_0')
$skillsEN = Get-Table 'SkillLine' @('ID', 'DisplayName_lang')
$skillsES = Get-Table 'SkillLine' @('ID', 'DisplayName_lang') 'esES'

# Profession recipes: spell -> its SkillLineAbility row.
$ability = @{}
foreach ($row in $abilities) {
    if ($row.SkillLine -ne '0' -and -not $ability.ContainsKey($row.Spell)) { $ability[$row.Spell] = $row }
}
# Item -> the recipes that make it (spells with a Create Item effect and a profession).
$recipesOf = @{}
foreach ($row in $effects) {
    if ($row.Effect -eq $CREATE_ITEM -and $row.EffectItemType -ne '0' -and $ability.ContainsKey($row.SpellID)) {
        if (-not $recipesOf.ContainsKey($row.EffectItemType)) { $recipesOf[$row.EffectItemType] = New-Object System.Collections.Generic.List[string] }
        if (-not $recipesOf[$row.EffectItemType].Contains($row.SpellID)) { $recipesOf[$row.EffectItemType].Add($row.SpellID) }
    }
}
# Lowercased item name -> item IDs; recipe name -> the item it makes.
$byName = @{}
$writs = New-Object System.Collections.Generic.List[object]
foreach ($row in $items) {
    $key = Get-Key $row.Display_lang
    if (-not $byName.ContainsKey($key)) { $byName[$key] = New-Object System.Collections.Generic.List[string] }
    $byName[$key].Add($row.ID)
    if ($row.Display_lang -match "^Craftsman's Writ\s*[:\-]\s*(.+)$") {
        $writs.Add([pscustomobject]@{ ID = $row.ID; Name = $row.Display_lang; Target = $Matches[1] })
    }
}
$byRecipeName = @{}
$spellName = @{}
foreach ($row in $spellNames) { $spellName[$row.ID] = $row.Name_lang }
foreach ($item in $recipesOf.Keys) {
    foreach ($spell in $recipesOf[$item]) {
        $name = $spellName[$spell]
        if ($name) { $byRecipeName[(Get-Key $name)] = $item }
    }
}
$reagentsOf = @{}
foreach ($row in $reagentRows) { $reagentsOf[$row.SpellID] = $row }

# Each writ's item: an override, the item with that name (one a profession makes, when several
# share it), or the item of the recipe with that name.
$writItem = [ordered]@{}
$missing = New-Object System.Collections.Generic.List[string]
foreach ($writ in ($writs | Sort-Object { [int]$_.ID })) {
    $item = $Overrides[$writ.ID]
    if (-not $item) {
        $candidates = $byName[(Get-Key $writ.Target)]
        if ($candidates) {
            $item = ($candidates | Where-Object { $recipesOf.ContainsKey($_) } | Select-Object -First 1)
            if (-not $item) { $item = $candidates[0] }
        }
    }
    if (-not $item) { $item = $byRecipeName[(Get-Key $writ.Target)] }
    if ($item) { $writItem[$writ.ID] = $item } else { $missing.Add("$($writ.ID) $($writ.Name)") }
}

# The recipes those items need, and their professions.
$recipes = [ordered]@{}
$professions = @{}
foreach ($item in ($writItem.Values | Sort-Object { [int]$_ } -Unique)) {
    if (-not $recipesOf.ContainsKey($item)) { continue }
    foreach ($spell in $recipesOf[$item]) {
        $row = $ability[$spell]
        $professions[$row.SkillLine] = $true
        $parts = New-Object System.Collections.Generic.List[string]
        $reagents = $reagentsOf[$spell]
        if ($reagents) {
            for ($i = 0; $i -lt 8; $i++) {
                $id = $reagents."Reagent_$i"
                $count = $reagents."ReagentCount_$i"
                if ($id -and $id -ne '0' -and $count -and $count -ne '0') { $parts.Add("$id, $count") }
            }
        }
        $recipes[$spell] = @(
            "item = $item", "skill = $($row.SkillLine)", "orange = $($row.TrivialSkillLineRankLow)",
            "grey = $($row.TrivialSkillLineRankHigh)", "reagents = { $($parts -join ', ') }"
        )
    }
}

$names = @{}
foreach ($row in $skillsEN) { if ($professions.ContainsKey($row.ID)) { $names[$row.ID] = @{ enUS = $row.DisplayName_lang } } }
foreach ($row in $skillsES) { if ($names.ContainsKey($row.ID)) { $names[$row.ID].esES = $row.DisplayName_lang } }

$lines = New-Object System.Collections.Generic.List[string]
$lines.Add("-- GENERATED by tools/Gen-Writs.ps1 from the client's DB2 tables (wago.tools, build $Build). Do not edit by hand.")
$lines.Add('-- writs: writ itemID -> the itemID its quest asks for. recipes: the profession recipes (spell IDs) that make')
$lines.Add('-- those items: item, profession (skill line), the skill it turns orange (learnable) and grey at, and its')
$lines.Add('-- reagents as itemID, count pairs. professions: skill line -> names.')
$lines.Add('local _, ns = ...')
$lines.Add('')
$lines.Add('ns.WritData = {')
$lines.Add("    build = $(Get-LuaString $Build),")
$lines.Add('    writs = {')
foreach ($writ in $writItem.Keys) { $lines.Add("        [$writ] = $($writItem[$writ]),") }
$lines.Add('    },')
$lines.Add('    recipes = {')
foreach ($spell in $recipes.Keys) {
    # One line when it fits in StyLua's 120 columns, else one field per line, as StyLua writes it.
    $line = "        [$spell] = { $($recipes[$spell] -join ', ') },"
    if ($line.Length -le 120) {
        $lines.Add($line)
    } else {
        $lines.Add("        [$spell] = {")
        foreach ($field in $recipes[$spell]) { $lines.Add("            $field,") }
        $lines.Add('        },')
    }
}
$lines.Add('    },')
$lines.Add('    professions = {')
foreach ($id in ($names.Keys | Sort-Object { [int]$_ })) {
    $lines.Add("        [$id] = { enUS = $(Get-LuaString $names[$id].enUS), esES = $(Get-LuaString $names[$id].esES) },")
}
$lines.Add('    },')
$lines.Add('}')

$utf8 = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText((Resolve-Path (Split-Path $out)).Path + '\Writs.lua', ($lines -join "`r`n") + "`r`n", $utf8)
Write-Host "$($writItem.Count) writs, $($recipes.Count) recipes, $($names.Count) professions -> $out"
if ($missing.Count -gt 0) {
    Write-Warning "Writs left out (no item found; add them to `$Overrides):"
    $missing | ForEach-Object { Write-Warning "  $_" }
}
