#requires -Version 5.1
# Pester v5 compatible test suite for WinCheck.

BeforeAll {
    $script:RepoRoot = Split-Path -Path $PSScriptRoot -Parent
    $script:ManifestPath = Join-Path -Path $script:RepoRoot -ChildPath 'WinCheck.psd1'
    Import-Module -Name $script:ManifestPath -Force
}

Describe 'WinCheck module manifest and exports' {
    It 'loads a valid module manifest compatible with Desktop and Core' {
        $manifest = Test-ModuleManifest -Path $script:ManifestPath -ErrorAction Stop
        $manifest.Name | Should -Be 'WinCheck'
        $manifest.PowerShellVersion | Should -Be ([version]'5.1')
        $manifest.CompatiblePSEditions | Should -Contain 'Desktop'
        $manifest.CompatiblePSEditions | Should -Contain 'Core'
    }

    It 'exports the expected public functions' {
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
        $exported = (Get-Module -Name 'WinCheck').ExportedFunctions.Keys
        foreach ($name in $expected) {
            $exported | Should -Contain $name
        }
    }
}

Describe 'Test-WinCheckPath' {
    It 'flags empty PATH as Fail' {
        $res = @(Test-WinCheckPath -PathValue '' -SkipAclCheck)
        $res.Count | Should -BeGreaterThan 0
        $res[0].Status | Should -Be 'Fail'
    }

    It 'detects missing, duplicate, empty, and quoted PATH entries' {
        $existing = [System.IO.Path]::GetTempPath().TrimEnd('\')
        $missing = Join-Path -Path $existing -ChildPath ('wincheck-missing-' + [guid]::NewGuid().ToString('N'))
        $pathStr = ('{0};"{0}";;{1};{0}\' -f $existing, $missing)
        $res = @(Test-WinCheckPath -PathValue $pathStr -SkipAclCheck)

        @($res | Where-Object { $_.Check -eq 'PathEmptyEntry' }).Count | Should -Be 1
        @($res | Where-Object { $_.Check -eq 'PathQuotedEntry' }).Count | Should -Be 1
        @($res | Where-Object { $_.Check -eq 'PathDuplicate' }).Count | Should -Be 2
        @($res | Where-Object { $_.Check -eq 'PathMissing' }).Count | Should -Be 1

        $summary = $res | Where-Object { $_.Check -eq 'PathSummary' }
        $summary.Status | Should -Be 'Warn'
    }

    It 'passes for a clean unique existing directory when ACL check is skipped' {
        $existing = [System.IO.Path]::GetTempPath().TrimEnd('\')
        $res = @(Test-WinCheckPath -PathValue $existing -SkipAclCheck)
        $summary = $res | Where-Object { $_.Check -eq 'PathSummary' }
        $summary.Status | Should -Be 'Pass'
    }
}

Describe 'Test-WinCheckTools' {
    It 'reports a known tool as Pass and missing optional tool as Info' {
        $tools = @(
            @{ Name = 'powershell-cmd'; Command = 'powershell.exe'; VersionArgs = @('-Command', '$PSVersionTable.PSVersion.ToString()'); Required = $true; Category = 'Shell' }
            @{ Name = 'nonexistent-tool'; Command = 'definitely_missing_wincheck_tool_xyz'; VersionArgs = @('--version'); Required = $false; Category = 'Test' }
        )
        $res = @(Test-WinCheckTools -Tools $tools -SkipVersion)
        ($res | Where-Object { $_.Target -eq 'powershell-cmd' }).Status | Should -Be 'Pass'
        ($res | Where-Object { $_.Target -eq 'nonexistent-tool' }).Status | Should -Be 'Info'
    }

    It 'reports a missing required tool as Fail' {
        $tools = @(
            @{ Name = 'req-missing'; Command = 'definitely_missing_required_xyz'; VersionArgs = @('--version'); Required = $true; Category = 'Test' }
        )
        $res = @(Test-WinCheckTools -Tools $tools -SkipVersion)
        $res[0].Status | Should -Be 'Fail'
    }
}

Describe 'Private netstat parser' {
    It 'parses IPv4 and IPv6 LISTENING lines and ignores non-listening lines' {
        InModuleScope WinCheck {
            $v4 = ConvertFrom-WinCheckNetstatLine -Line '  TCP    127.0.0.1:8080         0.0.0.0:0              LISTENING       4321'
            $v4 | Should -Not -BeNullOrEmpty
            $v4.LocalAddress | Should -Be '127.0.0.1'
            $v4.LocalPort | Should -Be 8080
            $v4.OwningProcess | Should -Be 4321

            $v6 = ConvertFrom-WinCheckNetstatLine -Line '  TCP    [::1]:3000             [::]:0                 LISTENING       9876'
            $v6 | Should -Not -BeNullOrEmpty
            $v6.LocalAddress | Should -Be '::1'
            $v6.LocalPort | Should -Be 3000
            $v6.OwningProcess | Should -Be 9876

            $est = ConvertFrom-WinCheckNetstatLine -Line '  TCP    127.0.0.1:5000         127.0.0.1:8080         ESTABLISHED     1111'
            $est | Should -BeNullOrEmpty
        }
    }
}

Describe 'Test-WinCheckDiskSpace' {
    It 'returns structured disk space results for ready fixed drives' {
        $res = @(Test-WinCheckDiskSpace -WarnPercentFree 0 -FailPercentFree 0 -WarnGBFree 0 -FailGBFree 0)
        $res.Count | Should -BeGreaterThan 0
        $res[0].Category | Should -Be 'Storage'
        $res[0].Status | Should -Be 'Pass'
    }

    It 'throws when Fail thresholds exceed Warn thresholds' {
        { Test-WinCheckDiskSpace -WarnPercentFree 10 -FailPercentFree 20 } | Should -Throw
        { Test-WinCheckDiskSpace -WarnGBFree 5 -FailGBFree 10 } | Should -Throw
    }
}

Describe 'Test-WinCheckExecutionPolicy and Test-WinCheckServices' {
    It 'reads execution policy scopes without error' {
        $res = @(Test-WinCheckExecutionPolicy)
        $res.Count | Should -BeGreaterThan 0
        $res.Status | Should -Not -Contain 'Fail'
    }

    It 'queries Windows services without error' {
        $res = @(Test-WinCheckServices -ServiceNames @('EventLog', 'NonExistentWinCheckSvcXYZ'))
        $res.Count | Should -Be 2
    }
}

Describe 'Find-WinCheckBrokenLinks' {
    It 'skips missing search paths gracefully' {
        $missing = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('wincheck-nolinkdir-' + [guid]::NewGuid().ToString('N'))
        $res = @(Find-WinCheckBrokenLinks -SearchPaths @($missing))
        $res.Count | Should -Be 1
        $res[0].Status | Should -Be 'Skip'
    }

    It 'passes on a clean directory with no broken links' {
        $tempDir = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('wincheck-clean-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
        try {
            $res = @(Find-WinCheckBrokenLinks -SearchPaths @($tempDir) -Recurse)
            $summary = $res | Where-Object { $_.Check -eq 'BrokenLinkSummary' }
            $summary.Status | Should -Be 'Pass'
            $summary.Details.BrokenCount | Should -Be 0
        }
        finally {
            Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Invoke-WinCheck and report formatting' {
    It 'returns Object, valid Json, and Markdown reports' {
        $existing = [System.IO.Path]::GetTempPath().TrimEnd('\')
        $obj = Invoke-WinCheck -Include Path, DiskSpace -PathValue $existing -SkipAclCheck -Format Object
        $obj.ReadOnly | Should -Be $true
        $obj.SchemaVersion | Should -Be '1.0'
        $obj.Summary.Total | Should -BeGreaterThan 0

        $json = Invoke-WinCheck -Include Path, DiskSpace -PathValue $existing -SkipAclCheck -Format Json
        $parsed = $json | ConvertFrom-Json
        $parsed.Tool | Should -Be 'WinCheck'
        $parsed.Results.Count | Should -BeGreaterThan 0

        $md = Format-WinCheckReport -Report $obj -Format Markdown
        $md | Should -Match '^# WinCheck Health Report'
        $md | Should -Match '## Summary'
        $md | Should -Match '## Results'
    }
}
