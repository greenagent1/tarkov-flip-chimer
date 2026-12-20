[CmdletBinding()]
param([Parameter(Mandatory)][string]$Query,
      [ValidateSet('pvp','pve','pvps')][string]$Game = 'pvp', [string]$Config)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/../../../Check-TarkovPrices.ps1" -LibraryOnly
$WarningPreference = 'SilentlyContinue'
$general = @{}
if ($Config) { $general = (Read-IniFile (Get-Item -LiteralPath $Config).FullName).General }
$paid = @()
$paidStatus = 'disabled'
if ($general.apiKey -and $general.apiKey -ne 'YOUR_API_KEY_HERE') {
    $paid = Get-TarkovItemsAll $general.apiKey $Game
    $paidStatus = if ($paid) { 'ok' } else { 'unavailable' }
}
$feeds = switch ($Game) { pve { 'pve' } pvps { 'season'; 'pvps' } default { 'regular' } }
if ($general.tarkovDevMode -match '^[a-z0-9_-]+$') { $feeds = $general.tarkovDevMode }
$free = $null
$ru = $null
if ($paidStatus -eq 'disabled' -or $general.paidOnly -notin 'yes','true','1','on') {
    foreach ($feed in $feeds) {
        $result = Get-TarkovItemsAllFree $feed
        if ($result -and $result -isnot [hashtable]) {
            $free = $result
            $ru = (Invoke-CachedJsonGet "https://json.tarkov.dev/$feed/items_ru").Data.data
            break
        }
    }
}
$byId = @{}
foreach ($item in $free) { $byId[$item.id] = $item }
$candidates = [Collections.Generic.List[object]]::new()
function Add-Candidate($Id, $Market, $Dev) {
    $local = if ($ru -and $Id) { $ru["$Id Name"] }
    $short = if ($ru -and $Id) { $ru["$Id ShortName"] }
    foreach ($term in $Id,$Market.name,$Market.shortName,$Dev.name,$Dev.shortName,$local,$short) {
        if ($term -and $term.IndexOf($Query, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
            $candidates.Add(@{ id=$Id; ru=$local; ruShort=$short; paid=$Market; free=$Dev; selected=(Merge-PriceSources $Market $Dev) })
            break
        }
    }
}
foreach ($item in $paid) {
    $dev = if ($item.bsgId) { $byId[$item.bsgId] }
    Add-Candidate $item.bsgId ($item | Select-Object name,shortName,price,updated,avg24hPrice,avg7daysPrice) $dev
    if ($dev) { $byId.Remove($item.bsgId) }
}
foreach ($item in $byId.Values) { Add-Candidate $item.id $null $item }
@{ game=$Game; fetchedUtc=[datetime]::UtcNow.ToString('o'); paidStatus=$paidStatus
   freeAvailable=[bool]$free; russianAvailable=[bool]$ru; matches=$candidates } | ConvertTo-Json -Depth 6
