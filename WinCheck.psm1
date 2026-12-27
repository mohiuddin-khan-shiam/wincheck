#requires -Version 5.1
Set-StrictMode -Version Latest

$moduleRoot = $PSScriptRoot
$privatePath = Join-Path -Path $moduleRoot -ChildPath 'Private'
$publicPath = Join-Path -Path $moduleRoot -ChildPath 'Public'

if (Test-Path -LiteralPath $privatePath) {
    $privateFiles = @(Get-ChildItem -LiteralPath $privatePath -Filter '*.ps1' -File | Sort-Object -Property Name)
    foreach ($file in $privateFiles) {
        . $file.FullName
    }
}

$publicFunctions = @()
if (Test-Path -LiteralPath $publicPath) {
    $publicFiles = @(Get-ChildItem -LiteralPath $publicPath -Filter '*.ps1' -File | Sort-Object -Property Name)
    foreach ($file in $publicFiles) {
        . $file.FullName
    }
    $publicFunctions = @(
        'Invoke-WinCheck',
        'Test-WinCheckPath',
        'Test-WinCheckTools',
        'Get-WinCheckListeningPorts',
        'Test-WinCheckServices',
        'Test-WinCheckExecutionPolicy',
        'Test-WinCheckDiskSpace',
        'Find-WinCheckBrokenLinks',
        'Format-WinCheckReport',
        'ConvertTo-WinCheckMarkdown'
    )
}

Export-ModuleMember -Function $publicFunctions
