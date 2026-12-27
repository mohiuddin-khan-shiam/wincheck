function Test-WinCheckExecutionPolicy {
    <#
    .SYNOPSIS
        Audits PowerShell execution policy scopes without modifying any policy.
    .DESCRIPTION
        Reads Get-ExecutionPolicy -List (strictly read-only). Flags persistent scopes
        (LocalMachine, CurrentUser) configured as Bypass or Unrestricted as Warn.
    .EXAMPLE
        Test-WinCheckExecutionPolicy
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject[]])]
    param()

    $results = New-Object System.Collections.Generic.List[object]

    if (-not (Test-WinCheckIsWindows)) {
        $results.Add((New-WinCheckResult -Check 'ExecutionPolicy' -Category 'Security' -Target 'ExecutionPolicy' -Status 'Skip' -Message 'PowerShell execution policy enforcement applies only on Windows.' -Details @{}))
        return $results.ToArray()
    }

    try {
        $policies = @(Get-ExecutionPolicy -List -ErrorAction Stop)
        $effective = [string](Get-ExecutionPolicy -ErrorAction Stop)

        foreach ($entry in $policies) {
            $scope = [string]$entry.Scope
            $policy = [string]$entry.ExecutionPolicy

            if ($policy -eq 'Undefined') {
                $results.Add((New-WinCheckResult -Check 'ExecutionPolicyScope' -Category 'Security' -Target $scope -Status 'Info' -Message ('Scope "{0}" is Undefined.' -f $scope) -Details @{ Scope = $scope; Policy = $policy }))
                continue
            }

            if ($scope -eq 'Process') {
                $results.Add((New-WinCheckResult -Check 'ExecutionPolicyScope' -Category 'Security' -Target $scope -Status 'Info' -Message ('Current session Process scope is "{0}" (non-persistent).' -f $policy) -Details @{ Scope = $scope; Policy = $policy }))
                continue
            }

            if ($policy -eq 'Bypass' -or $policy -eq 'Unrestricted') {
                $results.Add((New-WinCheckResult -Check 'ExecutionPolicyScope' -Category 'Security' -Target $scope -Status 'Warn' -Message ('Persistent scope "{0}" is set to "{1}", which weakens script signing safeguards.' -f $scope, $policy) -Details @{ Scope = $scope; Policy = $policy }))
            }
            else {
                $results.Add((New-WinCheckResult -Check 'ExecutionPolicyScope' -Category 'Security' -Target $scope -Status 'Pass' -Message ('Scope "{0}" is set to "{1}".' -f $scope, $policy) -Details @{ Scope = $scope; Policy = $policy }))
            }
        }

        $effectiveStatus = if ($effective -eq 'Bypass' -or $effective -eq 'Unrestricted') { 'Warn' } else { 'Pass' }
        $results.Add((New-WinCheckResult -Check 'ExecutionPolicyEffective' -Category 'Security' -Target 'Effective' -Status $effectiveStatus -Message ('Effective PowerShell execution policy is "{0}".' -f $effective) -Details @{ EffectivePolicy = $effective }))
    }
    catch {
        $results.Add((New-WinCheckResult -Check 'ExecutionPolicy' -Category 'Security' -Target 'ExecutionPolicy' -Status 'Skip' -Message ('Unable to read execution policy: {0}' -f $_.Exception.Message) -Details @{}))
    }

    return $results.ToArray()
}
