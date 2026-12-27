function Find-WinCheckBrokenLinks {
    <#
    .SYNOPSIS
        Detects stale or broken symbolic links and junctions within given paths (read-only).
    .DESCRIPTION
        Scans specified directories for filesystem reparse points (SymbolicLink or Junction)
        whose target does not exist. Never removes, creates, or repairs links.
    .PARAMETER SearchPaths
        One or more directory paths to scan.
    .PARAMETER Recurse
        Recursively traverse subdirectories.
    .PARAMETER MaxDepth
        Maximum recursion depth when -Recurse is specified (default: 4).
    .EXAMPLE
        Find-WinCheckBrokenLinks -SearchPaths @('C:\Tools') -Recurse -MaxDepth 2
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject[]])]
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$SearchPaths,

        [Parameter()]
        [switch]$Recurse,

        [Parameter()]
        [ValidateRange(0, 64)]
        [int]$MaxDepth = 4
    )

    $results = New-Object System.Collections.Generic.List[object]

    foreach ($rawPath in @($SearchPaths)) {
        if ([string]::IsNullOrWhiteSpace($rawPath)) {
            continue
        }

        if (-not (Test-Path -LiteralPath $rawPath -PathType Container)) {
            $results.Add((New-WinCheckResult -Check 'BrokenLinkScan' -Category 'Filesystem' -Target $rawPath -Status 'Skip' -Message 'Search path does not exist or is not a directory.' -Details @{ SearchPath = $rawPath }))
            continue
        }

        $rootItem = Get-Item -LiteralPath $rawPath -Force -ErrorAction SilentlyContinue
        if ($null -eq $rootItem) {
            $results.Add((New-WinCheckResult -Check 'BrokenLinkScan' -Category 'Filesystem' -Target $rawPath -Status 'Skip' -Message 'Unable to read search path metadata.' -Details @{ SearchPath = $rawPath }))
            continue
        }

        $stack = New-Object System.Collections.Generic.Stack[PSCustomObject]
        $stack.Push([PSCustomObject]@{ Path = $rootItem.FullName; Depth = 0 })

        $linksFound = 0
        $brokenCount = 0

        while ($stack.Count -gt 0) {
            $current = $stack.Pop()
            $children = @()
            try {
                $children = @(Get-ChildItem -LiteralPath $current.Path -Force -ErrorAction Stop)
            }
            catch {
                continue
            }

            foreach ($item in $children) {
                $isReparse = (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
                if ($isReparse) {
                    $linkType = $null
                    if ($item.PSObject.Properties['LinkType'] -and $item.LinkType) {
                        $linkType = [string]$item.LinkType
                    }
                    else {
                        $linkType = 'ReparsePoint'
                    }

                    if ($linkType -ne 'SymbolicLink' -and $linkType -ne 'Junction' -and $linkType -ne 'ReparsePoint') {
                        continue
                    }

                    $linksFound++
                    $rawTarget = $null
                    if ($item.PSObject.Properties['Target'] -and $item.Target) {
                        if ($item.Target -is [System.Array]) {
                            $rawTarget = [string]($item.Target | Select-Object -First 1)
                        }
                        else {
                            $rawTarget = [string]$item.Target
                        }
                    }

                    $targetExists = $false
                    if (-not [string]::IsNullOrWhiteSpace($rawTarget)) {
                        $resolvedTarget = $rawTarget
                        if (-not [System.IO.Path]::IsPathRooted($resolvedTarget)) {
                            $parentDir = Split-Path -Path $item.FullName -Parent
                            if ($parentDir) {
                                $resolvedTarget = [System.IO.Path]::Combine($parentDir, $resolvedTarget)
                            }
                        }
                        $targetExists = Test-Path -LiteralPath $resolvedTarget
                    }

                    if (-not $targetExists) {
                        $brokenCount++
                        $targetDisplay = if ($rawTarget) { $rawTarget } else { '<unknown>' }
                        $results.Add((New-WinCheckResult -Check 'BrokenLink' -Category 'Filesystem' -Target $item.FullName -Status 'Warn' -Message ('Broken {0} pointing to missing target: {1}' -f $linkType, $targetDisplay) -Details @{
                            LinkPath   = $item.FullName
                            LinkType   = $linkType
                            TargetPath = $rawTarget
                            SearchPath = $rootItem.FullName
                        }))
                    }

                    continue
                }

                if ($Recurse -and $item.PSIsContainer -and $current.Depth -lt $MaxDepth) {
                    $stack.Push([PSCustomObject]@{ Path = $item.FullName; Depth = ($current.Depth + 1) })
                }
            }
        }

        $summaryStatus = if ($brokenCount -gt 0) { 'Warn' } else { 'Pass' }
        $summaryMsg = ('Scanned "{0}": found {1} link(s), {2} broken.' -f $rootItem.FullName, $linksFound, $brokenCount)
        $results.Add((New-WinCheckResult -Check 'BrokenLinkSummary' -Category 'Filesystem' -Target $rootItem.FullName -Status $summaryStatus -Message $summaryMsg -Details @{
            SearchPath  = $rootItem.FullName
            LinksFound  = $linksFound
            BrokenCount = $brokenCount
            Recurse     = [bool]$Recurse
            MaxDepth    = $MaxDepth
        }))
    }

    return $results.ToArray()
}
