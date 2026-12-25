import SwiftUI
import AppKit
import DroidBridgeCore

@main
struct DroidBridgeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup("DroidBridge") {
            ContentView(viewModel: viewModel)
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                    viewModel.start()
                }
                .onDisappear {
                    viewModel.stop()
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1240, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Send Files from Mac…") {
                    viewModel.chooseAndSendFilesFromMac()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Button("New Folder on Mac…") {
                    viewModel.promptNewFolder(location: .mac)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Button("New Folder on Android…") {
                    viewModel.promptNewFolder(location: .android)
                }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(!viewModel.isDeviceReady)
            }

            CommandMenu("Transfer") {
                Button("Send Selected to Android") {
                    viewModel.sendSelectedToAndroid()
                }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .shift])
                .disabled(!viewModel.isDeviceReady || viewModel.macPane.selectedIDs.isEmpty)

                Button("Pull Selected to Mac") {
                    viewModel.pullSelectedToMac()
                }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .shift])
                .disabled(!viewModel.isDeviceReady || viewModel.androidPane.selectedIDs.isEmpty)

                Button("Download Selected To…") {
                    viewModel.downloadSelectedAskingLocation()
                }
                .keyboardShortcut("d", modifiers: [.command])
                .disabled(!viewModel.isDeviceReady || viewModel.androidPane.selectedIDs.isEmpty)

                Button("Preview Selected") {
                    viewModel.previewSelected()
                }
                .keyboardShortcut("y", modifiers: [.command])
                .disabled(viewModel.macPane.selectedIDs.isEmpty && viewModel.androidPane.selectedIDs.isEmpty)

                Divider()

                Button("Toggle Transfer Queue") {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        viewModel.showTransferDrawer.toggle()
                    }
                }
                .keyboardShortcut("j", modifiers: [.command])

                Button("Cancel All Transfers") {
                    viewModel.transferManager.cancelAll()
                }
                .disabled(!viewModel.transferManager.isTransferring)
            }

            CommandMenu("View") {
                Button("Refresh Both Panes") {
                    viewModel.refreshAll()
                }
                .keyboardShortcut("r", modifiers: [.command])

                Button(viewModel.showHiddenFiles ? "Hide Hidden Files" : "Show Hidden Files") {
                    viewModel.showHiddenFiles.toggle()
                }
                .keyboardShortcut(".", modifiers: [.command, .shift])

                Button(viewModel.showSidebar ? "Hide Sidebar" : "Show Sidebar") {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        viewModel.showSidebar.toggle()
                    }
                }
                .keyboardShortcut("s", modifiers: [.command, .control])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
