import SwiftUI
import DroidBridgeCore

struct DeviceSidebarView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                deviceCardSection

                bookmarkSection(
                    title: "ANDROID FOLDERS",
                    items: viewModel.androidBookmarks,
                    activePath: viewModel.androidPane.currentPath,
                    accent: DroidTheme.androidGreen,
                    disabled: !viewModel.isDeviceReady
                ) { bookmark in
                    viewModel.navigateAndroid(to: bookmark.path)
                }

                bookmarkSection(
                    title: "MAC FOLDERS",
                    items: viewModel.macBookmarks,
                    activePath: viewModel.macPane.currentPath,
                    accent: DroidTheme.macBlue,
                    disabled: false
                ) { bookmark in
                    viewModel.navigateMac(to: bookmark.path)
                }

                if let macStorage = viewModel.macStorage {
                    storageFooterCard(title: "Macintosh HD", info: macStorage, accent: DroidTheme.macBlue)
                }
            }
            .padding(12)
        }
        .background(DroidTheme.sidebarBackground)
    }

    @ViewBuilder
    private var deviceCardSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("DEVICE")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.6)
                Spacer()
                if viewModel.devices.count > 1 {
                    Menu {
                        ForEach(viewModel.devices) { dev in
                            Button {
                                viewModel.selectDevice(dev.serial)
                            } label: {
                                Label(dev.displayName, systemImage: dev.serial == viewModel.selectedDevice?.serial ? "checkmark" : "smartphone")
                            }
                        }
                    } label: {
                        Text("Switch")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }
            .padding(.horizontal, 4)

            if let device = viewModel.selectedDevice {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(deviceStatusColor(device).opacity(0.15))
                                .frame(width: 38, height: 38)
                            Image(systemName: "smartphone")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(deviceStatusColor(device))
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.displayName)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(deviceStatusColor(device))
                                    .frame(width: 6, height: 6)
                                if let ver = device.androidVersion {
                                    Text("Android \(ver)")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text(device.state.displayTitle)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    if device.state.isReady {
                        // Capability pills
                        HStack(spacing: 4) {
                            capabilityPill(device.isWireless ? "Wi-Fi" : "USB", icon: device.isWireless ? "wifi" : "cable.connector", color: DroidTheme.macBlue)
                            capabilityPill("No limit", icon: "infinity", color: DroidTheme.androidGreen)
                            if device.supportsDelayedAck {
                                capabilityPill("Turbo", icon: "bolt.fill", color: .orange)
                            }
                        }

                        if let storage = device.storage {
                            VStack(alignment: .leading, spacing: 4) {
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(Color.primary.opacity(0.1))
                                        Capsule()
                                            .fill(DroidTheme.storageColor(for: storage.usedFraction))
                                            .frame(width: max(4, geo.size.width * storage.usedFraction))
                                    }
                                }
                                .frame(height: 5)

                                HStack {
                                    Text("\(DroidFormatters.byteSize(storage.availableBytes)) free")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text("of \(DroidFormatters.byteSize(storage.totalBytes))")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(DroidTheme.elevatedCard)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(deviceStatusColor(device).opacity(0.32), lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.08), radius: 6, x: 0, y: 2)
                )
            } else {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.secondary.opacity(0.12))
                            .frame(width: 34, height: 34)
                        Image(systemName: "cable.connector")
                            .font(.system(size: 15))
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("No Phone Linked")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Plug in via USB")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(DroidTheme.elevatedCard)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(DroidTheme.borderSubtle, style: StrokeStyle(lineWidth: 1, dash: [4]))
                        )
                )
            }
        }
    }

    private func bookmarkSection(
        title: String,
        items: [BookmarkItem],
        activePath: String,
        accent: Color,
        disabled: Bool,
        action: @escaping (BookmarkItem) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.6)
                .padding(.horizontal, 6)
                .padding(.bottom, 3)

            ForEach(items) { item in
                let isSelected = !disabled && POSIXPath.normalize(activePath) == POSIXPath.normalize(item.path)
                Button {
                    action(item)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: item.systemImage)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(isSelected ? accent : .secondary)
                            .frame(width: 16)
                        Text(item.title)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(disabled ? .tertiary : .primary)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5.5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isSelected ? accent.opacity(0.14) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(disabled)
            }
        }
    }

    private func storageFooterCard(title: String, info: StorageInfo, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 11))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule()
                        .fill(accent.opacity(0.85))
                        .frame(width: max(4, geo.size.width * info.usedFraction))
                }
            }
            .frame(height: 4)
            HStack {
                Text("\(DroidFormatters.byteSize(info.availableBytes)) free")
                    .font(.system(size: 10, weight: .medium))
                Spacer()
                Text(DroidFormatters.byteSize(info.totalBytes))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(DroidTheme.elevatedCard)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(DroidTheme.borderSubtle, lineWidth: 1)
                )
        )
    }

    private func capabilityPill(_ label: String, icon: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 8.5, weight: .bold))
            Text(label)
                .font(.system(size: 9.5, weight: .semibold))
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .foregroundStyle(color)
        .padding(.horizontal, 6)
        .padding(.vertical, 2.5)
        .background(Capsule().fill(color.opacity(0.14)))
    }

    private func deviceStatusColor(_ device: DeviceInfo) -> Color {
        switch device.state {
        case .device: return DroidTheme.androidGreen
        case .unauthorized: return .orange
        case .offline: return .red
        default: return .secondary
        }
    }
}
