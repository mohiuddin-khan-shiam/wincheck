function New-WinCheckResult {
    <#
    .SYNOPSIS
        Creates a standardized diagnostic result object for WinCheck.
    .DESCRIPTION
        Builds a PSCustomObject with consistent fields used across all checks,
        summaries, and Object/JSON/Markdown formatters.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Check,

        [Parameter(Mandatory = $true)]
        [string]$Category,

        [Parameter(Mandatory = $true)]
        [string]$Target,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Pass', 'Warn', 'Fail', 'Info', 'Skip')]
        [string]$Status,

        [Parameter(Mandatory = $true)]
        [string]$Message,

        [Parameter()]
        [hashtable]$Details = @{}
    )

    $severity = switch ($Status) {
        'Pass' { 'Ok' }
        'Warn' { 'Warn' }
        'Fail' { 'Critical' }
        'Info' { 'Info' }
        'Skip' { 'Info' }
    }

    [PSCustomObject]@{
        Check        = $Check
        Category     = $Category
        Target       = $Target
        Status       = $Status
        Severity     = $severity
        Message      = $Message
        Details      = [PSCustomObject]$Details
        TimestampUtc = [DateTime]::UtcNow.ToString('o')
    }
}

function Get-WinCheckSummary {
    <#
    .SYNOPSIS
        Computes summary counts, overall status, and exit code from check results.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Results
    )

    $items = @($Results)
    $passCount = @($items | Where-Object { $_.Status -eq 'Pass' }).Count
    $warnCount = @($items | Where-Object { $_.Status -eq 'Warn' }).Count
    $failCount = @($items | Where-Object { $_.Status -eq 'Fail' }).Count
    $infoCount = @($items | Where-Object { $_.Status -eq 'Info' }).Count
    $skipCount = @($items | Where-Object { $_.Status -eq 'Skip' }).Count

    $overall = 'Healthy'
    $exitCode = 0
    if ($failCount -gt 0) {
        $overall = 'Critical'
        $exitCode = 2
    }
    elseif ($warnCount -gt 0) {
        $overall = 'Warning'
        $exitCode = 1
    }

    [PSCustomObject]@{
        Total         = $items.Count
        Pass          = $passCount
        Warn          = $warnCount
        Fail          = $failCount
        Info          = $infoCount
        Skip          = $skipCount
        OverallStatus = $overall
        ExitCode      = $exitCode
    }
}

function Get-WinCheckHostInfo {
    <#
    .SYNOPSIS
        Returns read-only host and PowerShell runtime metadata.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param()

    $osDescription = [System.Environment]::OSVersion.VersionString
    $edition = 'Desktop'
    if ($PSVersionTable.ContainsKey('PSEdition') -and $PSVersionTable.PSEdition) {
        $edition = [string]$PSVersionTable.PSEdition
    }

    $isWindowsPlatform = $true
    if (Get-Variable -Name 'IsWindows' -ErrorAction SilentlyContinue) {
        $isWindowsPlatform = [bool]$IsWindows
    }

    [PSCustomObject]@{
        ComputerName = [System.Environment]::MachineName
        UserName     = [System.Environment]::UserName
        OSVersion    = $osDescription
        IsWindows    = $isWindowsPlatform
        PSEdition    = $edition
        PSVersion    = $PSVersionTable.PSVersion.ToString()
        GeneratedUtc = [DateTime]::UtcNow.ToString('o')
    }
}

