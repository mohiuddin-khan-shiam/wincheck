# Security Policy

## Supported Versions

| Version | Supported |
| --- | --- |
| `0.1.x` | Yes |

## Security Design

- WinCheck is strictly **read-only**. It does not modify system configuration, execution policies, registry values, ACLs, or files.
- `Test-WinCheckTools` uses `System.Diagnostics.Process` with `CreateNoWindow = $true` and a bounded 3-second timeout and skips Microsoft Store execution alias stubs (`Microsoft\WindowsApps`).
- No telemetry or outbound network requests are performed.

## Reporting a Vulnerability

If you discover a security vulnerability (for example, command injection, unsafe path traversal, or unintended mutation), please report it privately through GitHub's **Report a vulnerability** security advisory tab rather than opening a public issue.

Please include:
- PowerShell version (`$PSVersionTable`) and OS version
- Minimal reproduction steps
- Impact assessment
