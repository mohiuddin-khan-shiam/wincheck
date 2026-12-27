# Changelog

All notable changes to WinCheck will be documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-12-27

### Added
- Initial module manifest (`WinCheck.psd1`) and loader (`WinCheck.psm1`) compatible with Windows PowerShell 5.1 (Desktop) and PowerShell 7+ (Core).
- `Test-WinCheckPath`: missing, duplicate, empty, quoted, unexpanded-token, and write-specific ACL audit.
- `Test-WinCheckTools`: developer tool discovery, Microsoft Store alias stub detection, and bounded-timeout version capture.
- `Get-WinCheckListeningPorts`: read-only TCP listener inspection via `Get-NetTCPConnection` with `netstat` fallback.
- `Test-WinCheckServices`: core service state checks and optional stopped-Automatic inspection.
- `Test-WinCheckExecutionPolicy`: read-only scope and effective policy audit.
- `Test-WinCheckDiskSpace`: percent-free and GiB-free threshold checks across fixed drives.
- `Find-WinCheckBrokenLinks`: read-only broken symlink/junction scanner.
- `Format-WinCheckReport`, `ConvertTo-WinCheckMarkdown`, and `Invoke-WinCheck` orchestrator supporting `Object`, `Json`, and `Markdown` outputs.
- Pester v5 test suite (`tests/WinCheck.Tests.ps1`), zero-dependency standalone test runner (`tests/Invoke-StandaloneTests.ps1`), `PSScriptAnalyzerSettings.psd1`, and GitHub Actions CI/maintenance workflows.

### Fixed
- Replaced `@($list)` with `$list.ToArray()` to avoid Windows PowerShell 5.1 `ArgumentException` when returning `List[object]` containing `PSCustomObject` instances.
- Restricted `Test-WinCheckWritablePath` bitmask matching to write-specific permissions and generic write masks so `ReadAndExecute` ACEs are no longer misclassified as broad-writable.
- Normalized blank service `StartType` strings to `Unknown`.
