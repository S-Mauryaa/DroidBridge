import SwiftUI
import DroidBridgeCore

/// Isolated self-contained pulse dots so animations NEVER repaint or flicker the parent card/background.
private struct BridgePulseDots: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.45)) { context in
            let step = Int(context.date.timeIntervalSinceReferenceDate / 0.45) % 4
            HStack(spacing: 6) {
                ForEach(0..<4, id: \.self) { idx in
                    let isActive = (idx == step)
                    let isNeighbor = (abs(idx - step) == 1)
                    Circle()
                        .fill(idx < 2 ? DroidTheme.macBlue : DroidTheme.androidGreen)
                        .frame(width: isActive ? 8 : 6, height: isActive ? 8 : 6)
                        .opacity(isActive ? 1.0 : (isNeighbor ? 0.55 : 0.22))
                }
            }
            .frame(width: 58, height: 18)
        }
    }
}

private struct ListeningDot: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.9)) { context in
            let bright = Int(context.date.timeIntervalSinceReferenceDate / 0.9).isMultiple(of: 2)
            Circle()
                .fill(DroidTheme.androidGreen)
                .frame(width: 8, height: 8)
                .opacity(bright ? 1.0 : 0.35)
                .frame(width: 10, height: 10)
        }
    }
}

struct OnboardingView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ZStack {
            // Solid opaque non-animated canvas eliminates the black flickering box artifact completely.
            DroidTheme.canvasBackground

            // Soft static ambient radial glow (no animation = zero Core Animation flicker!)
            RadialGradient(
                colors: [
                    DroidTheme.androidGreen.opacity(0.08),
                    DroidTheme.macBlue.opacity(0.04),
                    Color.clear
                ],
                center: .init(x: 0.5, y: 0.26),
                startRadius: 20,
                endRadius: 360
            )
            .allowsHitTesting(false)

            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 28)
                    if !viewModel.adbAvailable {
                        missingADBCustomView
                    } else if let device = viewModel.selectedDevice {
                        devicePendingView(device)
                    } else {
                        waitingForDeviceView
                    }
                    Spacer(minLength: 28)
                }
                .frame(maxWidth: .infinity, minHeight: 520)
                .padding(.horizontal, 28)
            }
        }
        .clipped()
    }

    private var waitingForDeviceView: some View {
        VStack(spacing: 24) {
            // Clean USB Bridge visual
            HStack(spacing: 18) {
                iconBadge(symbol: "laptopcomputer", color: DroidTheme.macBlue, label: "Mac")
                BridgePulseDots()
                iconBadge(symbol: "smartphone", color: DroidTheme.androidGreen, label: "Android")
            }

            VStack(spacing: 8) {
                Text("Connect Your Android Phone")
                    .font(.system(size: 23, weight: .bold))
                Text("Plug in via USB to browse folders, preview files, and drag & drop at full speed with no size limit.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 420)
            }

            VStack(alignment: .leading, spacing: 14) {
                stepRow(
                    number: "1",
                    title: "Enable Developer Options",
                    detail: "Settings → About phone → tap Build number 7 times."
                )
                Divider().overlay(DroidTheme.dividerLine)
                stepRow(
                    number: "2",
                    title: "Turn on USB Debugging",
                    detail: "Settings → System → Developer options → USB debugging."
                )
                Divider().overlay(DroidTheme.dividerLine)
                stepRow(
                    number: "3",
                    title: "Connect & Tap Allow",
                    detail: "Plug in your phone and choose Allow on the trust prompt."
                )
            }
            .padding(20)
            .frame(maxWidth: 450, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(DroidTheme.elevatedCard)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(DroidTheme.borderSubtle, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.14), radius: 14, x: 0, y: 6)
            )

            // USB 3 Speed Tip
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "bolt.fill")
                    .foregroundStyle(.orange)
                    .font(.system(size: 13, weight: .bold))
                Text("Use a **USB 3.x data cable** for 200–500+ MB/s speeds instead of a charge-only cable.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: 450)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.orange.opacity(0.09))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.orange.opacity(0.24), lineWidth: 1)
                    )
            )

            HStack(spacing: 12) {
                HStack(spacing: 7) {
                    ListeningDot()
                    Text("Listening for USB devices…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Button {
                    viewModel.refreshDevicesNow()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .controlSize(.small)
            }
        }
    }

    private func devicePendingView(_ device: DeviceInfo) -> some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill((device.state == .unauthorized ? Color.orange : Color.red).opacity(0.15))
                    .frame(width: 84, height: 84)
                Image(systemName: device.state == .unauthorized ? "lock.shield.fill" : "cable.connector.slash")
                    .font(.system(size: 36))
                    .foregroundStyle(device.state == .unauthorized ? .orange : .red)
            }

            VStack(spacing: 8) {
                Text(device.state == .unauthorized ? "Unlock & Allow USB Debugging" : "Device is Offline")
                    .font(.system(size: 21, weight: .bold))
                Text(device.displayName)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(
                    device.state == .unauthorized
                        ? "Unlock your phone screen and tap “Allow” (optionally check “Always allow from this computer”)."
                        : "Unplug and reconnect your USB cable, or restart the ADB daemon below."
                )
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 400)
            }

            HStack(spacing: 10) {
                Button("Restart ADB") {
                    viewModel.restartADBServer()
                }
                Button("Check Again") {
                    viewModel.refreshDevicesNow()
                }
                .buttonStyle(.borderedProminent)
                .tint(DroidTheme.androidGreen)
            }
        }
    }

    private var missingADBCustomView: some View {
        VStack(spacing: 18) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 42))
                .foregroundStyle(.orange)
            Text("ADB Not Found")
                .font(.system(size: 21, weight: .bold))
            Text("DroidBridge needs the Android Debug Bridge (adb). Install it with Homebrew:\nbrew install --cask android-platform-tools")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Button("Retry") {
                viewModel.restartADBServer()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func iconBadge(symbol: String, color: Color, label: String) -> some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(color.opacity(0.14))
                    .frame(width: 72, height: 72)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(color.opacity(0.32), lineWidth: 1.2)
                    )
                    .shadow(color: color.opacity(0.22), radius: 12, x: 0, y: 4)
                Image(systemName: symbol)
                    .font(.system(size: 32, weight: .medium))
                    .foregroundStyle(color)
            }
            Text(label)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }

    private func stepRow(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(DroidTheme.androidGreen))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
