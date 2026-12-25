<p align="center">
  <img src="docs/assets/app-icon.png" width="128" height="128" alt="DroidBridge Icon" />
</p>

<h1 align="center">DroidBridge</h1>

<p align="center">
  <strong>Fast, native macOS file transfers between your Mac and Android phone over USB — with zero file size limits.</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-0071E3?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift-5.10%2B-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.10+" />
  <img src="https://img.shields.io/badge/File%20Size-No%20Limit-29BD73?style=flat-square" alt="No File Size Limit" />
  <img src="https://img.shields.io/badge/Protocol-USB%20%2F%20ADB-555555?style=flat-square&logo=android&logoColor=white" alt="USB / ADB" />
  <img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" />
</p>

---

## Screenshots

### Dual-Pane File Browser (Dark Mode)
![DroidBridge Dual-Pane Dark Mode](docs/assets/dual-pane-dark.png)

### Dual-Pane File Browser (Light Mode)
![DroidBridge Dual-Pane Light Mode](docs/assets/dual-pane-light.png)

### Guided USB Connection Screen
![DroidBridge Connect Screen](docs/assets/onboarding-dark.png)

---

## Why DroidBridge?

Transferring large videos, photo libraries, or backups between macOS and Android with MTP apps is often slow, flaky, or stalls on large files. **DroidBridge** is a native SwiftUI Mac app built directly on top of **ADB (Android Debug Bridge)** so you get:

- **No file size limit** — Uses 64-bit sizes end-to-end (`LIS2`/`STA2` with automatic v1 fallback). Transfer 10 GB, 40 GB, or 100+ GB files effortlessly.
- **Full USB transfer speeds** — Uses Google's native `adb` transfer engine (`delayed_ack` + `sendrecv_v2`) so throughput is limited only by your USB cable and phone storage (200–500+ MB/s on USB 3.x).
- **True Mac-native dual-pane UI** — Browse your Mac and Android phone side-by-side in List or Grid view, in both Light and Dark mode.
- **Effortless Drag & Drop** — Drag Mac → Android, Android → Mac, drop onto specific subfolders, or drag files directly from Finder.
- **Finder-style Mouse Drag Multi-Select** — Drag a selection box across empty space to select multiple files and folders at once.
- **Download To… Picker** — Select files on Android and choose the exact folder on your Mac where you want to save them (`⌘D`).
- **Quick Preview (`⌘Y`)** — Native Quick Look for Mac files and a built-in preview sheet for Android images, PDFs, videos, audio, and code/text files (up to 250 MB).
- **100% Local & Private** — No cloud, no accounts, no analytics, no telemetry. Only talks to your phone over USB via local `127.0.0.1:5037`.

---

## Download & Install

1. Download **`DroidBridge-1.0.0.dmg`** from the **[Releases](../../releases)** page.
2. Open the `.dmg` and drag **DroidBridge.app** into your **Applications** folder.
3. Launch **DroidBridge** from **Applications**, **Launchpad**, or **Spotlight** (`⌘ Space`).

