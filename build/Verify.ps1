$ErrorActionPreference = 'Stop'
Set-Location "$PSScriptRoot/.."
Import-Module Pester -RequiredVersion 5.7.1
Import-Module PSScriptAnalyzer -RequiredVersion 1.24.0
$rules = @('PSAvoidUsingInvokeExpression','PSAvoidUsingConvertToSecureStringWithPlainText',
    'PSAvoidUsingPlainTextForPassword','PSAvoidGlobalVars','PSUseDeclaredVarsMoreThanAssignments',
    'PSAvoidAssignmentToAutomaticVariable','PSAvoidUsingComputerNameHardcoded')
$files = @(Get-Item Check-TarkovPrices.ps1) + @(Get-ChildItem skills,tests,build -Recurse -Filter *.ps1 -File)
foreach ($file in $files) {
    $errors = $null
    $null = [Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$null,[ref]$errors)
    if ($errors) { throw "$file $errors" }
    $issues = Invoke-ScriptAnalyzer -Path $file.FullName -IncludeRule $rules
    if ($issues) { $issues | Format-Table -Wrap; throw "Analyzer failed for $file" }
}
$config = New-PesterConfiguration
$config.TestRegistry.Enabled = $false
$config.Run.Path = './tests'
$config.Run.Throw = $true
Invoke-Pester -Configuration $config
