function Get-WinCheckListeningPorts {
    <#
    .SYNOPSIS
        Inspects listening TCP ports using read-only OS networking queries.
    .DESCRIPTION
        Queries Get-NetTCPConnection -State Listen when available, falling back
        to netstat -ano -p TCP. Never opens sockets or modifies firewall rules.
    .PARAMETER Ports
        Optional list of TCP ports to filter results.
    .PARAMETER ExcludeLoopback
        Excludes 127.0.0.1 and ::1 bindings from the returned list.
    .PARAMETER IncludeProcessName
        Resolves owning process names via Get-Process (read-only).
    .EXAMPLE
        Get-WinCheckListeningPorts -IncludeProcessName
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject[]])]
    param(
        [Parameter()]
        [int[]]$Ports,

        [Parameter()]
        [switch]$ExcludeLoopback,

        [Parameter()]
        [switch]$IncludeProcessName
    )

    $results = New-Object System.Collections.Generic.List[object]
    $entries = New-Object System.Collections.Generic.List[object]
    $sourceUsed = $null

    if (Get-Command -Name 'Get-NetTCPConnection' -ErrorAction SilentlyContinue) {
        try {
            $conns = @(Get-NetTCPConnection -State Listen -ErrorAction Stop)
            $sourceUsed = 'Get-NetTCPConnection'
            foreach ($conn in $conns) {
                $entries.Add([PSCustomObject]@{
                    LocalAddress  = [string]$conn.LocalAddress
                    LocalPort     = [int]$conn.LocalPort
                    RemoteAddress = [string]$conn.RemoteAddress
                    State         = [string]$conn.State
                    OwningProcess = [int]$conn.OwningProcess
                    Source        = $sourceUsed
                })
            }
        }
        catch {
            $sourceUsed = $null
        }
    }

    if ($null -eq $sourceUsed -and (Get-Command -Name 'netstat' -ErrorAction SilentlyContinue)) {
        try {
            $rawLines = @(netstat -ano -p TCP 2>$null)
            $sourceUsed = 'netstat'
            foreach ($line in $rawLines) {
                $parsed = ConvertFrom-WinCheckNetstatLine -Line ([string]$line)
                if ($null -ne $parsed) {
                    $entries.Add($parsed)
                }
            }
        }
        catch {
            $sourceUsed = $null
        }
    }

    if ($null -eq $sourceUsed) {
        $results.Add((New-WinCheckResult -Check 'ListeningPorts' -Category 'Network' -Target 'TCP' -Status 'Skip' -Message 'Unable to query listening TCP ports (neither Get-NetTCPConnection nor netstat succeeded).' -Details @{ Source = $null }))
        return $results.ToArray()
    }

    $filtered = $entries.ToArray()
    if ($Ports -and $Ports.Count -gt 0) {
        $filtered = @($filtered | Where-Object { $Ports -contains $_.LocalPort })
    }
    if ($ExcludeLoopback) {
        $filtered = @($filtered | Where-Object { $_.LocalAddress -ne '127.0.0.1' -and $_.LocalAddress -ne '::1' })
    }

    $uniqueMap = @{}
    foreach ($item in $filtered) {
        $key = ('{0}:{1}:{2}' -f $item.LocalAddress, $item.LocalPort, $item.OwningProcess)
        if (-not $uniqueMap.ContainsKey($key)) {
            $uniqueMap[$key] = $item
        }
    }

    $ordered = @($uniqueMap.Values | Sort-Object -Property LocalPort, LocalAddress)
    foreach ($item in $ordered) {
        $procName = $null
        if ($IncludeProcessName -and $item.OwningProcess -gt 0) {
            try {
                $proc = Get-Process -Id $item.OwningProcess -ErrorAction Stop
                $procName = $proc.ProcessName
            }
            catch {
                $procName = 'unavailable'
            }
        }

        $isWildcard = ($item.LocalAddress -eq '0.0.0.0' -or $item.LocalAddress -eq '::')
        $target = ('{0}:{1}' -f $item.LocalAddress, $item.LocalPort)
        $status = if ($isWildcard) { 'Info' } else { 'Pass' }
        $msg = if ($procName) {
            ('Listening on {0} (PID {1}, {2}).' -f $target, $item.OwningProcess, $procName)
        }
        else {
            ('Listening on {0} (PID {1}).' -f $target, $item.OwningProcess)
        }

        $results.Add((New-WinCheckResult -Check 'ListeningPort' -Category 'Network' -Target $target -Status $status -Message $msg -Details @{
            LocalAddress  = $item.LocalAddress
            LocalPort     = $item.LocalPort
            OwningProcess = $item.OwningProcess
            ProcessName   = $procName
            IsWildcard    = $isWildcard
            Source        = $item.Source
        }))
    }

    $results.Add((New-WinCheckResult -Check 'ListeningPortsSummary' -Category 'Network' -Target 'TCP' -Status 'Info' -Message ('Detected {0} listening TCP endpoint(s) via {1}.' -f $ordered.Count, $sourceUsed) -Details @{
        Count  = $ordered.Count
        Source = $sourceUsed
    }))

    return $results.ToArray()
}
