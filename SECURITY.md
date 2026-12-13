# Security Policy

## Reporting a Vulnerability

If you discover a security or privacy issue in **Conky NextGen** (for example, credential/session handling, file permissions, or shell injection), please **do not** open a public issue with exploit details.

Report it privately via GitHub Security Advisories:
- https://github.com/molnari811023/conky-nextgen/security/advisories/new

Or contact the maintainer directly (`molnaristvan81@proton.me`).

## Local Data & Privacy Model

- **iCloud / Apple ID:** Trusted session cookies are stored locally in `~/.local/share/pyicloud` (`PYICLOUD_SESSION_DIR` override) with `0700` directory and `0600` file permissions. Passwords are never passed as command-line arguments (`/proc/<pid>/cmdline`).
- **Config files:** `~/.config/conky-nextgen/icloud.conf` and `user_agent.txt` are stored with `0600` permissions; `fetch_icloud.sh` refuses to source group- or world-writable config files.
- **Runtime cache (`tmp/`):** Holds fetched weather, iCloud, and device telemetry JSON/images; created with `0700` permissions and excluded from git.
- **Outbound requests:** Only made by background fetch scripts (`sh/fetch_*.sh`) to configured public APIs (weather, iCloud, Google Find My, GitHub) using a generic User-Agent (`ConkyNextGen/1.0`, no hostname).
