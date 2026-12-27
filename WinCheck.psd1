@{
    RootModule           = 'WinCheck.psm1'
    ModuleVersion        = '0.1.0'
    GUID                 = '7f4d8e2c-9a3b-4c51-b862-1e0d9f6c4a75'
    Author               = 'S. M. Mohiuddin Khan Shiam'
    CompanyName          = 'Independent'
    Copyright            = '(c) 2026 S. M. Mohiuddin Khan Shiam. All rights reserved.'
    Description          = 'Read-only Windows workstation and developer-environment health doctor compatible with Windows PowerShell 5.1 and PowerShell 7+.'
    PowerShellVersion    = '5.1'
    CompatiblePSEditions = @('Desktop', 'Core')
    FunctionsToExport    = @(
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
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()
    PrivateData          = @{
        PSData = @{
            Tags         = @('Windows', 'Diagnostics', 'DevEnv', 'HealthCheck', 'Audit', 'ReadOnly', 'PowerShell')
            LicenseUri   = 'https://opensource.org/licenses/MIT'
            ReleaseNotes = 'Initial 0.1.0 release: read-only PATH, tool, TCP port, service, execution policy, disk space, and broken link checks with Object, JSON, and Markdown reporting.'
        }
    }
}
