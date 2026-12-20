[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Path,
    [Parameter(Mandatory)][string]$Label,
    [ValidateSet('pvp','pve','pvps')][string]$Game = 'pvp',
    [string[]]$Alerts = @('Bp10','Bp15'),
    [string]$Average = 'avg24h',
    [string]$Premium,
    [switch]$Adaptive,
    [switch]$Free,
    [switch]$PaidOnly,
    [switch]$IncludeLegacy,
    [ValidateRange(1,100000)][int]$Points = 60,
    [ValidateRange(1,3650)][int]$MaxDays = 7,
    [ValidateRange(1,100000)][int]$MinObs = 20,
    [ValidateRange(1,86400)][int]$GapSeconds = 180,
    [datetimeoffset]$Until = [datetimeoffset]::Now,
    [datetimeoffset]$Since = $Until.AddDays(-14)
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/../../../Check-TarkovPrices.ps1" -LibraryOnly
$script:histPoints = $Points
$script:histMaxDays = $MaxDays
$script:histMinObs = $MinObs
$script:adaptivePrices = $Adaptive.IsPresent
$Average = Resolve-AverageSource $Average $Free.IsPresent
$rules = [ordered]@{}
foreach ($rule in $Alerts) {
    if ($rule -notmatch '^([BS]?)([1-9]\d*|\d+(\.\d+)?%|p\d+(\.\d+)?)$') { throw 'Invalid alert' }
    $side = if ($Matches[1]) { $Matches[1] } else { 'B' }
    $rules[$rule] = [ordered]@{ side=$side; value=$Matches[2]; eligible=0; hits=0; entries=0
        activeSeconds=0; eligibleSeconds=0; lastTarget=$null; active=$false }
}
if (!(Test-Path -LiteralPath $Path -PathType Leaf)) { '{"status":"missing_history","count":0}'; return }
$series = [Collections.Generic.List[object]]::new()
$state = @{}
$bad = $gaps = $covered = $legacy = 0
$previous = $null
$lastFrame = $null
$modern = $PSVersionTable.PSVersion.Major -ge 7
if (!$modern) {
    Add-Type -AssemblyName System.Web.Extensions
    $parser = [System.Web.Script.Serialization.JavaScriptSerializer]::new()
}
foreach ($line in [IO.File]::ReadLines((Get-Item -LiteralPath $Path).FullName)) {
    try {
        if ($modern) { $frame = [System.Text.Json.JsonSerializer]::Deserialize($line, [PriceFrame], [System.Text.Json.JsonSerializerOptions]$null) }
        else { $frame = $parser.Deserialize($line, [PriceFrame]) }
        if (!$frame.gameMode -and !$IncludeLegacy) { $legacy++; continue }
        if ($frame.gameMode -and $frame.gameMode -ne $Game) { continue }
        $stamp = [datetimeoffset]::Parse($frame.time, [cultureinfo]::InvariantCulture)
        if ($stamp -gt $Until -or $stamp -lt $Since.AddDays(-$MaxDays)) { continue }
        if ($lastFrame -and $stamp -le $lastFrame) { $bad++; continue }
        $lastFrame = $stamp
    } catch { $bad++; $previous = $null; continue }
    $sample = $null
    foreach ($item in $frame.items) {
        if ($item.label -eq $Label -and $item.currentPrice -gt 0 -and !($PaidOnly -and $item.source -eq 'free')) {
            $sample = $item
            break
        }
    }
    if (!$sample) { $previous = $null; continue }
    $t = $stamp.UtcDateTime
    $price = [long]$sample.currentPrice
    if ($stamp -ge $Since) {
        $weight = 0
        if ($previous) {
            $elapsed = ($t - $previous.time).TotalSeconds
            if ($elapsed -le $GapSeconds) {
                $previous.seconds = $elapsed
                $covered += $elapsed
                $weight = $elapsed
            } else { $gaps++; $state.Clear() }
        } else { $state.Clear() }
        $anchor = Get-RefAvg $Average $sample.avg24h $sample.avg7d
        foreach ($key in $rules.Keys) {
            $r = $rules[$key]
            if ($r.active) { $r.activeSeconds += $weight }
            if ($r.lastTarget -gt 0) { $r.eligibleSeconds += $weight }
            $d = Get-AlertDecision $r.value $r.side $price $anchor $Label $Average $Premium $t
            $r.lastTarget = $d.Target
            if ($d.Target -gt 0) { $r.eligible++ }
            if ($d.Triggered) { $r.hits++ }
            if (Update-AlertState $state $key $d.Triggered) { $r.entries++ }
            $r.active = $d.Triggered
        }
        $previous = [pscustomobject]@{ time=$t; price=$price; seconds=0.0; source=$sample.source
            hour=$stamp.LocalDateTime.Hour; weekday=$stamp.LocalDateTime.DayOfWeek.ToString() }
        $series.Add($previous)
    }
    Add-PriceObservation $Label $price $sample.avg24h $sample.avg7d $t
}
if (!$series.Count) {
    @{status='no_samples';count=0;invalid=$bad;legacySkipped=$legacy} | ConvertTo-Json
    return
}
$sorted = @($series | Sort-Object price)
$n = $series.Count
$stats = $series | Measure-Object price -Minimum -Maximum -Average
$variance = $area = 0.0
foreach ($point in $series) {
    $variance += [math]::Pow($point.price - $stats.Average, 2)
    $area += $point.price * $point.seconds
}
$quantiles = [ordered]@{}
$timed = [ordered]@{}
foreach ($q in 5,10,25,50,75,90,95) {
    $k = ($n-1)*$q/100.0
    $i = [int][math]::Floor($k)
    $quantiles["p$q"] = $sorted[$i].price + ($sorted[[math]::Min($n-1,$i+1)].price - $sorted[$i].price)*($k-$i)
    if ($covered) {
        $sum = 0.0
        foreach ($point in $sorted) {
            $sum += $point.seconds
            if ($sum -ge $covered*$q/100) { $timed["p$q"] = $point.price; break }
        }
    }
}
function Get-Buckets($Field) {
    foreach ($group in ($series | Group-Object $Field)) {
        $days = @($group.Group | ForEach-Object { $_.time.ToLocalTime().Date } | Sort-Object -Unique)
        if ($group.Count -ge 10 -and $days.Count -ge 3) {
            @{bucket=$group.Name; count=$group.Count; days=$days.Count; mean=($group.Group | Measure-Object price -Average).Average}
        }
    }
}
$iqr = $quantiles.p75 - $quantiles.p25
$outliers = @($series | Where-Object { $_.price -lt $quantiles.p25-1.5*$iqr -or $_.price -gt $quantiles.p75+1.5*$iqr })
[ordered]@{
    status = if ($n -lt $MinObs) { 'small_sample' } else { 'ok' }
    game=$Game; label=$Label; count=$n; firstUtc=$series[0].time.ToString('o'); lastUtc=$previous.time.ToString('o')
    sources=@($series | Group-Object source | Select-Object Name,Count)
    invalid=$bad; legacySkipped=$legacy; gaps=$gaps; coveredSeconds=$covered
    min=$stats.Minimum; max=$stats.Maximum; mean=$stats.Average; percentiles=$quantiles
    timeMean=if ($covered) { $area/$covered }; timePercentiles=$timed
    stdDev=[math]::Sqrt($variance/$n); last=$previous.price; changePct=100*($previous.price/$series[0].price-1)
    iqrOutliers=$outliers.Count; hours=@(Get-Buckets hour); weekdays=@(Get-Buckets weekday); alerts=$rules
} | ConvertTo-Json -Depth 6
