import SwiftUI
import AppKit
import PDFKit
import AVKit
import QuickLookUI
import QuickLookThumbnailing
import DroidBridgeCore

/// Cache for macOS QuickLook file thumbnails on the Mac pane.
@MainActor
final class ThumbnailCache: ObservableObject {
    static let shared = ThumbnailCache()
    @Published private(set) var images: [String: NSImage] = [:]
    private var inFlight: Set<String> = []

    func thumbnail(for item: FileItem, pixelSize: CGFloat = 64) -> NSImage? {
        guard item.location == .mac, !item.isDirectory else { return nil }
        if let cached = images[item.path] {
            return cached
        }
        guard !inFlight.contains(item.path) else { return nil }
        let path = item.path
        inFlight.insert(path)
        let req = QLThumbnailGenerator.Request(
            fileAt: URL(fileURLWithPath: path),
            size: CGSize(width: pixelSize, height: pixelSize),
            scale: NSScreen.main?.backingScaleFactor ?? 2.0,
            representationTypes: .thumbnail
        )
        QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { [weak self] rep, _ in
            let image = rep?.nsImage
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.inFlight.remove(path)
                if let image {
                    self.images[path] = image
                }
            }
        }
        return nil
    }
}

/// Native macOS Quick Look preview helper for local Mac files.
@MainActor
final class MacQuickLookController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = MacQuickLookController()
    private var previewURLs: [URL] = []

    func show(urls: [URL]) {
        guard !urls.isEmpty else { return }
        self.previewURLs = urls
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.delegate = self
        if panel.isVisible {
            panel.reloadData()
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        previewURLs.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        previewURLs[index] as NSURL
    }
}

/// State backing the Android Quick Preview sheet.
@MainActor
final class AndroidPreviewState: ObservableObject, Identifiable {
    let id = UUID()
    let item: FileItem
    @Published var isLoading = false
    @Published var progress: Double = 0
    @Published var localURL: URL?
    @Published var errorMessage: String?
    @Published var textContent: String?
    var cancellation = CancellationToken()

    init(item: FileItem) {
        self.item = item
    }
}

