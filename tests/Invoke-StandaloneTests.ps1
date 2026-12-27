#requires -Version 5.1
<#
.SYNOPSIS
    Zero-dependency standalone test runner for WinCheck (PowerShell 5.1 and 7+).
.DESCRIPTION
    Executes real unit and integration assertions without requiring Pester.
    Exits 0 when all tests pass, 1 when any test fails.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:RepoRoot = Split-Path -Path $PSScriptRoot -Parent
$script:ManifestPath = Join-Path -Path $script:RepoRoot -ChildPath 'WinCheck.psd1'
$script:Passed = 0
$script:Failed = 0
$script:Failures = New-Object System.Collections.Generic.List[string]

function Invoke-TestCase {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [scriptblock]$Body
    )

    try {
        & $Body
        $script:Passed++
        Write-Output ('PASS: {0}' -f $Name)
    }
    catch {
        $script:Failed++
        $msg = ('FAIL: {0} -> {1}' -f $Name, $_.Exception.Message)
        $script:Failures.Add($msg)
        Write-Output $msg
    }
}

function Assert-True {
    param([bool]$Condition, [string]$Message = 'Expected condition to be true.')
    if (-not $Condition) { throw $Message }
}

function Assert-Equal {
    param($Expected, $Actual, [string]$Message = '')
    if ($Expected -ne $Actual) {
        $detail = if ($Message) { $Message + ' ' } else { '' }
        throw ('{0}Expected "{1}" but got "{2}".' -f $detail, $Expected, $Actual)
    }
}

function Assert-Contains {
    param($Collection, $Item, [string]$Message = '')
    if (@($Collection) -notcontains $Item) {
        $detail = if ($Message) { $Message + ' ' } else { '' }
        throw ('{0}Collection did not contain "{1}".' -f $detail, $Item)
    }
}

function Assert-Match {
    param([string]$Text, [string]$Pattern, [string]$Message = '')
    if ($Text -notmatch $Pattern) {
        $detail = if ($Message) { $Message + ' ' } else { '' }
        throw ('{0}Text did not match pattern "{1}".' -f $detail, $Pattern)
    }
}

Write-Output ('Running WinCheck standalone tests on PowerShell {0} ({1})' -f $PSVersionTable.PSVersion, $PSVersionTable.PSEdition)

Import-Module -Name $script:ManifestPath -Force

Invoke-TestCase -Name 'Manifest is valid and Desktop/Core compatible' -Body {
    $manifest = Test-ModuleManifest -Path $script:ManifestPath -ErrorAction Stop
    Assert-Equal -Expected 'WinCheck' -Actual $manifest.Name
    Assert-Equal -Expected ([version]'5.1') -Actual $manifest.PowerShellVersion
    Assert-Contains -Collection $manifest.CompatiblePSEditions -Item 'Desktop'
    Assert-Contains -Collection $manifest.CompatiblePSEditions -Item 'Core'
}

