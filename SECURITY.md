# Security Policy

## Privacy & Network Behavior
- **100% local:** DroidBridge does not collect analytics, telemetry, crash reports, or personal data.
- **No external network calls:** The app only communicates with the local ADB server daemon on `127.0.0.1:5037` (or a custom port set via `ANDROID_ADB_SERVER_PORT` / `--adb-server-port`).
- **Safe remote commands:** Directory listing and file stats use the binary ADB sync protocol (`LIS2`/`STA2`). Remote shell operations (`mkdir`, `mv`, `rm`) strictly quote all paths via `POSIXPath.shellQuote(_:)` and guard against deleting root directories (`/`, `/sdcard`, `/storage/emulated/0`).

## Reporting a Vulnerability
If you discover a security issue, please avoid posting exploit details in a public issue. Instead, open a GitHub **Security Advisory** (if enabled) or contact the repository maintainer privately via their GitHub profile.
