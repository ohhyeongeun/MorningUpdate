# Security Policy

## Reporting a Vulnerability

If you discover a security issue in `MorningUpdate`, please report it privately via GitHub Security Advisories rather than opening a public issue.

## Operational Security Notes

- **Least Privilege**: Run the Windows Task Scheduler job under the standard user context unless elevated system-wide updates are explicitly required.
- **Configuration Integrity**: Keep `config.json` in a user-owned directory with restricted write permissions so untrusted processes cannot inject arbitrary executables into `tools`.
- **Execution Policy**: Prefer `-ExecutionPolicy Bypass` scoped strictly to the scheduled task command rather than relaxing machine-wide PowerShell execution policy.
- **Log Hygiene**: Logs contain package IDs, exit codes, and command output tails; automatic retention removes `update-*.log` and `update-*.jsonl` files older than `retentionDays` (default 30 days).