Invoke-TestCase -Name 'All expected public functions are exported' -Body {
    $expected = @(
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
    $exported = @((Get-Module -Name 'WinCheck').ExportedFunctions.Keys)
    foreach ($fn in $expected) {
        Assert-Contains -Collection $exported -Item $fn -Message ('Missing export ' + $fn)
    }
    Assert-Equal -Expected $expected.Count -Actual $exported.Count -Message 'Unexpected export count.'
}

Invoke-TestCase -Name 'Test-WinCheckPath flags empty PATH as Fail' -Body {
    $res = @(Test-WinCheckPath -PathValue '' -SkipAclCheck)
    Assert-True -Condition ($res.Count -eq 1) -Message 'Expected 1 result.'
    Assert-Equal -Expected 'Fail' -Actual $res[0].Status
}

Invoke-TestCase -Name 'Test-WinCheckPath detects missing, duplicate, empty, and quoted entries' -Body {
    $existing = [System.IO.Path]::GetTempPath().TrimEnd('\')
    $missing = Join-Path -Path $existing -ChildPath ('wincheck-missing-' + [guid]::NewGuid().ToString('N'))
    $pathStr = ('{0};"{0}";;{1};{0}\' -f $existing, $missing)
    $res = @(Test-WinCheckPath -PathValue $pathStr -SkipAclCheck)

    Assert-Equal -Expected 1 -Actual (@($res | Where-Object { $_.Check -eq 'PathEmptyEntry' }).Count) -Message 'Empty count.'
    Assert-Equal -Expected 1 -Actual (@($res | Where-Object { $_.Check -eq 'PathQuotedEntry' }).Count) -Message 'Quoted count.'
    Assert-Equal -Expected 2 -Actual (@($res | Where-Object { $_.Check -eq 'PathDuplicate' }).Count) -Message 'Duplicate count.'
    Assert-Equal -Expected 1 -Actual (@($res | Where-Object { $_.Check -eq 'PathMissing' }).Count) -Message 'Missing count.'

    $summary = $res | Where-Object { $_.Check -eq 'PathSummary' }
    Assert-Equal -Expected 'Warn' -Actual $summary.Status
}

Invoke-TestCase -Name 'Test-WinCheckPath passes for clean unique directory' -Body {
    $existing = [System.IO.Path]::GetTempPath().TrimEnd('\')
    $res = @(Test-WinCheckPath -PathValue $existing -SkipAclCheck)
    $summary = $res | Where-Object { $_.Check -eq 'PathSummary' }
    Assert-Equal -Expected 'Pass' -Actual $summary.Status
}

Invoke-TestCase -Name 'Test-WinCheckTools differentiates found, optional missing, and required missing' -Body {
    $tools = @(
        @{ Name = 'ps'; Command = 'powershell.exe'; VersionArgs = @('-NoProfile', '-Command', '$PSVersionTable.PSVersion.ToString()'); Required = $true; Category = 'Shell' }
        @{ Name = 'opt-miss'; Command = 'wincheck_missing_opt_xyz'; VersionArgs = @('--version'); Required = $false; Category = 'Test' }
        @{ Name = 'req-miss'; Command = 'wincheck_missing_req_xyz'; VersionArgs = @('--version'); Required = $true; Category = 'Test' }
    )
    $res = @(Test-WinCheckTools -Tools $tools -SkipVersion)
    Assert-Equal -Expected 'Pass' -Actual ($res | Where-Object { $_.Target -eq 'ps' }).Status
    Assert-Equal -Expected 'Info' -Actual ($res | Where-Object { $_.Target -eq 'opt-miss' }).Status
    Assert-Equal -Expected 'Fail' -Actual ($res | Where-Object { $_.Target -eq 'req-miss' }).Status
}

Invoke-TestCase -Name 'Test-WinCheckTools captures version string safely' -Body {
    $tools = @(
        @{ Name = 'git'; Command = 'git'; VersionArgs = @('--version'); Required = $true; Category = 'VCS' }
    )
    $res = @(Test-WinCheckTools -Tools $tools)
    Assert-Equal -Expected 'Pass' -Actual $res[0].Status
    Assert-Match -Text ([string]$res[0].Details.Version) -Pattern '^git version '
}

Invoke-TestCase -Name 'ConvertFrom-WinCheckNetstatLine parses IPv4/IPv6 LISTEN and ignores ESTABLISHED' -Body {
    $mod = Get-Module -Name 'WinCheck'
    $v4 = & $mod { ConvertFrom-WinCheckNetstatLine -Line '  TCP    127.0.0.1:8080         0.0.0.0:0              LISTENING       4321' }
    $v6 = & $mod { ConvertFrom-WinCheckNetstatLine -Line '  TCP    [::1]:3000             [::]:0                 LISTENING       9876' }
    $est = & $mod { ConvertFrom-WinCheckNetstatLine -Line '  TCP    127.0.0.1:5000         127.0.0.1:8080         ESTABLISHED     1111' }

    Assert-True -Condition ($null -ne $v4) -Message 'Expected IPv4 parse result.'
    Assert-Equal -Expected '127.0.0.1' -Actual $v4.LocalAddress
    Assert-Equal -Expected 8080 -Actual $v4.LocalPort
    Assert-Equal -Expected 4321 -Actual $v4.OwningProcess

    Assert-True -Condition ($null -ne $v6) -Message 'Expected IPv6 parse result.'
    Assert-Equal -Expected '::1' -Actual $v6.LocalAddress
    Assert-Equal -Expected 3000 -Actual $v6.LocalPort
    Assert-Equal -Expected 9876 -Actual $v6.OwningProcess

    Assert-True -Condition ($null -eq $est) -Message 'ESTABLISHED line should return null.'
}

Invoke-TestCase -Name 'Get-WinCheckListeningPorts returns structured results or graceful skip' -Body {
    $res = @(Get-WinCheckListeningPorts)
    Assert-True -Condition ($res.Count -gt 0) -Message 'Expected at least 1 port or summary/skip result.'
    Assert-True -Condition (@('Pass', 'Info', 'Skip') -contains $res[-1].Status) -Message 'Unexpected status.'
}

Invoke-TestCase -Name 'Test-WinCheckDiskSpace validates thresholds and returns fixed drives' -Body {
    $res = @(Test-WinCheckDiskSpace -WarnPercentFree 0 -FailPercentFree 0 -WarnGBFree 0 -FailGBFree 0)
    Assert-True -Condition ($res.Count -gt 0) -Message 'Expected at least 1 fixed drive.'
    Assert-Equal -Expected 'Pass' -Actual $res[0].Status

    $threw = $false
    try {
        $null = Test-WinCheckDiskSpace -WarnPercentFree 10 -FailPercentFree 25
    }
    catch {
        $threw = $true
    }
    Assert-True -Condition $threw -Message 'Expected threshold validation error.'
}

Invoke-TestCase -Name 'Test-WinCheckExecutionPolicy reads scopes safely' -Body {
    $res = @(Test-WinCheckExecutionPolicy)
    Assert-True -Condition ($res.Count -gt 0) -Message 'Expected execution policy results.'
    Assert-True -Condition (@($res | Where-Object { $_.Status -eq 'Fail' }).Count -eq 0) -Message 'Unexpected Fail status.'
}

Invoke-TestCase -Name 'Test-WinCheckServices checks known and missing services gracefully' -Body {
    $res = @(Test-WinCheckServices -ServiceNames @('EventLog', 'NonExistentWinCheckSvcXYZ'))
    Assert-Equal -Expected 2 -Actual $res.Count
    Assert-Equal -Expected 'Info' -Actual ($res | Where-Object { $_.Target -eq 'NonExistentWinCheckSvcXYZ' }).Status
}

Invoke-TestCase -Name 'Find-WinCheckBrokenLinks skips missing path and detects broken junction' -Body {
    $tempRoot = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('wincheck-links-' + [guid]::NewGuid().ToString('N'))
    $missingDir = Join-Path -Path $tempRoot -ChildPath 'does-not-exist'
    $skipRes = @(Find-WinCheckBrokenLinks -SearchPaths @($missingDir))
    Assert-Equal -Expected 'Skip' -Actual $skipRes[0].Status

    $targetDir = Join-Path -Path $tempRoot -ChildPath 'target'
    $linkPath = Join-Path -Path $tempRoot -ChildPath 'stale-junction'
    New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
    try {
        $prevEap = $ErrorActionPreference
        $mkExit = 1
        $mkOut = ''
        try {
            $ErrorActionPreference = 'Continue'
            $mkLines = & cmd.exe /c "mklink /J `"$linkPath`" `"$targetDir`"" 2>&1
            $mkExit = $LASTEXITCODE
            $mkOut = ($mkLines | ForEach-Object { [string]$_ }) -join ' '
        }
        finally {
            $ErrorActionPreference = $prevEap
        }

        if ($mkExit -eq 0 -and (Test-Path -LiteralPath $linkPath)) {
            Remove-Item -LiteralPath $targetDir -Force
            $scanRes = @(Find-WinCheckBrokenLinks -SearchPaths @($tempRoot))
            $broken = @($scanRes | Where-Object { $_.Check -eq 'BrokenLink' })
            Assert-Equal -Expected 1 -Actual $broken.Count -Message 'Expected 1 broken junction.'
            Assert-Equal -Expected 'Warn' -Actual $broken[0].Status
        }
        else {
            # Fallback clean directory verification if junctions are restricted by policy
            $cleanRes = @(Find-WinCheckBrokenLinks -SearchPaths @($tempRoot))
            $summary = $cleanRes | Where-Object { $_.Check -eq 'BrokenLinkSummary' }
            Assert-Equal -Expected 'Pass' -Actual $summary.Status
            Write-Output ('  (note: mklink /J unavailable in current environment: {0})' -f $mkOut.Trim())
        }
    }
    finally {
        if (Test-Path -LiteralPath $linkPath) {
            & cmd.exe /c "rmdir `"$linkPath`"" | Out-Null
        }
        if (Test-Path -LiteralPath $tempRoot) {
            Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Invoke-TestCase -Name 'Invoke-WinCheck outputs Object, valid JSON, and escaped Markdown' -Body {
    $existing = [System.IO.Path]::GetTempPath().TrimEnd('\')
    $obj = Invoke-WinCheck -Include Path, DiskSpace -PathValue $existing -SkipAclCheck -Format Object
    Assert-True -Condition ($obj.ReadOnly -eq $true) -Message 'ReadOnly must be true.'
    Assert-Equal -Expected '1.0' -Actual $obj.SchemaVersion
    Assert-True -Condition ($obj.Summary.Total -gt 0) -Message 'Expected results.'

    $json = Invoke-WinCheck -Include Path, DiskSpace -PathValue $existing -SkipAclCheck -Format Json
    $parsed = $json | ConvertFrom-Json
    Assert-Equal -Expected 'WinCheck' -Actual $parsed.Tool
    Assert-Equal -Expected $obj.Summary.Total -Actual $parsed.Summary.Total

    $md = Format-WinCheckReport -Report $obj -Format Markdown
    Assert-Match -Text $md -Pattern '^# WinCheck Health Report'
    Assert-Match -Text $md -Pattern '## Summary'
    Assert-Match -Text $md -Pattern '## Results'
}

Invoke-TestCase -Name 'Markdown escaping neutralizes pipe characters and newlines' -Body {
    $mod = Get-Module -Name 'WinCheck'
    $escaped = & $mod { ConvertTo-WinCheckEscapedMarkdown -Text "a|b`nc|d" }
    Assert-Equal -Expected 'a\|b c\|d' -Actual $escaped
}

Invoke-TestCase -Name 'Test-WinCheckWritablePath does not false-positive on System32 ReadAndExecute ACL' -Body {
    $sys32 = Join-Path -Path $env:SystemRoot -ChildPath 'System32'
    $mod = Get-Module -Name 'WinCheck'
    $aclRes = & $mod { param($p) Test-WinCheckWritablePath -LiteralPath $p } $sys32
    Assert-True -Condition ($aclRes.Checked -eq $true) -Message 'ACL check should succeed.'
    Assert-Equal -Expected $false -Actual $aclRes.IsRisky -Message 'System32 should not be flagged as broad-writable.'
}

Write-Output ''
Write-Output ('Summary: {0} passed, {1} failed' -f $script:Passed, $script:Failed)
if ($script:Failed -gt 0) {
    exit 1
}
exit 0
