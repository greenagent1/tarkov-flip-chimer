[CmdletBinding()]
param([Parameter(Mandatory)][decimal[]]$Costs,
      [Parameter(Mandatory)][ValidateRange(0,1e12)][decimal]$SalePrice,
      [ValidateRange(1,1000000)][int]$Units = 1,
      [ValidateRange(0,1e12)][decimal]$Fee,
      [ValidateRange(0,1e6)][decimal]$Hours)
$capital = [decimal]0
foreach ($cost in $Costs) {
    if ($cost -lt 0) { throw 'Negative cost' }
    $capital += $cost
}
$gross = $Units*$SalePrice - $capital
$result = [ordered]@{capital=$capital; gross=$gross; feeKnown=$PSBoundParameters.ContainsKey('Fee')}
if ($result.feeKnown) {
    $result.net = $gross - $Fee
    $result.breakEvenPerUnit = [math]::Ceiling(($capital+$Fee)/$Units)
    if ($capital) { $result.roiPct = 100*$result.net/$capital }
    if ($Hours) { $result.netPerHour = $result.net/$Hours }
}
$result | ConvertTo-Json
