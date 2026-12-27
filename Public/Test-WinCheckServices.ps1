function Test-WinCheckServices {
    <#
    .SYNOPSIS
        Checks status of selected Windows services (read-only).
    .DESCRIPTION
        Queries Windows Service Control Manager via Get-Service to inspect whether
        expected system services are running. Gracefully skips on non-Windows hosts.
    .PARAMETER ServiceNames
        Service names to check. Defaults to core workstation services.
    .PARAMETER CheckAutoStopped
        Reports Automatic-start services that are currently Stopped (best effort).
    .EXAMPLE
        Test-WinCheckServices
    .EXAMPLE
        Test-WinCheckServices -ServiceNames @('EventLog', 'Dnscache')
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject[]])]
    param(
        [Parameter()]
        [string[]]$ServiceNames = @('EventLog', 'Dnscache', 'Schedule', 'W32Time', 'RpcSs', 'WinDefend'),

        [Parameter()]
        [switch]$CheckAutoStopped
    )

    $results = New-Object System.Collections.Generic.List[object]

    if (-not (Test-WinCheckIsWindows)) {
        $results.Add((New-WinCheckResult -Check 'WindowsServices' -Category 'Services' -Target 'SCM' -Status 'Skip' -Message 'Windows service check is only applicable on Windows.' -Details @{}))
        return $results.ToArray()
    }

    foreach ($svcName in @($ServiceNames)) {
        if ([string]::IsNullOrWhiteSpace($svcName)) {
            continue
        }

        try {
            $svc = Get-Service -Name $svcName -ErrorAction Stop
            $state = [string]$svc.Status
            $startType = [string]$svc.StartType
            if ([string]::IsNullOrWhiteSpace($startType)) {
                $startType = 'Unknown'
            }
            $status = if ($state -eq 'Running') {
                'Pass'
            }
            elseif ($startType -eq 'Disabled') {
                'Info'
            }
            else {
                'Warn'
            }

            $results.Add((New-WinCheckResult -Check 'WindowsService' -Category 'Services' -Target $svc.Name -Status $status -Message ('Service "{0}" ({1}) is {2} (StartType: {3}).' -f $svc.Name, $svc.DisplayName, $state, $startType) -Details @{
                Name        = $svc.Name
                DisplayName = $svc.DisplayName
                State       = $state
                StartType   = $startType
            }))
        }
        catch {
            $results.Add((New-WinCheckResult -Check 'WindowsService' -Category 'Services' -Target $svcName -Status 'Info' -Message ('Service "{0}" is not present or not accessible.' -f $svcName) -Details @{
                Name  = $svcName
                Error = $_.Exception.Message
            }))
        }
    }

    if ($CheckAutoStopped) {
        try {
            $autoStopped = @(Get-Service -ErrorAction Stop | Where-Object {
                $_.StartType -eq 'Automatic' -and $_.Status -eq 'Stopped'
            })
            if ($autoStopped.Count -eq 0) {
                $results.Add((New-WinCheckResult -Check 'AutoStoppedServices' -Category 'Services' -Target 'Automatic' -Status 'Pass' -Message 'No Automatic-start services are stopped.' -Details @{ Count = 0 }))
            }
            else {
                $names = @($autoStopped | Select-Object -ExpandProperty Name)
                $results.Add((New-WinCheckResult -Check 'AutoStoppedServices' -Category 'Services' -Target 'Automatic' -Status 'Info' -Message ('Found {0} Automatic-start service(s) currently stopped (may be trigger-started).' -f $autoStopped.Count) -Details @{
                    Count    = $autoStopped.Count
                    Services = $names
                }))
            }
        }
        catch {
            $results.Add((New-WinCheckResult -Check 'AutoStoppedServices' -Category 'Services' -Target 'Automatic' -Status 'Skip' -Message ('Unable to enumerate Automatic services: {0}' -f $_.Exception.Message) -Details @{}))
        }
    }

    return $results.ToArray()
}
