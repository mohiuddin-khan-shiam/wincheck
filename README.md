# WinCheck

Read-only Windows workstation and developer-environment health doctor compatible with **Windows PowerShell 5.1** and **PowerShell 7+**.

WinCheck audits your workstation without modifying files, registry entries, services, firewall rules, or execution policies, and exports structured PowerShell objects, JSON, or Markdown health reports.

## Features

- **PATH Audit (`Test-WinCheckPath`)** — Detects missing directories, duplicate entries (normalized case-insensitive), empty entries, surrounding quotes, unexpanded `%VAR%` tokens, and broad-writable directory ACLs (checking write-specific permission bits only so `ReadAndExecute` does not false-positive).
- **Developer Tools (`Test-WinCheckTools`)** — Verifies installed tools (`git`, `node`, `npm`, `python`, `uv`, `pwsh`, `gcc`, `g++`, `cmake`, `go`, `rustc`, `dotnet`, `java`, `docker`), flags Microsoft Store execution alias stubs, and captures tool versions with a bounded 3-second timeout.
- **Listening TCP Ports (`Get-WinCheckListeningPorts`)** — Uses `Get-NetTCPConnection -State Listen` with automatic fallback to `netstat -ano -p TCP` parsing (IPv4 & IPv6).
- **Windows Services (`Test-WinCheckServices`)** — Checks core workstation services and optionally enumerates stopped Automatic-start services.
- **Execution Policy (`Test-WinCheckExecutionPolicy`)** — Read-only audit of `Get-ExecutionPolicy -List`; flags persistent `Bypass`/`Unrestricted` scopes while distinguishing session-scoped `Process` overrides.
- **Disk Space (`Test-WinCheckDiskSpace`)** — Checks fixed ready drives against configurable percent-free and GiB-free thresholds.
- **Broken Links (`Find-WinCheckBrokenLinks`)** — Scans provided paths read-only for stale symbolic links and junctions.
- **Report Formats (`Format-WinCheckReport`, `ConvertTo-WinCheckMarkdown`)** — Outputs structured `Object`, `Json`, or Markdown reports with escaped table cells and deterministic exit codes (`0` Healthy, `1` Warning, `2` Critical).

## Quick Start

```powershell
Import-Module .\WinCheck.psd1 -Force

# Full report as structured object
$report = Invoke-WinCheck
$report.Summary

# Markdown health report
Invoke-WinCheck -Format Markdown

# Targeted JSON audit (skip ACL checks for speed)
Invoke-WinCheck -Include Path,Tools,DiskSpace -SkipAclCheck -Format Json

# Scan a directory for broken symlinks/junctions
Find-WinCheckBrokenLinks -SearchPaths @('C:\Tools') -Recurse -MaxDepth 3
```

## Module Layout

```text
wincheck/
├── WinCheck.psd1                  # Module manifest (Desktop + Core, PS 5.1+)
├── WinCheck.psm1                  # Module loader and explicit exports
├── Private/
│   └── Helpers.ps1                # Result builders, ACL inspector, netstat parser, Markdown escaper
├── Public/
│   ├── Invoke-WinCheck.ps1
│   ├── Test-WinCheckPath.ps1
│   ├── Test-WinCheckTools.ps1
│   ├── Get-WinCheckListeningPorts.ps1
│   ├── Test-WinCheckServices.ps1
│   ├── Test-WinCheckExecutionPolicy.ps1
│   ├── Test-WinCheckDiskSpace.ps1
│   ├── Find-WinCheckBrokenLinks.ps1
│   └── Format-WinCheckReport.ps1
├── tests/
│   ├── WinCheck.Tests.ps1         # Pester v5 test suite
│   └── Invoke-StandaloneTests.ps1 # Zero-dependency PS 5.1/7+ test runner
└── PSScriptAnalyzerSettings.psd1
```

## Running Tests

### Zero-dependency runner (Windows PowerShell 5.1 & PowerShell 7+)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-StandaloneTests.ps1
```

### Pester v5

```powershell
Invoke-Pester -Path tests\WinCheck.Tests.ps1 -Output Detailed
```

### PSScriptAnalyzer

```powershell
Invoke-ScriptAnalyzer -Path . -Recurse -Settings .\PSScriptAnalyzerSettings.psd1
```

## Read-Only Guarantee

WinCheck never calls `Set-ExecutionPolicy`, `Stop-Service`, `Start-Service`, `Remove-Item`, `Set-Acl`, `Set-ItemProperty`, or any mutating filesystem or registry cmdlet.

## License

MIT License — Copyright (c) 2026 S. M. Mohiuddin Khan Shiam. See [LICENSE](LICENSE).
