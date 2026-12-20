[CmdletBinding()]
param([Parameter(Mandatory)][string]$Path, [switch]$Public)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/../../../Check-TarkovPrices.ps1" -LibraryOnly
$Path = (Get-Item -LiteralPath $Path).FullName
$ini = Read-IniFile $Path
$issues = [Collections.Generic.List[string]]::new()
$seen = @{}
$keys = @{}
$section = ''
$n = 0
$allowed = @{
    General = 'apiKey checkIntervalSecs soundFile volume windowHeight windowHeightOffset debug debugFile paidOnly gameMode tarkovDevMode adaptivePrices historyPoints historyMinObs historyMaxDays splitTriggers alertWrapAfter'
    Logging = 'enabled path maxEntries maxSizeKB'
    Item = 'query label used bsgId avgSource alert sound minPremiumPct target'
    Separator = 'color'
    Column = ''
}
foreach ($line in [IO.File]::ReadAllLines($Path)) {
    $n++
    $line = $line.Trim()
    if (!$line -or $line -match '^[;#]') { continue }
    if ($line -match '^\[(.+)\]$') {
        $section = $Matches[1].Trim()
        if ($seen[$section]) { $issues.Add("Line $n duplicate section") }
        if ($section -notmatch '^(General|Logging|Item\..+|Separator\..+|Column\.(Break|Loot))$') { $issues.Add("Line $n unknown section") }
        if ($section -eq 'Column.Loot' -and !$seen['Column.Break']) { $issues.Add("Line $n missing column break") }
        $seen[$section] = $true
        $keys = @{}
    } elseif ($section -and $line -match '^([^=]+)=') {
        $key = $Matches[1].Trim()
        if ($keys[$key]) { $issues.Add("Line $n duplicate key") }
        $keys[$key] = $true
        if ($key -notin ($allowed[$section.Split('.')[0]] -split ' ')) { $issues.Add("Line $n unknown key") }
        $value = $ini[$section][$key]
        if ($Public -and $key -eq 'apiKey' -and $line -notmatch '^apiKey\s*=\s*$') { $issues.Add("Line $n private credential field") }
        if (!$value) { continue }
        $pattern = switch -Regex ($key) {
            '^(volume)$' { '^(100|\d{1,2})$' }
            '^(checkIntervalSecs|historyPoints|historyMaxDays|historyMinObs)$' { '^[1-9]\d*$' }
            '^(windowHeight|maxSizeKB|maxEntries|alertWrapAfter|target)$' { '^\d+$' }
            '^windowHeightOffset$' { '^[+-]?\d+$' }
            '^(adaptivePrices|paidOnly|splitTriggers|sound|enabled|debug)$' { '^(yes|no|true|false|1|0|on|off)$' }
            '^used$' { '^(yes|no)$' }
            '^avgSource$' { '^(avg24h|avg7d|-?\d+\.\d+|[1-9]\d*)$' }
            '^minPremiumPct$' { '^\d+(\.\d+)?$' }
            '^bsgId$' { '^[a-f0-9]{24}$' }
            '^gameMode$' { '^(pvp|pve|pvps)$' }
            '^tarkovDevMode$' { '^[a-z0-9_-]+$' }
            '^color$' { '^(#[0-9a-f]{6}|' + ([enum]::GetNames([ConsoleColor]) -join '|') + ')$' }
        }
        if ($pattern -and $value -notmatch $pattern) { $issues.Add("Line $n invalid value") }
    } else { $issues.Add("Line $n invalid syntax") }
}
if (!$seen.General) { $issues.Add('Missing General') }
$items = @($ini.Keys | Where-Object { $_ -match '^Item\.' })
if (!$items.Count) { $issues.Add('Missing items') }
$labels = @{}
$rules = @{}
foreach ($name in $items) {
    $row = $ini[$name]
    if (!$row.query -or $row.alert -notmatch '^[BS]?([1-9]\d*|\d+(\.\d+)?%|p\d+(\.\d+)?)$') { $issues.Add("$name invalid query or alert") }
    if ($row.alert -match '^[BS]?p(.+)$') {
        $q = [double]$Matches[1]
        if ($q -le 0 -or $q -ge 100) { $issues.Add("$name invalid percentile") }
    }
    $label = if ($row.label) { $row.label } else { $name.Substring(5) }
    if ($labels[$label] -and $labels[$label] -ne $row.query) { $issues.Add("$name conflicting label") }
    $labels[$label] = $row.query
    $rule = "$($row.query)|$($row.used)|$($row.alert)"
    if ($rules[$rule]) { $issues.Add("$name duplicate rule") }
    $rules[$rule] = $true
}

$safe = [ordered]@{}
foreach ($name in $ini.Keys) {
    if ($name -match '^(Item|Separator|Column)\.') {
        $safe[$name] = @{}
        foreach ($key in $allowed[$name.Split('.')[0]] -split ' ') {
            if ($key -and $ini[$name].Contains($key)) { $safe[$name][$key] = $ini[$name][$key] }
        }
    }
}
[ordered]@{ valid = !$issues.Count; errors = $issues; sections = $safe } | ConvertTo-Json -Depth 5
