# Claude Secret-File Deny Rules Need the `//` Anchor

- `.claude/settings.json` `permissions.deny` holds 23 `Read(...)` rules for secret files: `.env`, `.env.*`, private keys and certs (`*.pem`, `*.key`, `*.p12`, `*.pfx`, `*.jks`), cloud credentials (AWS including SSO/CLI caches via `~/.aws/**` and `//**/.aws/**`, Unix and Windows `AppData/Roaming/gcloud/**`, Azure, ADC), and `~/.ssh`.
- `Read(**/...)` is anchored at the working directory, so it reaches project files in the current worktree only. Keep the cwd-anchored `.env` and key rules because AgentGuard CFG041-CFG042 check for those exact strings.
- `Read(//**/...)` is anchored at the filesystem root. Pair it with the cwd-anchored `.env` and key rules so linked worktrees cannot read secret files in the primary checkout, and use it for home-directory paths (`.ssh`, `.aws`, `.config/gcloud`, `AppData/Roaming/gcloud`, `.azure`).
- `repo_config_test.go` `TestClaudeProjectSettingsDenySecretFiles` fails when any of the 23 rules is missing. Keep the list in that test and the settings file in sync.
- `cfgaudit` (1.24.0) flags CFG041-CFG044 when the baseline rules are absent. It is not installed on the dev machines, so the Go test is the regression guard.
