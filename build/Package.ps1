[CmdletBinding()]
param([string]$VerifyZip)
$ErrorActionPreference = 'Stop'
Set-Location "$PSScriptRoot/.."
Add-Type -AssemblyName System.IO.Compression.FileSystem
$skill = 'skills/tarkov-flip-chimer'
$files = @(
    'Check-TarkovPrices.ps1','run.bat','chime.wav','tarkov-prices.ico','config.example.ini',
    'README.md','README.ru.md','CHANGELOG.md','LICENSE',
    'docs/configuration.md','docs/configuration.ru.md','docs/architecture.md','docs/images/icon.png','docs/images/pve.png','docs/images/pvp.png',
    'examples/config.pvp.adaptive.ini','examples/config.pve.crafting.ini','examples/config.pvps.early-raids.ini','examples/config.pvp.two-columns.ini',
    "$skill/SKILL.md","$skill/references/configuration.md","$skill/references/market-analysis.md",
    "$skill/references/trading-strategies.md","$skill/references/troubleshooting.md",
    "$skill/scripts/Get-Quotes.ps1","$skill/scripts/Measure-Deal.ps1","$skill/scripts/Measure-History.ps1",
    "$skill/scripts/Test-Config.ps1","$skill/scripts/Set-WatchRule.ps1"
)
foreach ($name in $files) {
    if (!(Test-Path -LiteralPath $name -PathType Leaf)) { throw "Missing $name" }
    if ($name.EndsWith('.ini')) {
        $check = & "./$skill/scripts/Test-Config.ps1" -Path $name -Public | ConvertFrom-Json
        if (!$check.valid) { throw "Unsafe or invalid $name" }
    }
    if ($name -notmatch '\.(ico|png|wav)$' -and
        (Select-String -LiteralPath $name -Pattern '(?i)[a-z]:\\(?:Users|work)\\|^\s*[;#]?\s*apiKey[ \t]*=[ \t]*\S+|github_pat_|ghp_[a-zA-Z0-9]+')) {
        throw "Private data pattern in $name"
    }
}
$version = (Select-String '^; version = (\d+\.\d+\.\d+)$' config.example.ini).Matches.Groups[1].Value
if (!$version) { throw 'Invalid version' }
if (!$VerifyZip) {
    $null = New-Item -ItemType Directory -Force dist
    $path = Join-Path $PWD "dist/tarkov-flip-chimer-v$version.zip"
    $zip = [IO.Compression.ZipFile]::Open($path,'Create')
    try {
        foreach ($name in $files) {
            $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,(Resolve-Path $name).Path,$name)
        }
    } finally { $zip.Dispose() }
} else { $path = (Resolve-Path -LiteralPath $VerifyZip).Path }
$zip = [IO.Compression.ZipFile]::OpenRead($path)
try {
    if ($zip.Entries.Count -ne $files.Count) { throw 'Unexpected file count' }
    foreach ($name in $files) {
        $entry = $zip.GetEntry($name)
        if (!$entry -or !$entry.Length) { throw "Missing or empty $name" }
        $stream = $entry.Open()
        try { $hash = (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash }
        finally { $stream.Dispose() }
        if ($hash -ne (Get-FileHash -LiteralPath $name -Algorithm SHA256).Hash) { throw "Content mismatch $name" }
    }
} finally { $zip.Dispose() }
$line = (Get-FileHash $path -Algorithm SHA256).Hash.ToLowerInvariant() + '  ' + (Split-Path $path -Leaf)
if (!$VerifyZip) { Set-Content "$path.sha256" $line -Encoding ascii }
elseif ((Get-Content "$path.sha256" -Raw).Trim() -cne $line) { throw 'Checksum mismatch' }
Write-Output "Verified $($files.Count) entries. $line"
