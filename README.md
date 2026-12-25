<p align="center">
  <img src="docs/assets/app-icon.png" width="128" height="128" alt="DroidBridge icon" />
</p>

<h1 align="center">DroidBridge</h1>

<p align="center">
  <strong>A native macOS file manager for fast, local transfers between a Mac and Android phone over USB.</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-0071E3?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift-5.10%2B-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.10+" />
  <img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" />
</p>

<p align="center">
  <a href="https://raw.githubusercontent.com/S-Mauryaa/DroidBridge/main/downloads/DroidBridge-1.0.0.dmg">
    <strong>Download DroidBridge 1.0.0 for Apple Silicon Macs</strong>
  </a>
</p>

> **Apple Silicon build:** The current DMG is ARM64-only. It is intended for Macs with Apple silicon and has not been notarized. Intel Macs need a separate/universal build.

## What DroidBridge does

DroidBridge is a native SwiftUI Mac application for browsing and transferring files between macOS and Android using Android Debug Bridge (ADB).

- Browse Mac and Android files in side-by-side panes.
- Transfer files and folders in either direction.
- Transfer large files without an application-level file-size limit.
- Drag and drop files between Finder, the Mac pane, and the Android pane.
- Download Android files to a specific Mac folder.
- Preview supported Mac and Android files.
- Track active transfers, speed, estimated time, and errors in a live queue.
- Keep transfers local; DroidBridge does not require an account or cloud service.

## Download and install on macOS

> [!IMPORTANT]
> ## Quick start
>
> 1. Download the Apple Silicon DMG above.
> 2. Open it and drag **DroidBridge.app** to **Applications**.
> 3. Open it from **Applications**.
> 4. If macOS blocks it, click **Done/Cancel**, open **System Settings → Privacy & Security**, scroll to **Security**, click **Open Anyway**, confirm, and open DroidBridge again.
> 5. Enable **USB debugging** on Android and approve the Mac in the phone prompt.
> 6. Connect the phone by USB and use DroidBridge's Mac/Android panes to transfer files.

### Direct download

