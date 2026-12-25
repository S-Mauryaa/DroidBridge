import Foundation
import SwiftUI
import AppKit
import Combine
import DroidBridgeCore

@MainActor
final class PaneState: ObservableObject {
    let location: FileLocation
    @Published var currentPath: String
    @Published var items: [FileItem] = []
    @Published var selectedIDs: Set<String> = []
    @Published var lastClickedID: String?
    @Published var searchText: String = ""
    @Published var sortField: SortField = .name
    @Published var sortAscending: Bool = true
    @Published var viewMode: ViewMode = .list
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    @Published var backStack: [String] = []
    @Published var forwardStack: [String] = []
    @Published var isTargetedForDrop: Bool = false
    @Published var hoveredRowID: String?
    @Published var hoveredFolderDropID: String?
    @Published var showSearchField: Bool = false
    // Finder-style rubber-band marquee selection state
    @Published var itemFrames: [String: CGRect] = [:]
    @Published var marqueeStart: CGPoint?
    @Published var marqueeCurrent: CGPoint?
    var marqueeBaseSelection: Set<String> = []

    var marqueeRect: CGRect? {
        guard let s = marqueeStart, let c = marqueeCurrent else { return nil }
        return CGRect(
            x: min(s.x, c.x),
            y: min(s.y, c.y),
            width: abs(c.x - s.x),
            height: abs(c.y - s.y)
        )
    }

    func selectAll(showHidden: Bool) {
        selectedIDs = Set(displayedItems(showHidden: showHidden).map(\.id))
    }

    func updateMarqueeSelection(current: CGPoint, additive: Bool) {
        guard marqueeStart != nil else { return }
        marqueeCurrent = current
        guard let rect = marqueeRect, (rect.width > 4 || rect.height > 4) else { return }
        var hits = Set<String>()
        for (id, frame) in itemFrames where frame.intersects(rect) {
            hits.insert(id)
        }
        selectedIDs = additive ? marqueeBaseSelection.union(hits) : hits
    }

    func endMarqueeSelection() {
        marqueeStart = nil
        marqueeCurrent = nil
        marqueeBaseSelection = []
    }

    init(location: FileLocation, initialPath: String) {
        self.location = location
        self.currentPath = POSIXPath.normalize(initialPath)
    }

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }
    var canGoUp: Bool { currentPath != "/" }

    func displayedItems(showHidden: Bool) -> [FileItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = items.filter { item in
            if !showHidden && item.isHidden { return false }
            if !query.isEmpty && !item.name.lowercased().contains(query) { return false }
            return true
        }
        return filtered.sortedItems(by: sortField, ascending: sortAscending)
    }

    func selectedItems(showHidden: Bool) -> [FileItem] {
        let visible = displayedItems(showHidden: showHidden)
        return visible.filter { selectedIDs.contains($0.id) }
    }

    func handleClick(on item: FileItem, modifiers: NSEvent.ModifierFlags, showHidden: Bool) {
        let visible = displayedItems(showHidden: showHidden)
        if modifiers.contains(.shift), let anchorID = lastClickedID,
           let startIdx = visible.firstIndex(where: { $0.id == anchorID }),
           let endIdx = visible.firstIndex(where: { $0.id == item.id }) {
            let range = min(startIdx, endIdx)...max(startIdx, endIdx)
            selectedIDs = Set(visible[range].map(\.id))
        } else if modifiers.contains(.command) {
            if selectedIDs.contains(item.id) {
                selectedIDs.remove(item.id)
            } else {
                selectedIDs.insert(item.id)
            }
            lastClickedID = item.id
        } else {
            selectedIDs = [item.id]
            lastClickedID = item.id
        }
    }

    func toggleSort(_ field: SortField) {
        if sortField == field {
            sortAscending.toggle()
        } else {
            sortField = field
            sortAscending = (field == .name || field == .kind)
        }
    }
}

struct PendingDialog: Identifiable {
    enum Kind {
        case newFolder(location: FileLocation, parentPath: String)
        case rename(item: FileItem)
        case delete(items: [FileItem])
    }
    let id = UUID()
    let kind: Kind
}

