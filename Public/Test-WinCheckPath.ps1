function Test-WinCheckPath {
    <#
    .SYNOPSIS
        Audits PATH entries for missing directories, duplicates, quotes, and risky writable ACLs.
    .DESCRIPTION
        Performs strictly read-only analysis of $env:PATH (or a supplied -PathValue string).
        Flags empty entries, quoted entries, duplicate directories, non-existent paths,
        and (on Windows, unless -SkipAclCheck is specified) directories writable by broad groups.
    .PARAMETER PathValue
        Optional semicolon-delimited PATH string. Defaults to $env:PATH.
    .PARAMETER SkipAclCheck
        Skips read-only ACL inspection for broad write permissions.
    .EXAMPLE
        Test-WinCheckPath
    .EXAMPLE
        Test-WinCheckPath -PathValue 'C:\Windows\System32;C:\Missing;C:\Windows\System32' -SkipAclCheck
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject[]])]
    param(
        [Parameter()]
        [AllowEmptyString()]
        [string]$PathValue = $env:PATH,

        [Parameter()]
        [switch]$SkipAclCheck
    )

    $results = New-Object System.Collections.Generic.List[object]

    if ([string]::IsNullOrWhiteSpace($PathValue)) {
        $results.Add((New-WinCheckResult -Check 'PathAudit' -Category 'Environment' -Target 'PATH' -Status 'Fail' -Message 'PATH environment variable is empty.' -Details @{ EntryCount = 0 }))
        return $results.ToArray()
    }

    $separator = [System.IO.Path]::PathSeparator
    $rawEntries = @($PathValue.Split($separator))
    $seen = @{}
    $emptyCount = 0
    $duplicateCount = 0
    $missingCount = 0
    $quotedCount = 0
    $unexpandedCount = 0
    $riskyCount = 0
    $onWindows = Test-WinCheckIsWindows

    for ($i = 0; $i -lt $rawEntries.Count; $i++) {
        $raw = [string]$rawEntries[$i]
        $index = $i + 1

        if ([string]::IsNullOrWhiteSpace($raw)) {
            $emptyCount++
            $results.Add((New-WinCheckResult -Check 'PathEmptyEntry' -Category 'Environment' -Target ('PATH[{0}]' -f $index) -Status 'Warn' -Message 'PATH contains an empty entry (trailing or double separator).' -Details @{ Index = $index; RawEntry = $raw }))
            continue
        }

        $trimmed = $raw.Trim()
        if ($trimmed.StartsWith('"') -or $trimmed.EndsWith('"')) {
            $quotedCount++
            $results.Add((New-WinCheckResult -Check 'PathQuotedEntry' -Category 'Environment' -Target $trimmed -Status 'Warn' -Message 'PATH entry contains surrounding quotes, which can confuse some tools.' -Details @{ Index = $index; RawEntry = $raw }))
            $trimmed = $trimmed.Trim('"')
        }

        if ($trimmed -match '%[^%]+%') {
            $unexpandedCount++
            $results.Add((New-WinCheckResult -Check 'PathUnexpandedVar' -Category 'Environment' -Target $trimmed -Status 'Info' -Message 'PATH entry contains an unexpanded environment variable token.' -Details @{ Index = $index; RawEntry = $raw }))
        }

        $expanded = [System.Environment]::ExpandEnvironmentVariables($trimmed)
        $normalized = Resolve-WinCheckNormalizedPath -PathValue $trimmed

        if ($seen.ContainsKey($normalized)) {
            $duplicateCount++
            $results.Add((New-WinCheckResult -Check 'PathDuplicate' -Category 'Environment' -Target $expanded -Status 'Warn' -Message ('Duplicate PATH entry (first seen at position {0}).' -f $seen[$normalized]) -Details @{ Index = $index; FirstIndex = $seen[$normalized]; Normalized = $normalized }))
            continue
        }
        $seen[$normalized] = $index

        $exists = $false
        try {
            $exists = Test-Path -LiteralPath $expanded -PathType Container -ErrorAction Stop
        }
        catch {
            $exists = $false
        }

        if (-not $exists) {
            $missingCount++
            $results.Add((New-WinCheckResult -Check 'PathMissing' -Category 'Environment' -Target $expanded -Status 'Warn' -Message 'PATH directory does not exist or is not accessible.' -Details @{ Index = $index; RawEntry = $raw }))
            continue
        }

        if (-not $SkipAclCheck -and $onWindows) {
            $aclCheck = Test-WinCheckWritablePath -LiteralPath $expanded
            if ($aclCheck.Checked -and $aclCheck.IsRisky) {
                $riskyCount++
                $principalList = $aclCheck.Principals -join ', '
                $results.Add((New-WinCheckResult -Check 'PathWritableAcl' -Category 'Security' -Target $expanded -Status 'Warn' -Message ('PATH directory grants write access to broad principal(s): {0}.' -f $principalList) -Details @{ Index = $index; Principals = $aclCheck.Principals }))
            }
            elseif (-not $aclCheck.Checked -and $aclCheck.Error) {
                $results.Add((New-WinCheckResult -Check 'PathAclError' -Category 'Security' -Target $expanded -Status 'Info' -Message ('Unable to inspect ACL (read-only): {0}' -f $aclCheck.Error) -Details @{ Index = $index; Error = $aclCheck.Error }))
            }
        }
    }

    $summaryStatus = 'Pass'
    if ($missingCount -gt 0 -or $duplicateCount -gt 0 -or $emptyCount -gt 0 -or $quotedCount -gt 0 -or $riskyCount -gt 0) {
        $summaryStatus = 'Warn'
    }

    $summaryMessage = ('Audited {0} PATH entries: {1} missing, {2} duplicate, {3} empty, {4} quoted, {5} broad-writable.' -f $rawEntries.Count, $missingCount, $duplicateCount, $emptyCount, $quotedCount, $riskyCount)
    $results.Add((New-WinCheckResult -Check 'PathSummary' -Category 'Environment' -Target 'PATH' -Status $summaryStatus -Message $summaryMessage -Details @{
        EntryCount      = $rawEntries.Count
        UniqueCount     = $seen.Count
        MissingCount    = $missingCount
        DuplicateCount  = $duplicateCount
        EmptyCount      = $emptyCount
        QuotedCount     = $quotedCount
        UnexpandedCount = $unexpandedCount
        RiskyAclCount   = $riskyCount
    }))

    return $results.ToArray()
}
