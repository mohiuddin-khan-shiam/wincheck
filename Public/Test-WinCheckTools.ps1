function Test-WinCheckTools {
    <#
    .SYNOPSIS
        Verifies availability and versions of common developer command-line tools.
    .DESCRIPTION
        Uses Get-Command (read-only) to discover installed developer tools and optionally
        queries each tool's version flag safely.
    .PARAMETER Tools
        Optional array of hashtables/objects with Name, Command, VersionArgs, Required, Category.
    .PARAMETER SkipVersion
        Skips invoking each discovered tool's version argument.
    .EXAMPLE
        Test-WinCheckTools
    .EXAMPLE
        Test-WinCheckTools -SkipVersion
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject[]])]
    param(
        [Parameter()]
        [object[]]$Tools,

        [Parameter()]
        [switch]$SkipVersion
    )

    $toolList = if ($Tools -and $Tools.Count -gt 0) { @($Tools) } else { @(Get-WinCheckDefaultTools) }
    $results = New-Object System.Collections.Generic.List[object]

    foreach ($tool in $toolList) {
        $name = [string]$tool.Name
        $command = [string]$tool.Command
        $category = if ($tool.Category) { [string]$tool.Category } else { 'DeveloperTool' }
        $required = [bool]$tool.Required
        $versionArgs = if ($tool.VersionArgs) { @($tool.VersionArgs) } else { @('--version') }

        $cmdInfo = Get-Command -Name $command -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -eq $cmdInfo) {
            $status = if ($required) { 'Fail' } else { 'Info' }
            $msg = if ($required) {
                ('Required tool "{0}" was not found on PATH.' -f $name)
            }
            else {
                ('Optional tool "{0}" is not installed or not on PATH.' -f $name)
            }
            $results.Add((New-WinCheckResult -Check 'DeveloperTool' -Category 'Tools' -Target $name -Status $status -Message $msg -Details @{
                Command   = $command
                Installed = $false
                Required  = $required
                ToolGroup = $category
                Source    = $null
                Version   = $null
            }))
            continue
        }

        $versionText = $null
        $isStoreStub = ($cmdInfo.Source -like '*\Microsoft\WindowsApps\*')
        if ($isStoreStub) {
            $status = if ($required) { 'Fail' } else { 'Info' }
            $stubMsg = ('Found "{0}" only as a Microsoft Store execution alias stub at {1}.' -f $name, $cmdInfo.Source)
            $results.Add((New-WinCheckResult -Check 'DeveloperTool' -Category 'Tools' -Target $name -Status $status -Message $stubMsg -Details @{
                Command   = $command
                Installed = $false
                StoreStub = $true
                Required  = $required
                ToolGroup = $category
                Source    = $cmdInfo.Source
                Version   = $null
            }))
            continue
        }

        if (-not $SkipVersion) {
            try {
                $psi = New-Object System.Diagnostics.ProcessStartInfo
                $isCmdScript = ($cmdInfo.Source -match '\.(cmd|bat)$')
                if ($isCmdScript) {
                    $psi.FileName = 'cmd.exe'
                    $psi.Arguments = ('/d /c ""{0}" {1}"' -f $cmdInfo.Source, ($versionArgs -join ' '))
                }
                else {
                    $psi.FileName = $cmdInfo.Source
                    $psi.Arguments = ($versionArgs -join ' ')
                }
                $psi.RedirectStandardOutput = $true
                $psi.RedirectStandardError = $true
                $psi.UseShellExecute = $false
                $psi.CreateNoWindow = $true

                $proc = New-Object System.Diagnostics.Process
                $proc.StartInfo = $psi
                if ($proc.Start()) {
                    $completed = $proc.WaitForExit(3000)
                    if ($completed) {
                        $stdout = $proc.StandardOutput.ReadToEnd()
                        $stderr = $proc.StandardError.ReadToEnd()
                        $combined = ($stdout + "`n" + $stderr) -split "\r?\n"
                        $firstLine = @($combined | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1)
                        if ($firstLine.Count -gt 0) {
                            $versionText = ([string]$firstLine[0]).Trim()
                        }
                    }
                    else {
                        try { $proc.Kill() } catch { $null = $_ }
                        $versionText = 'timeout'
                    }
                }
                $proc.Dispose()
            }
            catch {
                $versionText = 'unavailable'
            }
        }

        $foundMessage = if ($versionText) {
            ('Found "{0}" ({1}) at {2}.' -f $name, $versionText, $cmdInfo.Source)
        }
        else {
            ('Found "{0}" at {1}.' -f $name, $cmdInfo.Source)
        }

        $results.Add((New-WinCheckResult -Check 'DeveloperTool' -Category 'Tools' -Target $name -Status 'Pass' -Message $foundMessage -Details @{
            Command   = $command
            Installed = $true
            Required  = $required
            ToolGroup = $category
            Source    = $cmdInfo.Source
            Version   = $versionText
        }))
    }

    return $results.ToArray()
}