struct ToastMessage: Identifiable, Equatable {
    enum Style { case success, info, error }
    let id = UUID()
    let text: String
    let style: Style
}

@MainActor
final class AppViewModel: ObservableObject {
    static let defaultAndroidRoot = "/storage/emulated/0"

    // Services
    let adbClient: ADBSocketClient
    let adbRunner: ADBProcessRunner
    let localService: LocalFileService
    let transferManager: TransferManager

    // Device state
    @Published var devices: [DeviceInfo] = []
    @Published var selectedDeviceSerial: String?
    @Published var adbAvailable: Bool = true
    @Published var adbServerStatus: String = "Starting ADB…"
    @Published var isStartingADB: Bool = false

    // Panes
    @Published var macPane: PaneState
    @Published var androidPane: PaneState
    @Published var macStorage: StorageInfo?

    // UI Preferences
    @Published var showSidebar: Bool = true
    @Published var showTransferDrawer: Bool = false
    @Published var showSettingsPopover: Bool = false
    @Published var showHiddenFiles: Bool = false {
        didSet { UserDefaults.standard.set(showHiddenFiles, forKey: "db.showHidden") }
    }
    @Published var speedMode: TransferSpeedMode = .autoSmart {
        didSet { UserDefaults.standard.set(speedMode.rawValue, forKey: "db.speedMode") }
    }
    @Published var conflictPolicy: TransferConflictPolicy = .overwrite {
        didSet { UserDefaults.standard.set(conflictPolicy.rawValue, forKey: "db.conflictPolicy") }
    }
    @Published var preserveTimestamps: Bool = true {
        didSet { UserDefaults.standard.set(preserveTimestamps, forKey: "db.preserveTimestamps") }
    }
    @Published var syncOnlyChanged: Bool = false {
        didSet { UserDefaults.standard.set(syncOnlyChanged, forKey: "db.syncOnlyChanged") }
    }

    // Dialogs & feedback
    @Published var activeDialog: PendingDialog?
    @Published var activePreview: AndroidPreviewState?
    @Published var toast: ToastMessage?
    @Published var activeDragPayloads: [DragPayloadItem] = []

    private var deviceTrackTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []
    private var toastDismissTask: Task<Void, Never>?
    private var androidRootPath: String = defaultAndroidRoot
    private var lastLoadedSerial: String?

    init() {
        let port = ADBLocator.serverPort()
        self.adbClient = ADBSocketClient(port: port)
        self.adbRunner = ADBProcessRunner(serverPort: port)
        self.localService = LocalFileService()
        self.transferManager = TransferManager(executor: adbRunner)

        let downloadsPath = (NSHomeDirectory() as NSString).appendingPathComponent("Downloads")
        let initialMac = FileManager.default.fileExists(atPath: downloadsPath) ? downloadsPath : NSHomeDirectory()
        self.macPane = PaneState(location: .mac, initialPath: initialMac)
        self.androidPane = PaneState(location: .android, initialPath: Self.defaultAndroidRoot)

        // Restore persisted prefs
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "db.showHidden") != nil {
            self.showHiddenFiles = defaults.bool(forKey: "db.showHidden")
        }
        if let rawSpeed = defaults.string(forKey: "db.speedMode"),
           let mode = TransferSpeedMode(rawValue: rawSpeed) {
            self.speedMode = mode
        }
        if let rawConflict = defaults.string(forKey: "db.conflictPolicy"),
           let policy = TransferConflictPolicy(rawValue: rawConflict) {
            self.conflictPolicy = policy
        }
        if defaults.object(forKey: "db.preserveTimestamps") != nil {
            self.preserveTimestamps = defaults.bool(forKey: "db.preserveTimestamps")
        }
        if defaults.object(forKey: "db.syncOnlyChanged") != nil {
            self.syncOnlyChanged = defaults.bool(forKey: "db.syncOnlyChanged")
        }