> **First-launch note (Gatekeeper):**  
> Because this open-source app is not yet notarized with a paid Apple Developer ID certificate, macOS may show a warning the first time you open it on a new Mac:
> 1. Click **Done** (or **Cancel**).
> 2. Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to *DroidBridge*.
> 3. Alternatively, run this once in Terminal:
>    ```bash
>    xattr -dr com.apple.quarantine /Applications/DroidBridge.app
>    ```
>
> *(The bundled `adb` binary keeps Google LLC's original Apple Developer ID signature intact.)*

### Requirements
- **Mac:** macOS 14.0 (Sonoma) or newer (Apple Silicon / Intel when built from source)
- **Android:** Any modern Android phone with **USB Debugging** enabled

---

## How to Use

### 1. Connect your Android phone (one-time setup)
1. On your phone, go to **Settings → About phone** and tap **Build number** 7 times to unlock *Developer options*.
2. Go to **Settings → System → Developer options** and enable **USB debugging**.
3. Plug your phone into your Mac using a **USB data cable**.
4. Unlock your phone and tap **Allow** on the *"Allow USB debugging?"* prompt (check *"Always allow from this computer"* so you aren't asked again).

DroidBridge detects your phone automatically and shows its model, Android version, and storage usage bar in the sidebar.

### 2. Transfer files
- **Drag & Drop:** Drag files or folders between the **Mac** pane and the **Android** pane — or drop files straight from **Finder** onto any Android folder.
- **Download To…:** Select one or more Android items and click **Download To…** (`⌘D`) to choose exactly where on your Mac to save them.
- **Send to Phone:** Select Mac items and click **Send to Phone** (`⌘⇧→`), or click **Add Files…** (`⌘O`).
- **Multi-Select:** Click and drag across empty space (just like Finder) to draw a selection box, or use `⌘`-click, `⇧`-click, or the **Select All** button.
- **Quick Preview:** Hover any file and click the eye icon, or select a file and press **`⌘Y`** to preview it.
- **Live Queue:** Expand the bottom **Transfer Drawer** (`⌘J`) to track progress, live speed (`MB/s` / `GB/s`), ETA, average speed, Cancel, Retry, and Reveal in Finder.

### Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌘O` | Pick Mac files/folders to send to Android |
| `⌘Y` | Quick Preview selected file |
| `⌘D` | Download selected Android items to a chosen folder |
| `⌘⇧→` | Send selected Mac items to Android |
| `⌘⇧←` | Pull selected Android items to current Mac folder |
| `⌘⇧N` | New folder on Mac |
| `⌘⌥N` | New folder on Android |
| `⌘J` | Toggle Transfer Queue drawer |
| `⌘R` | Refresh both panes |
| `⌘⇧.` | Toggle hidden files (dotfiles) |
| `⌘⌃S` | Toggle sidebar |

---

## Transfer Speed Tips

- **Use a USB 3.x data cable.** Many phone charging cables are USB 2.0 (~30–40 MB/s real-world max). A USB 3.x cable on a USB 3-capable phone (Galaxy S series, Pixel, etc.) can reach **200–500+ MB/s**.
- **Speed Modes (Settings popover):**
  - **Smart (Recommended):** Leaves media/archives uncompressed and applies fast LZ4 compression to docs, code, and compressible folders.
  - **Fastest Uncompressed (`-Z`):** Zero CPU compression overhead — great for huge 4K videos, ISOs, and zips over USB 3.
  - **Compress Small Files (`-z lz4`):** Helpful for lots of text/logs over slower USB 2 cables.
- **No 4 GB limit:** Internal Android storage (`ext4`/`f2fs`) and macOS (`APFS`) have no 4 GB limit. The only exception is writing to a removable microSD card formatted as `FAT32`.

---

## Build from Source

```bash
git clone https://github.com/<YOUR_USERNAME>/DroidBridge.git
cd DroidBridge

# Optional: install Android Platform Tools so packaging bundles adb automatically
brew install --cask android-platform-tools

# Run unit & integration tests (includes a local mock ADB server — no phone required)
swift test

# Build release binary, package DroidBridge.app, and create dist/DroidBridge-1.0.0.dmg
./Scripts/package_app.sh
```

The packaged app and DMG will be generated in `dist/`.

---

## Troubleshooting

- **Phone isn't showing up:** Make sure *USB debugging* is enabled in Developer Options and try a different USB cable (some cables are charge-only). Click **Refresh** or **Restart** in Settings → ADB Daemon.
- **"Awaiting Authorization" / Unauthorized:** Unlock your phone screen and tap **Allow** on the USB debugging popup.
- **"Device Offline":** Unplug and reconnect the USB cable, then click **Restart ADB**.
- **Transfers feel slow (~30–40 MB/s):** Your cable or port is negotiating USB 2.0. Switching to a certified USB 3.x (5/10 Gbps) data cable fixes this immediately.

---

## Contributing

Contributions, bug reports, and feature requests are welcome! See [CONTRIBUTING.md](CONTRIBUTING.md) to get started.

## Security & Privacy

DroidBridge runs strictly locally and never sends data over the internet. See [SECURITY.md](SECURITY.md) for details.

## License

- **DroidBridge** is released under the [MIT License](LICENSE).
- Release builds bundle Google's unmodified `adb` binary from Android Platform Tools under the Apache License 2.0 — see [NOTICE](NOTICE) for full attribution.
