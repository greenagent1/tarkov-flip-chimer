[CmdletBinding()]
param([Parameter(Mandatory)][string]$Path,
      [Parameter(Mandatory)][ValidatePattern('^[^\[\]\r\n]+$')][string]$Item,
      [Parameter(Mandatory)][ValidatePattern('^[BS]?(?:[1-9]\d*|\d+(?:\.\d+)?%|p\d+(?:\.\d+)?)$')][string]$Alert)
$ErrorActionPreference = 'Stop'
$file = Get-Item -LiteralPath $Path
if ($file.Extension -ne '.ini' -or $file.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Expected local INI file' }
$path = $file.FullName
$bytes = [IO.File]::ReadAllBytes($path)
$bom = $bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191
$encoding = [Text.UTF8Encoding]::new($bom,$true)
$text = [IO.File]::ReadAllText($path,$encoding)
$lines = $text.Split([char]10)
$inside = $false
$count = 0
for ($i = 0; $i -lt $lines.Length; $i++) {
    if ($lines[$i].Trim() -match '^\[(.+)\]$') { $inside = $Matches[1].Trim() -eq "Item.$Item" }
    if ($inside -and $lines[$i] -match '^(\s*alert\s*=\s*)[^;#\s]+(\s*(?:[;#].*)?\r?)$') {
        $lines[$i] = $Matches[1] + $Alert + $Matches[2]
        $count++
    }
}
if ($count -ne 1) { throw 'Expected exactly one matching alert' }
$id = [guid]::NewGuid().ToString('N')
$temp = "$path.$id.tmp"
$backup = "$path.bak.$id"
try {
    [IO.File]::WriteAllText($temp, ($lines -join [char]10), $encoding)
    $check = & "$PSScriptRoot/Test-Config.ps1" $temp | ConvertFrom-Json
    if (!$check.valid) { throw 'Invalid candidate. Original unchanged.' }
    if ([IO.File]::ReadAllText($path,$encoding) -cne $text) { throw 'File changed during edit' }
    [IO.File]::Replace($temp, $path, $backup)
    $check = & "$PSScriptRoot/Test-Config.ps1" $path | ConvertFrom-Json
    if (!$check.valid) { throw 'Validation failed after replacement. Recover from backup.' }
    @{valid=$true; backup=[IO.Path]::GetFileName($backup)} | ConvertTo-Json
} finally {
    if (Test-Path -LiteralPath $temp) { [IO.File]::Delete($temp) }
}