        // Propagate nested ObservableObject changes cleanly
        macPane.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        androidPane.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        transferManager.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        transferManager.onJobCompleted = { [weak self] job in
            guard let self else { return }
            self.showToast("\(job.itemName) transferred at \(DroidFormatters.speed(job.averageBytesPerSecond))", style: .success)
            if job.direction == .toAndroid {
                self.refreshAndroidPane()
                self.refreshDeviceMetadata()
            } else {
                self.refreshMacPane()
                self.refreshMacStorage()
            }
        }
    }

    var selectedDevice: DeviceInfo? {
        if let serial = selectedDeviceSerial,
           let match = devices.first(where: { $0.serial == serial }) {
            return match
        }
        return devices.first
    }

    var isDeviceReady: Bool {
        selectedDevice?.state.isReady ?? false
    }

    var macBookmarks: [BookmarkItem] {
        let home = NSHomeDirectory()
        return [
            BookmarkItem(title: "Home", path: home, systemImage: "house.fill", location: .mac),
            BookmarkItem(title: "Desktop", path: "\(home)/Desktop", systemImage: "menubar.dock.rectangle", location: .mac),
            BookmarkItem(title: "Downloads", path: "\(home)/Downloads", systemImage: "arrow.down.circle.fill", location: .mac),
            BookmarkItem(title: "Documents", path: "\(home)/Documents", systemImage: "doc.text.fill", location: .mac),
            BookmarkItem(title: "Movies", path: "\(home)/Movies", systemImage: "film.fill", location: .mac),
            BookmarkItem(title: "Pictures", path: "\(home)/Pictures", systemImage: "photo.on.rectangle", location: .mac)
        ]
    }

    var androidBookmarks: [BookmarkItem] {
        let root = androidRootPath
        return [
            BookmarkItem(title: "Internal Storage", path: root, systemImage: "internaldrive.fill", location: .android),
            BookmarkItem(title: "DCIM", path: "\(root)/DCIM", systemImage: "camera.fill", location: .android),
            BookmarkItem(title: "Camera", path: "\(root)/DCIM/Camera", systemImage: "camera.aperture", location: .android),
            BookmarkItem(title: "Download", path: "\(root)/Download", systemImage: "arrow.down.circle.fill", location: .android),
            BookmarkItem(title: "Movies", path: "\(root)/Movies", systemImage: "film.fill", location: .android),
            BookmarkItem(title: "Music", path: "\(root)/Music", systemImage: "music.note", location: .android),
            BookmarkItem(title: "Pictures", path: "\(root)/Pictures", systemImage: "photo.on.rectangle", location: .android),
            BookmarkItem(title: "Documents", path: "\(root)/Documents", systemImage: "doc.text.fill", location: .android)
        ]
    }

    // MARK: - Lifecycle

    func start() {
        adbAvailable = adbRunner.adbPath != nil || adbClient.isServerReachable()
        refreshMacPane()
        refreshMacStorage()
        startDeviceTracking()
    }

    func stop() {
        deviceTrackTask?.cancel()
        deviceTrackTask = nil
    }

    func startDeviceTracking() {
        deviceTrackTask?.cancel()
        deviceTrackTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                if !self.adbClient.isServerReachable() {
                    if self.adbClient.port == 5037 {
                        await self.ensureADBServerRunning()
                    } else {
                        self.adbServerStatus = "Waiting for ADB on port \(self.adbClient.port)…"
                        try? await Task.sleep(nanoseconds: 1_000_000_000)
                        continue
                    }
                }

                self.adbServerStatus = "ADB Ready"
                self.adbAvailable = true

                do {
                    for try await deviceList in self.adbClient.trackDevices() {
                        if Task.isCancelled { break }
                        await self.handleDeviceListUpdate(deviceList)
                    }
                } catch {
                    if Task.isCancelled { break }
                    self.adbServerStatus = "Reconnecting to ADB…"
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                }
            }
        }
    }

    func ensureADBServerRunning() async {
        guard !isStartingADB else { return }
        isStartingADB = true
        adbServerStatus = "Starting ADB daemon…"
        let runner = self.adbRunner
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            Result { try runner.startServer() }
        }.value
        isStartingADB = false
        switch result {
        case .success:
            adbAvailable = true
            adbServerStatus = "ADB Ready"
        case .failure(let err):
            if adbRunner.adbPath == nil {
                adbAvailable = false
            }
            adbServerStatus = err.localizedDescription
        }
    }

    func restartADBServer() {
        Task {
            await ensureADBServerRunning()
            refreshDevicesNow()
        }
    }

    func refreshDevicesNow() {
        let client = self.adbClient
        Task.detached(priority: .userInitiated) { [weak self] in
            if let list = try? client.listDevices() {
                await self?.handleDeviceListUpdate(list)
            }
        }
    }

    private func handleDeviceListUpdate(_ rawDevices: [DeviceInfo]) async {
        // Preserve already-fetched metadata for unchanged connected devices
        let previousMap = Dictionary(uniqueKeysWithValues: devices.map { ($0.serial, $0) })
        let merged = rawDevices.map { dev -> DeviceInfo in
            if let prev = previousMap[dev.serial], prev.state == dev.state, dev.state.isReady {
                var copy = dev
                copy.manufacturer = prev.manufacturer
                copy.androidVersion = prev.androidVersion
                copy.sdkLevel = prev.sdkLevel
                copy.features = prev.features
                copy.storage = prev.storage
                if copy.model == nil { copy.model = prev.model }
                return copy
            }
            return dev
        }
        self.devices = merged

        if let current = selectedDeviceSerial, !merged.contains(where: { $0.serial == current }) {
            selectedDeviceSerial = merged.first?.serial
        } else if selectedDeviceSerial == nil {
            selectedDeviceSerial = merged.first?.serial
        }

        guard let active = selectedDevice else {
            lastLoadedSerial = nil
            androidPane.items = []
            androidPane.selectedIDs = []
            androidPane.errorMessage = nil
            return
        }

        if active.state.isReady {
            if lastLoadedSerial != active.serial || androidPane.items.isEmpty {
                lastLoadedSerial = active.serial
                refreshDeviceMetadata()
                refreshAndroidPane()
            }
        } else {
            androidPane.items = []
            androidPane.selectedIDs = []
        }
    }

    func selectDevice(_ serial: String) {
        guard selectedDeviceSerial != serial else { return }
        selectedDeviceSerial = serial
        lastLoadedSerial = nil
        androidPane.backStack = []
        androidPane.forwardStack = []
        androidPane.currentPath = androidRootPath
        if isDeviceReady {
            lastLoadedSerial = serial
            refreshDeviceMetadata()
            refreshAndroidPane()
        }
    }

    func refreshDeviceMetadata() {
        guard let dev = selectedDevice, dev.state.isReady else { return }
        let client = self.adbClient
        Task.detached(priority: .utility) { [weak self] in
            let enriched = client.enrichDeviceInfo(dev)
            await MainActor.run { [weak self] in
                guard let self else { return }
                if let idx = self.devices.firstIndex(where: { $0.serial == enriched.serial }) {
                    self.devices[idx] = enriched
                }
            }
        }
    }

    // MARK: - Mac Navigation

    func navigateMac(to path: String, recordHistory: Bool = true) {
        let normalized = POSIXPath.normalize(path)
        if recordHistory && normalized != macPane.currentPath {
            macPane.backStack.append(macPane.currentPath)
            macPane.forwardStack.removeAll()
        }
        macPane.currentPath = normalized
        macPane.selectedIDs = []
        refreshMacPane()
    }

    func macGoBack() {
        guard let prev = macPane.backStack.popLast() else { return }
        macPane.forwardStack.append(macPane.currentPath)
        navigateMac(to: prev, recordHistory: false)
    }

    func macGoForward() {
        guard let next = macPane.forwardStack.popLast() else { return }
        macPane.backStack.append(macPane.currentPath)
        navigateMac(to: next, recordHistory: false)
    }

    func macGoUp() {
        let parent = POSIXPath.parent(of: macPane.currentPath)
        if parent != macPane.currentPath {
            navigateMac(to: parent)
        }
    }

    func refreshMacPane() {
        let path = macPane.currentPath
        let service = self.localService
        macPane.isLoading = true
        macPane.errorMessage = nil
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let items = try service.listDirectory(at: path)
                await MainActor.run { [weak self] in
                    guard let self, self.macPane.currentPath == path else { return }
                    self.macPane.items = items
                    self.macPane.isLoading = false
                    self.macPane.selectedIDs = self.macPane.selectedIDs.filter { id in items.contains(where: { $0.id == id }) }
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self, self.macPane.currentPath == path else { return }
                    self.macPane.errorMessage = error.localizedDescription
                    self.macPane.isLoading = false
                }
            }
        }
    }

    func refreshMacStorage() {
        let service = self.localService
        Task.detached(priority: .utility) { [weak self] in
            let info = service.macStorageInfo()
            await MainActor.run { [weak self] in
                self?.macStorage = info
            }
        }
    }

    // MARK: - Android Navigation

    func navigateAndroid(to path: String, recordHistory: Bool = true) {
        let normalized = POSIXPath.normalize(path)
        if recordHistory && normalized != androidPane.currentPath {
            androidPane.backStack.append(androidPane.currentPath)
            androidPane.forwardStack.removeAll()
        }
        androidPane.currentPath = normalized
        androidPane.selectedIDs = []
        refreshAndroidPane()
    }

    func androidGoBack() {
        guard let prev = androidPane.backStack.popLast() else { return }
        androidPane.forwardStack.append(androidPane.currentPath)
        navigateAndroid(to: prev, recordHistory: false)
    }

    func androidGoForward() {
        guard let next = androidPane.forwardStack.popLast() else { return }
        androidPane.backStack.append(androidPane.currentPath)
        navigateAndroid(to: next, recordHistory: false)
    }

    func androidGoUp() {
        let parent = POSIXPath.parent(of: androidPane.currentPath)
        if parent != androidPane.currentPath {
            navigateAndroid(to: parent)
        }
    }

    func refreshAndroidPane() {
        guard let device = selectedDevice, device.state.isReady else { return }
        let path = androidPane.currentPath
        let serial = device.serial
        let preferV2 = device.features.isEmpty || device.supportsSyncV2
        let client = self.adbClient

        androidPane.isLoading = true
        androidPane.errorMessage = nil

        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let items = try client.listDirectory(serial: serial, path: path, preferV2: preferV2)
                await MainActor.run { [weak self] in
                    guard let self, self.androidPane.currentPath == path else { return }
                    self.androidPane.items = items
                    self.androidPane.isLoading = false
                    self.androidPane.selectedIDs = self.androidPane.selectedIDs.filter { id in items.contains(where: { $0.id == id }) }
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self, self.androidPane.currentPath == path else { return }
                    self.androidPane.errorMessage = error.localizedDescription
                    self.androidPane.isLoading = false
                }
            }
        }
    }

    func refreshAll() {
        refreshMacPane()
        refreshMacStorage()
        if isDeviceReady {
            refreshAndroidPane()
            refreshDeviceMetadata()
        } else {
            refreshDevicesNow()
        }
    }

    // MARK: - Open / Preview

    func openItem(_ item: FileItem) {
        if item.isDirectory {
            switch item.location {
            case .mac: navigateMac(to: item.path)
            case .android: navigateAndroid(to: item.path)
            }
        } else if item.location == .mac {
            NSWorkspace.shared.open(URL(fileURLWithPath: item.path))
        } else {
            // Double-clicking a file on Android offers to pull it directly to Mac Downloads / current Mac folder
            pullItemsToMac([item], destinationDirectory: macPane.currentPath)
        }
    }

    func revealInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func copyPath(_ path: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
        showToast("Path copied to clipboard", style: .info)
    }

    // MARK: - Quick Preview

    func previewItem(_ item: FileItem) {
        if item.location == .mac {
            MacQuickLookController.shared.show(urls: [URL(fileURLWithPath: item.path)])
        } else {
            activePreview = AndroidPreviewState(item: item)
        }
    }

    func previewSelected() {
        let macSelected = macPane.selectedItems(showHidden: showHiddenFiles)
        let androidSelected = androidPane.selectedItems(showHidden: showHiddenFiles)
        if !androidSelected.isEmpty {
            previewItem(androidSelected[0])
        } else if !macSelected.isEmpty {
            MacQuickLookController.shared.show(urls: macSelected.map { URL(fileURLWithPath: $0.path) })
        }
    }

    // MARK: - Download To… (Ask Destination Folder)

    func downloadSelectedAskingLocation() {
        let items = androidPane.selectedItems(showHidden: showHiddenFiles)
        guard !items.isEmpty else { return }
        downloadItemsAskingLocation(items)
    }

    func downloadItemsAskingLocation(_ items: [FileItem]) {
        guard let device = selectedDevice, device.state.isReady else {
            showToast("Connect an Android device first", style: .error)
            return
        }
        guard !items.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Download Here"
        panel.title = "Choose Download Folder"
        panel.message = items.count == 1
            ? "Where do you want to save “\(items[0].name)”?"
            : "Where do you want to save these \(items.count) items from Android?"
        panel.directoryURL = URL(fileURLWithPath: macPane.currentPath)
        if panel.runModal() == .OK, let destURL = panel.url {
            pullItemsToMac(items, destinationDirectory: destURL.path)
            if destURL.path != macPane.currentPath {
                navigateMac(to: destURL.path)
            }
        }
    }

    // MARK: - Transfers (Mac ↔ Android, no size limit!)

    func sendSelectedToAndroid() {
        let items = macPane.selectedItems(showHidden: showHiddenFiles)
        guard !items.isEmpty else { return }
        pushURLsToAndroid(items.map { URL(fileURLWithPath: $0.path) }, destinationDirectory: androidPane.currentPath)
    }

    func pullSelectedToMac() {
        let items = androidPane.selectedItems(showHidden: showHiddenFiles)
        guard !items.isEmpty else { return }
        pullItemsToMac(items, destinationDirectory: macPane.currentPath)
    }

    func pushURLsToAndroid(_ urls: [URL], destinationDirectory: String) {
        guard let device = selectedDevice, device.state.isReady else {
            showToast("Connect an Android device first", style: .error)
            return
        }
        guard !urls.isEmpty else { return }

        let serial = device.serial
        let destDir = POSIXPath.normalize(destinationDirectory)
        let mode = self.speedMode
        let policy = self.conflictPolicy
        let preserve = self.preserveTimestamps
        let syncChanged = self.syncOnlyChanged
        let preferV2 = device.features.isEmpty || device.supportsSyncV2
        let localSvc = self.localService
        let client = self.adbClient

        showTransferDrawer = true
        showToast("Queued \(urls.count) item\(urls.count == 1 ? "" : "s") for Android…", style: .info)

        Task.detached(priority: .userInitiated) { [weak self] in
            var existingNames: Set<String> = []
            if let remoteListing = try? client.listDirectory(serial: serial, path: destDir, preferV2: preferV2) {
                existingNames = Set(remoteListing.map(\.name))
            }

            var jobs: [TransferJob] = []
            for url in urls {
                let sourcePath = url.path
                var isDirObj: ObjCBool = false
                guard FileManager.default.fileExists(atPath: sourcePath, isDirectory: &isDirObj) else { continue }
                let isDir = isDirObj.boolValue
                let originalName = url.lastPathComponent
                let finalName: String

                if existingNames.contains(originalName) {
                    switch policy {
                    case .skip:
                        continue
                    case .keepBoth:
                        finalName = POSIXPath.uniqueName(for: originalName, existingNames: existingNames, isDirectory: isDir)
                    case .overwrite:
                        finalName = originalName
                    }
                } else {
                    finalName = originalName
                }
                existingNames.insert(finalName)

                let totalBytes = localSvc.computeSize(of: sourcePath, isDirectory: isDir)
                let destPath = POSIXPath.join(destDir, finalName)
                jobs.append(TransferJob(
                    serial: serial,
                    direction: .toAndroid,
                    itemName: originalName,
                    sourcePath: sourcePath,
                    destinationDirectory: destDir,
                    destinationPath: destPath,
                    isDirectory: isDir,
                    totalBytes: totalBytes,
                    speedMode: mode,
                    preserveTimestamps: preserve,
                    syncOnlyChanged: syncChanged
                ))
            }

            let finalizedJobs = jobs
            await MainActor.run { [weak self] in
                guard let self else { return }
                if finalizedJobs.isEmpty {
                    self.showToast("Skipped — item(s) already exist on Android", style: .info)
                } else {
                    self.transferManager.enqueueBatch(finalizedJobs)
                }
            }
        }
    }

    func pullItemsToMac(_ items: [FileItem], destinationDirectory: String) {
        guard let device = selectedDevice, device.state.isReady else {
            showToast("Connect an Android device first", style: .error)
            return
        }
        guard !items.isEmpty else { return }

        let serial = device.serial
        let destDir = POSIXPath.normalize(destinationDirectory)
        let mode = self.speedMode
        let policy = self.conflictPolicy
        let preserve = self.preserveTimestamps
        let preferV2 = device.features.isEmpty || device.supportsSyncV2
        let localSvc = self.localService
        let client = self.adbClient

        showTransferDrawer = true
        showToast("Queued \(items.count) item\(items.count == 1 ? "" : "s") for Mac…", style: .info)

        Task.detached(priority: .userInitiated) { [weak self] in
            var existingNames: Set<String> = []
            if let localListing = try? localSvc.listDirectory(at: destDir) {
                existingNames = Set(localListing.map(\.name))
            }

            var jobs: [TransferJob] = []
            for item in items {
                let finalName: String
                if existingNames.contains(item.name) {
                    switch policy {
                    case .skip:
                        continue
                    case .keepBoth:
                        finalName = POSIXPath.uniqueName(for: item.name, existingNames: existingNames, isDirectory: item.isDirectory)
                    case .overwrite:
                        finalName = item.name
                    }
                } else {
                    finalName = item.name
                }
                existingNames.insert(finalName)

                let totalBytes = item.isDirectory
                    ? client.computeRemoteSize(serial: serial, path: item.path, isDirectory: true, preferV2: preferV2)
                    : item.size
                let destPath = POSIXPath.join(destDir, finalName)
                jobs.append(TransferJob(
                    serial: serial,
                    direction: .toMac,
                    itemName: item.name,
                    sourcePath: item.path,
                    destinationDirectory: destDir,
                    destinationPath: destPath,
                    isDirectory: item.isDirectory,
                    totalBytes: totalBytes,
                    speedMode: mode,
                    preserveTimestamps: preserve,
                    syncOnlyChanged: false
                ))
            }

            let finalizedJobs = jobs
            await MainActor.run { [weak self] in
                guard let self else { return }
                if finalizedJobs.isEmpty {
                    self.showToast("Skipped — item(s) already exist on Mac", style: .info)
                } else {
                    self.transferManager.enqueueBatch(finalizedJobs)
                }
            }
        }
    }

    /// Synchronously pulls a single Android item directly into a Finder drop destination (for NSFilePromiseProvider).
    func pullPromisedItemToFinder(item: FileItem, destinationURL: URL, completion: @escaping (Error?) -> Void) {
        guard let device = selectedDevice, device.state.isReady else {
            completion(ADBError.deviceOffline)
            return
        }
        let job = TransferJob(
            serial: device.serial,
            direction: .toMac,
            itemName: item.name,
            sourcePath: item.path,
            destinationDirectory: destinationURL.deletingLastPathComponent().path,
            destinationPath: destinationURL.path,
            isDirectory: item.isDirectory,
            totalBytes: item.size,
            speedMode: speedMode,
            preserveTimestamps: preserveTimestamps
        )
        let runner = self.adbRunner
        Task { @MainActor in
            self.showTransferDrawer = true
            self.transferManager.enqueue(job)
        }
        // Wait via direct executor call only for NSFilePromiseProvider? Even better:
        // Execute cleanly and report completion when finished so Finder reveals it immediately.
        Task.detached(priority: .userInitiated) {
            do {
                _ = try await runner.execute(job: job, cancellation: CancellationToken()) { _ in }
                completion(nil)
            } catch {
                completion(error)
            }
        }
    }

    func chooseAndSendFilesFromMac() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Send to Android"
        panel.message = "Choose files or folders to transfer to \(androidPane.currentPath)"
        if panel.runModal() == .OK {
            pushURLsToAndroid(panel.urls, destinationDirectory: androidPane.currentPath)
        }
    }

    // MARK: - File Management Actions

    func promptNewFolder(location: FileLocation) {
        let parent = location == .mac ? macPane.currentPath : androidPane.currentPath
        activeDialog = PendingDialog(kind: .newFolder(location: location, parentPath: parent))
    }

    func promptRename(item: FileItem) {
        activeDialog = PendingDialog(kind: .rename(item: item))
    }

    func promptDelete(items: [FileItem]) {
        guard !items.isEmpty else { return }
        activeDialog = PendingDialog(kind: .delete(items: items))
    }

    func performCreateFolder(location: FileLocation, parentPath: String, name: String) {
        if let err = POSIXPath.validateFileName(name) {
            showToast(err, style: .error)
            return
        }
        let targetPath = POSIXPath.join(parentPath, name.trimmingCharacters(in: .whitespacesAndNewlines))
        if location == .mac {
            do {
                try localService.createDirectory(at: targetPath)
                showToast("Created folder “\(name)”", style: .success)
                refreshMacPane()
            } catch {
                showToast(error.localizedDescription, style: .error)
            }
        } else {
            guard let serial = selectedDevice?.serial, isDeviceReady else { return }
            let client = self.adbClient
            Task.detached(priority: .userInitiated) { [weak self] in
                do {
                    try client.createDirectory(serial: serial, path: targetPath)
                    await MainActor.run { [weak self] in
                        self?.showToast("Created folder “\(name)”", style: .success)
                        self?.refreshAndroidPane()
                    }
                } catch {
                    await MainActor.run { [weak self] in
                        self?.showToast(error.localizedDescription, style: .error)
                    }
                }
            }
        }
    }

    func performRename(item: FileItem, newName: String) {
        if let err = POSIXPath.validateFileName(newName) {
            showToast(err, style: .error)
            return
        }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != item.name else { return }
        let destPath = POSIXPath.join(POSIXPath.parent(of: item.path), trimmed)
        if item.location == .mac {
            do {
                try localService.renameItem(from: item.path, to: destPath)
                showToast("Renamed to “\(trimmed)”", style: .success)
                refreshMacPane()
            } catch {
                showToast(error.localizedDescription, style: .error)
            }
        } else {
            guard let serial = selectedDevice?.serial, isDeviceReady else { return }
            let client = self.adbClient
            Task.detached(priority: .userInitiated) { [weak self] in
                do {
                    try client.renameItem(serial: serial, from: item.path, to: destPath)
                    await MainActor.run { [weak self] in
                        self?.showToast("Renamed to “\(trimmed)”", style: .success)
                        self?.refreshAndroidPane()
                    }
                } catch {
                    await MainActor.run { [weak self] in
                        self?.showToast(error.localizedDescription, style: .error)
                    }
                }
            }
        }
    }

    func performDelete(items: [FileItem]) {
        guard let first = items.first else { return }
        let paths = items.map(\.path)
        if first.location == .mac {
            do {
                try localService.trashItems(paths: paths)
                showToast("Moved \(items.count) item\(items.count == 1 ? "" : "s") to Trash", style: .success)
                macPane.selectedIDs = []
                refreshMacPane()
            } catch {
                showToast(error.localizedDescription, style: .error)
            }
        } else {
            guard let serial = selectedDevice?.serial, isDeviceReady else { return }
            let client = self.adbClient
            Task.detached(priority: .userInitiated) { [weak self] in
                do {
                    try client.deleteItems(serial: serial, paths: paths)
                    await MainActor.run { [weak self] in
                        self?.showToast("Deleted \(items.count) item\(items.count == 1 ? "" : "s") from Android", style: .success)
                        self?.androidPane.selectedIDs = []
                        self?.refreshAndroidPane()
                        self?.refreshDeviceMetadata()
                    }
                } catch {
                    await MainActor.run { [weak self] in
                        self?.showToast(error.localizedDescription, style: .error)
                    }
                }
            }
        }
    }

    // MARK: - Toasts

    func showToast(_ text: String, style: ToastMessage.Style = .info) {
        toastDismissTask?.cancel()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            toast = ToastMessage(text: text, style: style)
        }
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                withAnimation(.easeOut(duration: 0.25)) {
                    self?.toast = nil
                }
            }
        }
    }
}