- [Download DroidBridge-1.0.0.dmg](https://raw.githubusercontent.com/S-Mauryaa/DroidBridge/main/downloads/DroidBridge-1.0.0.dmg)

GitHub raw/download behavior depends on browser settings: it may begin the download or display the file URL. If the browser does not download it, use **Save Link As** or open the link and choose Download.

This repository-hosted link works once the DMG is committed to `main`; it does not require a GitHub Release. If **Releases** is not visible:

- Confirm the repository has been pushed and is public.
- Open `https://github.com/S-Mauryaa/DroidBridge/releases`.
- GitHub may not show a Releases tab until at least one release has been published.
- A repository with no releases can still distribute a checked-in DMG through a direct/raw link.

Install:

1. Download the DMG.
2. Open the downloaded `.dmg`.
3. Drag **DroidBridge.app** into the **Applications** folder shown in the DMG.
4. Open **Applications** in Finder, then double-click **DroidBridge**.
5. If macOS blocks the ad‑hoc signed app, follow the Gatekeeper instructions below.

### Architecture and macOS compatibility

- macOS **14 Sonoma or newer** is required.
- The DMG attached to a release should be labeled with its architecture:
  - **Apple Silicon**: Mac computers with M1, M2, M3, M4, or later chips.
  - **Intel**: older Mac computers with Intel processors.
- Universal builds can run on both architectures.
- Do not download an Apple Silicon build for an Intel Mac or an Intel build for an Apple Silicon Mac unless the release explicitly says the build is universal.
- Check a Mac's chip in **Apple menu → About This Mac**.

The DMG in this repository's `dist/` folder may be an architecture-specific developer build. The architecture is printed in the terminal with:

```bash
cd DroidBridge
lipo -archs dist/DroidBridge.app/Contents/MacOS/DroidBridge
```

## macOS security warning: allow DroidBridge on a new Mac

> [!IMPORTANT]
> **FIRST-TIME OPENING IS REQUIRED.** The current DroidBridge DMG uses ad‑hoc signing and has not been notarized by Apple. macOS Gatekeeper may therefore say **“Apple could not verify DroidBridge.app”** or **“DroidBridge.app is damaged and can’t be opened”**. This is not a failed download. It is macOS blocking an app from an unidentified/not notarized developer.

> [!WARNING]
> **Only allow this app if you downloaded it from this repository or otherwise trust the source.** Apple-notarized Developer ID releases will normally open without this step.

### Recommended: allow it from Privacy & Security

1. Complete the DMG installation:
   - Open the downloaded `DroidBridge-1.0.0.dmg`.
   - Drag `DroidBridge.app` into the DMG's **Applications** folder.
2. Open **Applications** in Finder.
3. Double-click **DroidBridge.app**.
4. When macOS says Apple cannot verify the app:
   - Click **Done** or **Cancel**. Do not choose **Move to Bin**.
5. Open **System Settings**.
6. Choose **Privacy & Security**.
7. Scroll to the **Security** section.
8. Find the message saying macOS blocked **DroidBridge.app** or “DroidBridge” because it is from an unidentified developer.
9. Click **Open Anyway**.
10. If macOS asks for confirmation again, click **Open** or **Open Anyway**.
11. Authenticate with your Mac password, Touch ID, or administrator approval if prompted.
12. Open DroidBridge again from Applications.

> [!TIP]
> **If the Privacy & Security list has no Open Anyway button:** open **Applications**, right-click or Control-click `DroidBridge.app`, choose **Open**, and confirm the prompt. macOS may then add DroidBridge to Privacy & Security and show **Open Anyway**.

### Alternative: right-click Open

1. Open **Applications** in Finder.
2. Right-click or Control-click **DroidBridge.app**.
3. Choose **Open**.
4. In the warning dialog, choose **Open** or confirm if another dialog appears.

### Optional Terminal method for an already trusted developer build

The following removes the quarantine flag downloaded with the app:

```bash
xattr -dr com.apple.quarantine /Applications/DroidBridge.app
open /Applications/DroidBridge.app
```

> [!CAUTION]
> This Terminal method bypasses or removes the downloaded-file quarantine state. It does **not** make the app notarized or add an Apple Developer ID signature. Use it only if you trust the source and cannot or prefer not to use Privacy & Security.

### If the app says it is damaged

1. Confirm the DMG downloaded completely and was not interrupted.
2. Remove the old copy:
   - Move `/Applications/DroidBridge.app` to Trash, or use the DMG again to copy a fresh app.
3. Reopen the DMG and copy a fresh `DroidBridge.app` into Applications.
4. Try the Privacy & Security/Open Anyway steps again.
5. If it still fails, re-download the DMG and repeat. Do not continue if the downloaded DMG's checksum differs from the value published for the release.

**Permanent fix for warning-free public distribution:** the maintainer must sign the app with an Apple Developer ID and notarize/staple the app/DMG through Apple's notary service. Ad‑hoc signing is suitable for local development, not ordinary public macOS distribution.

## Prepare Android

1. On Android, open **Settings**.
2. Open **About phone** (wording varies by manufacturer).
3. Find **Build number** and tap it seven times.
4. Enter the phone's PIN/password if prompted.
5. Open **Developer options**.
   - It is usually under **System**, **Additional settings**, or **Developer options** in Settings.
6. Enable **USB debugging**.
7. Connect the phone to the Mac using a USB cable that supports data; a charge-only cable will not work.
8. Unlock the phone.
9. Accept the **Allow USB debugging?** prompt.
10. Enable **Always allow from this computer** only if it is your own trusted computer.

Some Android versions or manufacturers use names such as **Wireless debugging** or require enabling **USB debugging (Security settings)**. DroidBridge uses USB and should have the normal **USB debugging** authorization prompt.

## Connect the phone

1. Launch DroidBridge.
2. Connect the Android phone while the app is open.
3. Unlock the phone.
4. Approve the Mac's USB debugging request if it appears.
5. Wait for DroidBridge to detect the device and load the panes.
6. If the phone is not listed, use the app's refresh/restart controls or the Troubleshooting section below.

DroidBridge bundles `adb` in a normal packaged release. If using a source build or a package where `adb` was not embedded, DroidBridge searches Homebrew, Android SDK locations, and `PATH`, but it may ask you to install Android Platform Tools:

```bash
brew install --cask android-platform-tools
```

## Using DroidBridge

### Window layout

The app uses two main panes:

- **Mac**: the local macOS filesystem.
- **Android**: the connected phone or tablet through ADB.

The sidebar shows connection/device state and storage information. The bottom transfer drawer shows queued, running, completed, failed, cancelled, and retried transfers.

### Navigate

- Click folders in either pane to open them.
- Use breadcrumb/back-style controls provided by the app if available.
- Use **Refresh Both Panes** (`⌘R`) to reload both locations.
- Use **Show/Hide Hidden Files** (`⌘Shift-.`) to show or hide dotfiles.
- Use **Toggle Sidebar** (`⌘Control-S`) to show or hide the sidebar.

### Select files

- Click a file or folder.
- `⌘`-click to toggle individual items.
- `Shift`-click to select a range.
- Use **Select All** in the interface if available.
- Drag across empty pane space, similarly to Finder, to draw a selection box.

### Send from Mac to Android

Choose one:

- Drag one or more Finder items onto the Android pane or a specific Android folder.
- Drag selected Mac-pane items onto the Android pane.
- Select Mac files and use **Send Selected to Android** (`⌘Shift-Right Arrow`).
- Choose **Send Files from Mac…** (`⌘O`) or **Add Files…** to open a macOS picker.

When sending folders, DroidBridge preserves the folder structure supported by the transfer operation.

### Download from Android to Mac

Choose one:

- Drag selected Android items onto the Mac pane or a folder.
- Select Android items and use **Download Selected To…** (`⌘D`) to choose the exact destination folder.
- Use **Pull Selected to Mac** (`⌘Shift-Left Arrow`) to transfer to the current Mac-pane folder.

Use **Download To…** when the destination folder is not the Mac pane's current folder.

### Create folders

- **New Folder on Mac**: `⌘Shift-N`
- **New Folder on Android**: `⌘Option-N`

Android folder creation requires a ready, authorized device.

### Preview files

Press `⌘Y` or use the preview control for a selected item.

DroidBridge can provide native Quick Look for Mac files and an in-app preview for supported Android images, PDFs, videos, audio, code, and text files. Very large files or unsupported formats may not be previewable.

### Monitor and control transfers

Open or close the transfer drawer with `⌘J`. The drawer can show:

- Source and destination.
- Transfer state.
- Live and average speed.
- Estimated remaining time.
- Retry/cancel controls.
- Reveal in Finder for completed local destinations.

Use **Cancel All Transfers** if you need to stop the active queue.

### Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘O` | Send Files from Mac / open file picker |
| `⌘Y` | Preview selected file |
| `⌘D` | Download selected Android items to a chosen folder |
| `⌘Shift-→` | Send selected Mac items to Android |
| `⌘Shift-←` | Pull selected Android items to the current Mac folder |
| `⌘Shift-N` | New folder on Mac |
| `⌘Option-N` | New folder on Android |
| `⌘J` | Toggle transfer queue |
| `⌘R` | Refresh both panes |
| `⌘Shift-.` | Toggle hidden files |
| `⌘Control-S` | Toggle sidebar |

## Transfer settings

If the Settings popover is present in the app, available speed/compression modes may include:

- **Smart (Recommended)**: avoids compression for media/archive-like files and compresses other suitable data.
- **Fastest Uncompressed (`-Z`)**: minimizes compression CPU work, useful for already-compressed video, archives, and ISO files.
- **Compress Small Files (`-z lz4`)**: can help with many compressible small files over slower connections.

Actual speed depends on the USB cable, Mac and Android USB controllers, phone storage, and Android storage implementation.

- A certified USB 3 cable and USB 3 port/device support can be much faster than USB 2.
- Some charging cables only carry power and do not support data.
- Internal Android storage and macOS APFS/APFS-style storage do not impose DroidBridge's 4 GB application limit.
- Some removable FAT32 media can still have its own 4 GB file-size limit.
- A wired USB connection is used; wireless ADB is not the primary DroidBridge workflow.

## Troubleshooting

### Phone does not appear

- Unlock the Android device.
- Approve the USB debugging prompt.
- Try a different USB cable known to support data.
- Try another USB port or USB-C adapter.
- Reconnect the cable and click Refresh.
- In Android developer options, revoke or reset USB debugging authorization and then reconnect if previous authorization is stale.
- On Android, confirm **USB debugging** is enabled.
- In DroidBridge, use **Restart ADB** or the equivalent Settings control.

### “Awaiting authorization” or “Unauthorized”

- Unlock the phone.
- Look for the “Allow USB debugging?” prompt.
- Approve the computer fingerprint.
- Optionally select **Always allow from this computer** for a trusted Mac.
- If the prompt is hidden, pull down notifications or disconnect/reconnect USB.

### “Device offline”

- Unplug and reconnect the cable.
- Unlock the phone.
- Restart ADB from DroidBridge settings.
- Revoke the USB authorization in Android Developer options and reconnect.

### No `adb` binary found

Install Android Platform Tools:

```bash
brew install --cask android-platform-tools
adb version
```

Then relaunch DroidBridge. If needed, add the SDK/platform-tools location to `PATH` or set `ANDROID_HOME`.

### macOS cannot open the app

- Confirm the DMG matches the Mac's architecture.
- Confirm the download finished and is not from an untrusted source.
- Follow the Gatekeeper section above.
- For a developer build, right-click **DroidBridge.app** and choose **Open**.
- For an official signed/notarized release, remove an old copy from Applications before retrying, then open the new DMG.

### Transfers are slow

- Use a USB 3-compatible cable and port.
- Confirm Android and Mac are negotiating USB 3 rather than USB 2.
- Avoid low-quality hubs and cable adapters.
- Try the app's compression/speed mode appropriate to your files.
- USB throughput can be limited by phone storage, cable, controller, or other system activity.

### macOS asks for folder permissions

Approve the permission in System Settings if macOS requests access for a destination or Files & Folders operation. If access was denied, open **System Settings → Privacy & Security → Files and Folders** and enable DroidBridge for the relevant location.

## Privacy

DroidBridge operates locally and does not require an account. It does not include an application cloud upload or analytics workflow in the project. Packaged releases use the local ADB server (normally `127.0.0.1:5037`) and communicate with the connected Android device over USB.

See [SECURITY.md](SECURITY.md) for the project's privacy and security policy.

## Build from source

### Requirements

- macOS 14 or newer.
- Swift 5.10 or newer; Xcode Command Line Tools are sufficient for SwiftPM builds.
- Android Platform Tools/`adb` for real-device transfers and packaging.

Install Platform Tools with Homebrew:

```bash
brew install --cask android-platform-tools
```

Clone the repository:

```bash
git clone https://github.com/S-Mauryaa/DroidBridge.git
cd DroidBridge
```

Run tests:

```bash
swift test
```

Build a release binary:

```bash
swift build -c release
```

Create the app bundle and DMG:

```bash
./Scripts/package_app.sh
```

The packaging script writes:

- `dist/DroidBridge.app`
- `dist/DroidBridge-1.0.0.dmg`

The script also:

- builds with SwiftPM;
- embeds an available `adb` binary;
- generates the app icon;
- creates `Contents/Info.plist`;
- ad‑hoc signs the app and bundle;
- creates a drag-to-Applications DMG.

The resulting app/DMG are developer builds. `dist/` is ignored by Git; the repository-hosted download copy is kept separately under `downloads/`.

## Publish source and the direct DMG on GitHub

### Push source with Git

Create an empty public repository on GitHub, then from this repository:

```bash
cd DroidBridge
git remote add origin https://github.com/S-Mauryaa/DroidBridge.git
git branch -M main
git push -u origin main
```

If `origin` already exists:

```bash
git remote set-url origin https://github.com/S-Mauryaa/DroidBridge.git
git push -u origin main
```

### Update the repository-hosted DMG

Build and checksum the DMG:

```bash
./Scripts/package_app.sh
shasum -a 256 dist/DroidBridge-1.0.0.dmg
```

Copy the tested DMG to the direct-download directory and commit/push it:

```bash
cp dist/DroidBridge-1.0.0.dmg downloads/DroidBridge-1.0.0.dmg
git add README.md downloads/DroidBridge-1.0.0.dmg
git commit -m "Update DroidBridge 1.0.0 download"
git push
```

The README direct link points to `downloads/DroidBridge-1.0.0.dmg` on `main`.

GitHub Releases are also useful but optional. To publish a release, open `https://github.com/S-Mauryaa/DroidBridge/releases`, choose **Draft a new release**, create a tag such as `v1.0.0`, upload the DMG as a release asset, and publish it. If Releases is not visible for an older/empty repository, open the Releases URL directly and publish at least one release.

For Apple Silicon and Intel releases, provide separate architecture-labeled DMGs or a tested universal DMG. The README should not promise Intel support unless an Intel/universal build has been tested.

For public distribution without warning workarounds, sign with an Apple Developer ID and notarize/staple the app and DMG using `codesign`, `xcrun notarytool`, and `xcrun stapler`.

## Screenshots

### Dual-pane file browser — dark mode

![DroidBridge dual-pane dark mode](docs/assets/dual-pane-dark.png)

### Dual-pane file browser — light mode

![DroidBridge dual-pane light mode](docs/assets/dual-pane-light.png)

### USB connection/onboarding

![DroidBridge onboarding](docs/assets/onboarding-dark.png)

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License and third-party software

- DroidBridge: [MIT License](LICENSE).
- Packaged releases can bundle Google's unmodified `adb` binary from Android Platform Tools under the Apache License 2.0. See [NOTICE](NOTICE).
