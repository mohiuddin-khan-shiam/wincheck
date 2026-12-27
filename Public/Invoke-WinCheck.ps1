function Invoke-WinCheck {
    <#
    .SYNOPSIS
        Runs a comprehensive read-only Windows workstation and developer-environment health audit.
    .DESCRIPTION
        Orchestrates PATH auditing, developer tool verification, listening TCP port discovery,
        Windows service checks, execution policy auditing, disk space threshold checks,
        and optional broken symlink/junction detection. Outputs structured objects, JSON,
        or Markdown. Never mutates machine state, registry, files, or execution policy.
    .PARAMETER Format
        Output format: Object (default), Json, or Markdown.
    .PARAMETER Include
        Specific check suites to run: Path, Tools, Ports, Services, ExecutionPolicy, DiskSpace, BrokenLinks.
    .PARAMETER Exclude
        Check suites to skip.
    .PARAMETER PathValue
        Optional custom PATH string to audit instead of $env:PATH.
    .PARAMETER Tools
        Optional custom tool definitions passed to Test-WinCheckTools.
    .PARAMETER ServiceNames
        Optional service names passed to Test-WinCheckServices.
    .PARAMETER SearchPaths
        Optional directories to scan for broken symlinks/junctions.
    .PARAMETER RecurseLinks
        Recursively scan SearchPaths for broken links.
    .PARAMETER LinkMaxDepth
        Max recursion depth for broken link scan (default: 4).
    .PARAMETER WarnPercentFree
        Disk space warning threshold in percent (default: 20).
    .PARAMETER FailPercentFree
        Disk space critical threshold in percent (default: 10).
    .PARAMETER WarnGBFree
        Disk space warning threshold in GiB (default: 15).
    .PARAMETER FailGBFree
        Disk space critical threshold in GiB (default: 5).
    .PARAMETER SkipAclCheck
        Skips broad-writable ACL inspection in the PATH audit.
    .PARAMETER SkipToolVersion
        Skips invoking tool version commands.
    .PARAMETER IncludeProcessName
        Resolves process names for listening TCP ports.
    .EXAMPLE
        Invoke-WinCheck
    .EXAMPLE
        Invoke-WinCheck -Format Markdown
    .EXAMPLE
        Invoke-WinCheck -Include Path,Tools,DiskSpace -Format Json
    #>
    [CmdletBinding()]
    param(
        [Parameter()]
        [ValidateSet('Object', 'Json', 'Markdown')]
        [string]$Format = 'Object',

        [Parameter()]
        [ValidateSet('Path', 'Tools', 'Ports', 'Services', 'ExecutionPolicy', 'DiskSpace', 'BrokenLinks')]
        [string[]]$Include,

        [Parameter()]
        [ValidateSet('Path', 'Tools', 'Ports', 'Services', 'ExecutionPolicy', 'DiskSpace', 'BrokenLinks')]
        [string[]]$Exclude,

        [Parameter()]
        [string]$PathValue,

        [Parameter()]
        [object[]]$Tools,

        [Parameter()]
        [string[]]$ServiceNames,

        [Parameter()]
        [string[]]$SearchPaths,

        [Parameter()]
        [switch]$RecurseLinks,

        [Parameter()]
        [ValidateRange(0, 64)]
        [int]$LinkMaxDepth = 4,

        [Parameter()]
        [ValidateRange(0, 100)]
        [double]$WarnPercentFree = 20,

        [Parameter()]
        [ValidateRange(0, 100)]
        [double]$FailPercentFree = 10,

        [Parameter()]
        [ValidateRange(0, 1000000)]
        [double]$WarnGBFree = 15,

        [Parameter()]
        [ValidateRange(0, 1000000)]
        [double]$FailGBFree = 5,

        [Parameter()]
        [switch]$SkipAclCheck,

        [Parameter()]
        [switch]$SkipToolVersion,

        [Parameter()]
        [switch]$IncludeProcessName
    )

    $defaultSuites = @('Path', 'Tools', 'Ports', 'Services', 'ExecutionPolicy', 'DiskSpace')
    if ($SearchPaths -and $SearchPaths.Count -gt 0) {
        $defaultSuites += 'BrokenLinks'
    }

    $selected = if ($Include -and $Include.Count -gt 0) { @($Include) } else { @($defaultSuites) }
    if ($Exclude -and $Exclude.Count -gt 0) {
        $selected = @($selected | Where-Object { $Exclude -notcontains $_ })
    }

    $allResults = New-Object System.Collections.Generic.List[object]

    foreach ($suite in $selected) {
        switch ($suite) {
            'Path' {
                $params = @{}
                if ($PSBoundParameters.ContainsKey('PathValue')) {
                    $params['PathValue'] = $PathValue
                }
                if ($SkipAclCheck) {
                    $params['SkipAclCheck'] = $true
                }
                foreach ($r in @(Test-WinCheckPath @params)) {
                    $allResults.Add($r)
                }
            }
            'Tools' {
                $params = @{}
                if ($Tools -and $Tools.Count -gt 0) {
                    $params['Tools'] = $Tools
                }
                if ($SkipToolVersion) {
                    $params['SkipVersion'] = $true
                }
                foreach ($r in @(Test-WinCheckTools @params)) {
                    $allResults.Add($r)
                }
            }
            'Ports' {
                $params = @{}
                if ($IncludeProcessName) {
                    $params['IncludeProcessName'] = $true
                }
                foreach ($r in @(Get-WinCheckListeningPorts @params)) {
                    $allResults.Add($r)
                }
            }
            'Services' {
                $params = @{}
                if ($ServiceNames -and $ServiceNames.Count -gt 0) {
                    $params['ServiceNames'] = $ServiceNames
                }
                foreach ($r in @(Test-WinCheckServices @params)) {
                    $allResults.Add($r)
                }
            }
            'ExecutionPolicy' {
                foreach ($r in @(Test-WinCheckExecutionPolicy)) {
                    $allResults.Add($r)
                }
            }
            'DiskSpace' {
                $diskParams = @{
                    WarnPercentFree = $WarnPercentFree
                    FailPercentFree = $FailPercentFree
                    WarnGBFree      = $WarnGBFree
                    FailGBFree      = $FailGBFree
                }
                foreach ($r in @(Test-WinCheckDiskSpace @diskParams)) {
                    $allResults.Add($r)
                }
            }
            'BrokenLinks' {
                if ($SearchPaths -and $SearchPaths.Count -gt 0) {
                    $linkParams = @{
                        SearchPaths = $SearchPaths
                        MaxDepth    = $LinkMaxDepth
                    }
                    if ($RecurseLinks) {
                        $linkParams['Recurse'] = $true
                    }
                    foreach ($r in @(Find-WinCheckBrokenLinks @linkParams)) {
                        $allResults.Add($r)
                    }
                }
                else {
                    $allResults.Add((New-WinCheckResult -Check 'BrokenLinkScan' -Category 'Filesystem' -Target 'None' -Status 'Skip' -Message 'No -SearchPaths provided for BrokenLinks suite.' -Details @{}))
                }
            }
        }
    }

    $resultArray = $allResults.ToArray()
    $report = [PSCustomObject]@{
        SchemaVersion = '1.0'
        Tool          = 'WinCheck'
        ToolVersion   = '0.1.0'
        ReadOnly      = $true
        Host          = Get-WinCheckHostInfo
        Summary       = Get-WinCheckSummary -Results $resultArray
        Results       = $resultArray
    }

    return (Format-WinCheckReport -Report $report -Format $Format)
}
