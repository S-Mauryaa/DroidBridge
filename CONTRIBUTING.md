# Contributing to DroidBridge

Thank you for your interest in contributing to **DroidBridge**!

## Development Setup

### Requirements
- macOS 14.0+ (Sonoma or newer)
- Swift 5.10+ (Command Line Tools or Xcode)
- `adb` (optional for running unit tests, required for real device transfers & packaging):
  ```bash
  brew install --cask android-platform-tools
  ```

### Run Tests
All core unit and integration tests (including a local loopback mock ADB server with 64-bit >4 GB files) run without needing a physical Android phone:
```bash
swift test
```

### Build & Package the App Bundle
```bash
./Scripts/package_app.sh
```
This builds the release binary, embeds `adb` (preserving Google's original Developer ID signature), generates `DroidBridge.icns`, signs the app bundle, and produces `dist/DroidBridge-1.0.0.dmg`.

### Code Guidelines
- Keep protocol, transfer, and filesystem logic inside `Sources/DroidBridgeCore/` so it stays testable without UI dependencies.
- Keep `Sources/DroidBridge/` focused on SwiftUI/AppKit views and `@MainActor` view-model coordination.
- Avoid using `@State` macros if building on environments with Command Line Tools only (where `SwiftUIMacros` may be unavailable); prefer `ObservableObject` state holders where appropriate.
- Always quote remote shell arguments using `POSIXPath.shellQuote(_:)` and prefer the binary ADB sync protocol (`LIS2`/`STA2`) for listing and stats.
- Never commit `.build/`, `dist/`, `.app`, or `.dmg` artifacts.

### Submitting a Pull Request
1. Fork the repo and create a feature branch (`git checkout -b feat/my-feature`).
2. Add or update tests in `Tests/DroidBridgeCoreTests/` for core changes.
3. Verify `swift test` passes.
4. Open a pull request describing what changed and why.
