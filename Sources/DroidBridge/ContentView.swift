import SwiftUI
import DroidBridgeCore

struct ContentView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    if viewModel.showSidebar {
                        DeviceSidebarView(viewModel: viewModel)
                            .frame(width: 244)
                        Divider().overlay(DroidTheme.dividerLine)
                    }

                    HSplitView {
                        FilePaneView(
                            viewModel: viewModel,
                            pane: viewModel.macPane,
                            title: "Mac",
                            subtitle: viewModel.macPane.currentPath.replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                            accent: DroidTheme.macBlue,
                            headerSymbol: "laptopcomputer",
                            onNavigate: { viewModel.navigateMac(to: $0) },
                            onBack: { viewModel.macGoBack() },
                            onForward: { viewModel.macGoForward() },
                            onUp: { viewModel.macGoUp() },
                            onRefresh: { viewModel.refreshMacPane() },
                            onTransferSelected: { viewModel.sendSelectedToAndroid() }
                        )
                        .frame(minWidth: 340, idealWidth: 460)

                        Group {
                            if viewModel.isDeviceReady {
                                FilePaneView(
                                    viewModel: viewModel,
                                    pane: viewModel.androidPane,
                                    title: viewModel.selectedDevice?.displayName ?? "Android",
                                    subtitle: androidSubtitle,
                                    accent: DroidTheme.androidGreen,
                                    headerSymbol: "smartphone",
                                    onNavigate: { viewModel.navigateAndroid(to: $0) },
                                    onBack: { viewModel.androidGoBack() },
                                    onForward: { viewModel.androidGoForward() },
                                    onUp: { viewModel.androidGoUp() },
                                    onRefresh: { viewModel.refreshAndroidPane() },
                                    onTransferSelected: { viewModel.downloadSelectedAskingLocation() }
                                )
                            } else {
                                OnboardingView(viewModel: viewModel)
                            }
                        }
                        .frame(minWidth: 380, idealWidth: 520)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(DroidTheme.canvasBackground)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                TransferDrawerView(viewModel: viewModel, manager: viewModel.transferManager)
            }
            .background(DroidTheme.canvasBackground)

            if let toast = viewModel.toast {
                toastBanner(toast)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        viewModel.showSidebar.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                }
                .help("Toggle Sidebar")

                deviceStatusPill
            }

            ToolbarItemGroup(placement: .principal) {
                Button {
                    viewModel.previewSelected()
                } label: {
                    Label("Preview", systemImage: "eye")
                }
                .disabled(viewModel.macPane.selectedIDs.isEmpty && viewModel.androidPane.selectedIDs.isEmpty)
                .help("Preview selected file (Space)")

                if viewModel.isDeviceReady {
                    Button {
                        viewModel.sendSelectedToAndroid()
                    } label: {
                        Label("Send to Phone", systemImage: "arrow.right")
                    }
                    .disabled(viewModel.macPane.selectedIDs.isEmpty)
                    .help("Send selected Mac files to current Android folder")

                    Button {
                        viewModel.downloadSelectedAskingLocation()
                    } label: {
                        Label("Download To…", systemImage: "arrow.down.circle")
                    }
                    .disabled(viewModel.androidPane.selectedIDs.isEmpty)
                    .help("Choose where on your Mac to save selected Android files (⌘D)")

                    Button {
                        viewModel.chooseAndSendFilesFromMac()
                    } label: {
                        Label("Add Files…", systemImage: "plus")
                    }
                    .help("Pick files or folders from Mac to send to Android")
                }
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        viewModel.showTransferDrawer.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: viewModel.transferManager.isTransferring ? "arrow.up.arrow.down.circle.fill" : "arrow.up.arrow.down.circle")
                            .foregroundStyle(viewModel.transferManager.isTransferring ? DroidTheme.androidGreen : .primary)
                        if !viewModel.transferManager.activeJobs.isEmpty {
                            Text("\(viewModel.transferManager.activeJobs.count)")
                                .font(.system(size: 11, weight: .bold).monospacedDigit())
                        }
                    }
                }
                .help("Toggle Transfer Queue (⌘J)")

                Button {
                    viewModel.showSettingsPopover.toggle()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .help("Transfer Settings (Speed mode, conflicts, hidden files)")
                .popover(isPresented: $viewModel.showSettingsPopover, arrowEdge: .bottom) {
                    SettingsPopoverView(viewModel: viewModel)
                }

                Button {
                    viewModel.refreshAll()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh Both Panes (⌘R)")
            }
        }
        .sheet(item: $viewModel.activeDialog) { dialog in
            DialogSheetView(viewModel: viewModel, dialog: dialog)
        }
        .sheet(item: $viewModel.activePreview) { previewState in
            AndroidPreviewSheet(viewModel: viewModel, state: previewState)
        }
        .frame(minWidth: 980, minHeight: 640)
    }

    private var androidSubtitle: String {
        let base = viewModel.androidPane.currentPath
            .replacingOccurrences(of: "/storage/emulated/0", with: "Internal")
        if let ver = viewModel.selectedDevice?.androidVersion {
            return "Android \(ver) · \(base)"
        }
        return base
    }

    private var deviceStatusPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusDotColor)
                .frame(width: 7, height: 7)
            Text(statusText)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(statusDotColor.opacity(0.13))
                .overlay(Capsule().strokeBorder(statusDotColor.opacity(0.28), lineWidth: 1))
        )
    }

    private var statusDotColor: Color {
        guard let dev = viewModel.selectedDevice else { return .secondary }
        switch dev.state {
        case .device: return DroidTheme.androidGreen
        case .unauthorized: return .orange
        case .offline: return .red
        default: return .secondary
        }
    }

    private var statusText: String {
        guard let dev = viewModel.selectedDevice else { return "Waiting for USB" }
        return dev.state.isReady ? dev.displayName : dev.state.displayTitle
    }

    private func toastBanner(_ toast: ToastMessage) -> some View {
        let color: Color
        let icon: String
        switch toast.style {
        case .success:
            color = DroidTheme.androidGreen
            icon = "checkmark.circle.fill"
        case .info:
            color = DroidTheme.macBlue
            icon = "info.circle.fill"
        case .error:
            color = .red
            icon = "exclamationmark.triangle.fill"
        }

        return HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(toast.text)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            Capsule()
                .fill(DroidTheme.elevatedCard)
                .shadow(color: .black.opacity(0.22), radius: 12, x: 0, y: 4)
                .overlay(Capsule().strokeBorder(color.opacity(0.35), lineWidth: 1))
        )
    }
}
