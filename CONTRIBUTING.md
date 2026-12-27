# Contributing to WinCheck

Thank you for your interest in contributing to WinCheck!

## Principles

1. **Read-Only First:** Every diagnostic must be strictly non-destructive. Never mutate registry keys, services, execution policies, ACLs, or user files.
2. **PS 5.1 & 7+ Compatibility:** Avoid PowerShell 7-only operators (`?:`, `??`, `&&`, `||`) and `-Parallel` flags. Keep `.ps1`/`.psm1`/`.psd1` files ASCII-clean and compatible with Windows PowerShell 5.1.
3. **Avoid PS 5.1 `List[object]` gotcha:** Use `$list.ToArray()` rather than `@($list)` when returning `System.Collections.Generic.List[object]` containing `PSCustomObject` instances.
4. **Tests Required:** Add or update tests in both `tests/WinCheck.Tests.ps1` (Pester v5) and `tests/Invoke-StandaloneTests.ps1` (zero-dependency runner).

## Workflow

1. Fork the repository and create a feature branch.
2. Run `powershell -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-StandaloneTests.ps1`.
3. Run Pester v5 and PSScriptAnalyzer if installed.
4. Open a pull request describing the change and verification output.