function Resolve-WinCheckNormalizedPath {
    <#
    .SYNOPSIS
        Normalizes a path string for case-insensitive duplicate comparison.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$PathValue
    )

    if ([string]::IsNullOrWhiteSpace($PathValue)) {
        return ''
    }

    $trimmed = $PathValue.Trim()
    if ($trimmed.Length -ge 2 -and $trimmed.StartsWith('"') -and $trimmed.EndsWith('"')) {
        $trimmed = $trimmed.Substring(1, $trimmed.Length - 2).Trim()
    }

    $expanded = [System.Environment]::ExpandEnvironmentVariables($trimmed)
    $normalized = $expanded.Replace('/', '\')

    while ($normalized.Length -gt 3 -and $normalized.EndsWith('\')) {
        $normalized = $normalized.Substring(0, $normalized.Length - 1)
    }

    return $normalized.ToLowerInvariant()
}

function Test-WinCheckWritablePath {
    <#
    .SYNOPSIS
        Checks via read-only ACL inspection whether broad principals can write to a directory.
    .DESCRIPTION
        Never writes or creates files on disk. Inspects directory DACL rules for
        Allow entries granting Write/Modify/FullControl to broad groups.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$LiteralPath
    )

    $broadIdentities = @(
        'Everyone',
        'BUILTIN\Users',
        'NT AUTHORITY\Authenticated Users',
        'Authenticated Users',
        'NT AUTHORITY\INTERACTIVE',
        'S-1-1-0',
        'S-1-5-11',
        'S-1-5-32-545'
    )

    # Check write-specific bits only (NOT Modify/FullControl masks directly,
    # because those include ReadAndExecute bits and cause false positives).
    $writeBits = (
        [System.Security.AccessControl.FileSystemRights]::WriteData -bor
        [System.Security.AccessControl.FileSystemRights]::AppendData -bor
        [System.Security.AccessControl.FileSystemRights]::CreateFiles -bor
        [System.Security.AccessControl.FileSystemRights]::WriteExtendedAttributes -bor
        [System.Security.AccessControl.FileSystemRights]::WriteAttributes -bor
        [System.Security.AccessControl.FileSystemRights]::Delete -bor
        [System.Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor
        [System.Security.AccessControl.FileSystemRights]::ChangePermissions -bor
        [System.Security.AccessControl.FileSystemRights]::TakeOwnership
    )
    # Generic access masks (GENERIC_ALL = 0x10000000, GENERIC_WRITE = 0x40000000)
    $genericWriteMask = 0x50000000

    $findings = New-Object System.Collections.Generic.List[string]
    try {
        $acl = Get-Acl -LiteralPath $LiteralPath -ErrorAction Stop
        foreach ($rule in @($acl.Access)) {
            if ($rule.AccessControlType -ne [System.Security.AccessControl.AccessControlType]::Allow) {
                continue
            }

            $identity = [string]$rule.IdentityReference.Value
            $isBroad = $false
            foreach ($candidate in $broadIdentities) {
                if ($identity.Equals($candidate, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $isBroad = $true
                    break
                }
            }

            if (-not $isBroad) {
                continue
            }

            $rawMask = [int]$rule.FileSystemRights
            $hasSpecificWrite = (($rule.FileSystemRights -band $writeBits) -ne 0)
            $hasGenericWrite = (($rawMask -band $genericWriteMask) -ne 0)
            if ($hasSpecificWrite -or $hasGenericWrite) {
                $entry = ('{0} ({1})' -f $identity, $rule.FileSystemRights.ToString())
                if (-not $findings.Contains($entry)) {
                    [void]$findings.Add($entry)
                }
            }
        }

        return [PSCustomObject]@{
            Checked   = $true
            IsRisky   = ($findings.Count -gt 0)
            Principals = $findings.ToArray()
            Error     = $null
        }
    }
    catch {
        return [PSCustomObject]@{
            Checked    = $false
            IsRisky    = $false
            Principals = @()
            Error      = $_.Exception.Message
        }
    }
}

function Get-WinCheckDefaultTools {
    <#
    .SYNOPSIS
        Returns the default list of developer tools checked by Test-WinCheckTools.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param()

    return @(
        @{ Name = 'git';    Command = 'git';    VersionArgs = @('--version'); Required = $true;  Category = 'VCS' }
        @{ Name = 'node';   Command = 'node';   VersionArgs = @('--version'); Required = $false; Category = 'Runtime' }
        @{ Name = 'npm';    Command = 'npm';    VersionArgs = @('--version'); Required = $false; Category = 'PackageManager' }
        @{ Name = 'python'; Command = 'python'; VersionArgs = @('--version'); Required = $false; Category = 'Runtime' }
        @{ Name = 'uv';     Command = 'uv';     VersionArgs = @('--version'); Required = $false; Category = 'PackageManager' }
        @{ Name = 'pwsh';   Command = 'pwsh';   VersionArgs = @('--version'); Required = $false; Category = 'Shell' }
        @{ Name = 'gcc';    Command = 'gcc';    VersionArgs = @('--version'); Required = $false; Category = 'Compiler' }
        @{ Name = 'g++';    Command = 'g++';    VersionArgs = @('--version'); Required = $false; Category = 'Compiler' }
        @{ Name = 'cmake';  Command = 'cmake';  VersionArgs = @('--version'); Required = $false; Category = 'Build' }
        @{ Name = 'go';     Command = 'go';     VersionArgs = @('version');   Required = $false; Category = 'Runtime' }
        @{ Name = 'rustc';  Command = 'rustc';  VersionArgs = @('--version'); Required = $false; Category = 'Compiler' }
        @{ Name = 'dotnet'; Command = 'dotnet'; VersionArgs = @('--version'); Required = $false; Category = 'Runtime' }
        @{ Name = 'java';   Command = 'java';   VersionArgs = @('-version');  Required = $false; Category = 'Runtime' }
        @{ Name = 'docker'; Command = 'docker'; VersionArgs = @('--version'); Required = $false; Category = 'Container' }
    )
}

function ConvertFrom-WinCheckNetstatLine {
    <#
    .SYNOPSIS
        Parses a single TCP LISTENING line from netstat -ano -p TCP output.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Line
    )

    if ([string]::IsNullOrWhiteSpace($Line)) {
        return $null
    }

    $trimmed = $Line.Trim()
    $pattern = '^TCP\s+(\S+):(\d+)\s+(\S+):(\d+|\*)\s+LISTENING\s+(\d+)$'
    if ($trimmed -notmatch $pattern) {
        return $null
    }

    $localAddress = $Matches[1]
    if ($localAddress.StartsWith('[') -and $localAddress.EndsWith(']')) {
        $localAddress = $localAddress.Substring(1, $localAddress.Length - 2)
    }

    [PSCustomObject]@{
        LocalAddress  = $localAddress
        LocalPort     = [int]$Matches[2]
        RemoteAddress = $Matches[3]
        State         = 'Listen'
        OwningProcess = [int]$Matches[5]
        Source        = 'netstat'
    }
}

function ConvertTo-WinCheckEscapedMarkdown {
    <#
    .SYNOPSIS
        Escapes characters that break Markdown table cells.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Text
    )

    if ($null -eq $Text) {
        return ''
    }

    $clean = $Text -replace "\r\n|\r|\n", ' '
    $clean = $clean -replace '\|', '\|'
    return $clean
}

function Test-WinCheckIsWindows {
    <#
    .SYNOPSIS
        Returns true when executing on a Windows platform in PS 5.1 or PS 7+.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if (Get-Variable -Name 'IsWindows' -ErrorAction SilentlyContinue) {
        return [bool]$IsWindows
    }

    return ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
}