struct AndroidPreviewSheet: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var state: AndroidPreviewState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                FileIconBadge(item: state.item, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.item.name)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 8) {
                        Text(state.item.kindDescription)
                        Text("·")
                        Text(state.item.isDirectory ? "Folder" : DroidFormatters.byteSize(state.item.size))
                        if let mod = state.item.modifiedAt {
                            Text("·")
                            Text(DroidFormatters.modifiedDate(mod))
                        }
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                }
                Spacer()

                if let url = state.localURL {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("Open App", systemImage: "arrow.up.forward.square")
                    }
                    .controlSize(.small)
                }

                Button {
                    viewModel.downloadItemsAskingLocation([state.item])
                } label: {
                    Label("Download To…", systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(DroidTheme.androidGreen)
                .controlSize(.small)

                Button {
                    state.cancellation.cancel()
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            .padding(16)
            .background(DroidTheme.chromeBackground)

            Divider().overlay(DroidTheme.dividerLine)

            // Body
            ZStack {
                DroidTheme.canvasBackground
                contentBody
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 680, idealWidth: 780, minHeight: 460, idealHeight: 540)
        .onAppear {
            loadPreviewIfSupported()
        }
        .onDisappear {
            state.cancellation.cancel()
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        if state.isLoading {
            VStack(spacing: 14) {
                ProgressView(value: state.progress > 0 ? state.progress : nil)
                    .progressViewStyle(.linear)
                    .frame(width: 260)
                    .tint(DroidTheme.androidGreen)
                Text("Loading preview from Android… \(state.progress > 0 ? "\(Int(state.progress * 100))%" : "")")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
        } else if let error = state.errorMessage {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(.orange)
                Text("Preview unavailable")
                    .font(.headline)
                Text(error)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 400)
                Button("Download To Mac…") {
                    viewModel.downloadItemsAskingLocation([state.item])
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(24)
        } else if let url = state.localURL {
            renderedFileView(url: url)
        } else {
            metadataFallbackView
        }
    }

    @ViewBuilder
    private func renderedFileView(url: URL) -> some View {
        let ext = state.item.fileExtension
        if ["jpg", "jpeg", "png", "heic", "heif", "webp", "gif", "bmp", "tiff"].contains(ext),
           let nsImage = NSImage(contentsOf: url) {
            Image(nsImage: nsImage)
                .resizable()
                .scaledToFit()
                .padding(16)
        } else if ext == "pdf" {
            PDFKitView(url: url)
        } else if ["mp4", "mov", "m4v", "mp3", "m4a", "wav", "aac", "flac"].contains(ext) {
            AVPlayerRepresentable(url: url)
                .padding(12)
        } else if let text = state.textContent {
            ScrollView([.vertical, .horizontal]) {
                Text(text)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
        } else {
            metadataFallbackView
        }
    }

    private var metadataFallbackView: some View {
        VStack(spacing: 16) {
            FileIconBadge(item: state.item, size: 78)
            VStack(spacing: 6) {
                Text(state.item.name)
                    .font(.system(size: 16, weight: .semibold))
                Text(state.item.isDirectory
                     ? "Folders can be downloaded in full using Download To…"
                     : state.item.size > 250_000_000
                        ? "This file is \(DroidFormatters.byteSize(state.item.size)). Download it to your Mac for full-speed playback or viewing."
                        : "Inline preview isn’t available for .\(state.item.fileExtension.isEmpty ? "this" : state.item.fileExtension) files.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }

            VStack(alignment: .leading, spacing: 8) {
                metaRow("Location", state.item.path)
                metaRow("Kind", state.item.kindDescription)
                if !state.item.isDirectory {
                    metaRow("Size", DroidFormatters.byteSize(state.item.size))
                }
                metaRow("Modified", DroidFormatters.modifiedDate(state.item.modifiedAt))
            }
            .padding(14)
            .frame(maxWidth: 440)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(DroidTheme.elevatedCard)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(DroidTheme.borderSubtle, lineWidth: 1))
            )

            Button {
                viewModel.downloadItemsAskingLocation([state.item])
            } label: {
                Label("Download To Mac…", systemImage: "arrow.down.to.line")
            }
            .buttonStyle(.borderedProminent)
            .tint(DroidTheme.androidGreen)
        }
        .padding(28)
    }

    private func metaRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(.system(size: 11.5).monospacedDigit())
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
            Spacer()
        }
    }

    private func loadPreviewIfSupported() {
        let maxInlineBytes: UInt64 = 250_000_000
        guard state.item.isPreviewableMediaOrDoc, state.item.size <= maxInlineBytes else {
            return
        }
        guard let serial = viewModel.selectedDevice?.serial, viewModel.isDeviceReady else {
            state.errorMessage = "Device is not connected."
            return
        }

        let cacheDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DroidBridge-Preview", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let safeName = state.item.name.replacingOccurrences(of: "/", with: "_")
        let targetURL = cacheDir.appendingPathComponent("\(state.item.size)-\(safeName)")

        if FileManager.default.fileExists(atPath: targetURL.path) {
            state.localURL = targetURL
            loadTextIfNeeded(from: targetURL)
            return
        }

        state.isLoading = true
        let runner = viewModel.adbRunner
        let job = TransferJob(
            serial: serial,
            direction: .toMac,
            itemName: state.item.name,
            sourcePath: state.item.path,
            destinationDirectory: cacheDir.path,
            destinationPath: targetURL.path,
            isDirectory: false,
            totalBytes: state.item.size,
            speedMode: .rawMaxSpeed,
            preserveTimestamps: true
        )
        let token = state.cancellation
        Task.detached(priority: .userInitiated) { [weak state] in
            do {
                _ = try await runner.execute(job: job, cancellation: token) { p in
                    Task { @MainActor in
                        state?.progress = p.fraction
                    }
                }
                await MainActor.run {
                    state?.isLoading = false
                    state?.localURL = targetURL
                    if let s = state {
                        loadTextIfNeeded(from: targetURL, into: s)
                    }
                }
            } catch ADBError.cancelled {
                // dismissed cleanly
            } catch {
                await MainActor.run {
                    state?.isLoading = false
                    state?.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func loadTextIfNeeded(from url: URL, into targetState: AndroidPreviewState? = nil) {
        let s = targetState ?? state
        let textExts: Set<String> = [
            "txt", "md", "log", "json", "xml", "csv", "yaml", "yml", "html", "css",
            "js", "ts", "py", "swift", "kt", "java", "c", "cpp", "h", "sh", "sql"
        ]
        guard textExts.contains(s.item.fileExtension) else { return }
        if let data = try? Data(contentsOf: url) {
            let slice = data.prefix(512_000)
            s.textContent = String(decoding: slice, as: UTF8.self)
        }
    }
}

private struct PDFKitView: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.document = PDFDocument(url: url)
        return view
    }
    func updateNSView(_ nsView: PDFView, context: Context) {}
}

private struct AVPlayerRepresentable: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.player = AVPlayer(url: url)
        return view
    }
    func updateNSView(_ nsView: AVPlayerView, context: Context) {}
}
