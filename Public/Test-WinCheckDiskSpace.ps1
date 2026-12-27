function Test-WinCheckDiskSpace {
    <#
    .SYNOPSIS
        Checks free disk space on fixed filesystem drives against configurable thresholds.
    .DESCRIPTION
        Reads drive capacity and available free space via System.IO.DriveInfo (read-only).
        Evaluates percentage-free and absolute-GB thresholds and emits Pass, Warn, or Fail.
    .PARAMETER WarnPercentFree
        Warning threshold for free space percentage (default: 20).
    .PARAMETER FailPercentFree
        Critical threshold for free space percentage (default: 10).
    .PARAMETER WarnGBFree
        Warning threshold for free space in GiB (default: 15).
    .PARAMETER FailGBFree
        Critical threshold for free space in GiB (default: 5).
    .PARAMETER DriveNames
        Optional list of drive names/letters to check (e.g., @('C', 'D')).
    .EXAMPLE
        Test-WinCheckDiskSpace -WarnPercentFree 25 -FailPercentFree 10
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject[]])]
    param(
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
        [string[]]$DriveNames
    )

    if ($FailPercentFree -gt $WarnPercentFree) {
        throw 'FailPercentFree cannot be greater than WarnPercentFree.'
    }
    if ($FailGBFree -gt $WarnGBFree) {
        throw 'FailGBFree cannot be greater than WarnGBFree.'
    }

    $results = New-Object System.Collections.Generic.List[object]
    $fixedDrives = @([System.IO.DriveInfo]::GetDrives() | Where-Object {
        $_.DriveType -eq [System.IO.DriveType]::Fixed -and $_.IsReady
    })

    if ($DriveNames -and $DriveNames.Count -gt 0) {
        $wanted = @($DriveNames | ForEach-Object { $_.Trim().TrimEnd(':', '\', '/').ToUpperInvariant() })
        $fixedDrives = @($fixedDrives | Where-Object {
            $cleanName = $_.Name.Trim().TrimEnd(':', '\', '/').ToUpperInvariant()
            $wanted -contains $cleanName
        })
    }

    if ($fixedDrives.Count -eq 0) {
        $results.Add((New-WinCheckResult -Check 'DiskSpace' -Category 'Storage' -Target 'FixedDrives' -Status 'Skip' -Message 'No matching ready fixed drives were found.' -Details @{}))
        return $results.ToArray()
    }

    foreach ($drive in $fixedDrives) {
        try {
            $totalBytes = [double]$drive.TotalSize
            if ($totalBytes -le 0) {
                continue
            }

            $freeBytes = [double]$drive.AvailableFreeSpace
            $totalGB = [math]::Round($totalBytes / 1GB, 2)
            $freeGB = [math]::Round($freeBytes / 1GB, 2)
            $usedGB = [math]::Round(($totalBytes - $freeBytes) / 1GB, 2)
            $freePct = [math]::Round(($freeBytes / $totalBytes) * 100, 1)

            $status = 'Pass'
            if ($freePct -le $FailPercentFree -or $freeGB -le $FailGBFree) {
                $status = 'Fail'
            }
            elseif ($freePct -le $WarnPercentFree -or $freeGB -le $WarnGBFree) {
                $status = 'Warn'
            }

            $msg = ('Drive {0} has {1} GiB free of {2} GiB ({3}% free).' -f $drive.Name, $freeGB, $totalGB, $freePct)
            $results.Add((New-WinCheckResult -Check 'DiskSpace' -Category 'Storage' -Target $drive.Name -Status $status -Message $msg -Details @{
                DriveName       = $drive.Name
                VolumeLabel     = $drive.VolumeLabel
                FileSystem      = $drive.DriveFormat
                TotalGB         = $totalGB
                UsedGB          = $usedGB
                FreeGB          = $freeGB
                FreePercent     = $freePct
                WarnPercentFree = $WarnPercentFree
                FailPercentFree = $FailPercentFree
                WarnGBFree      = $WarnGBFree
                FailGBFree      = $FailGBFree
            }))
        }
        catch {
            $results.Add((New-WinCheckResult -Check 'DiskSpace' -Category 'Storage' -Target $drive.Name -Status 'Skip' -Message ('Unable to inspect drive {0}: {1}' -f $drive.Name, $_.Exception.Message) -Details @{}))
        }
    }

    return $results.ToArray()
}
