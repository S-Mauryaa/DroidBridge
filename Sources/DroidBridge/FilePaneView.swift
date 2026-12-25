import SwiftUI
import AppKit
import UniformTypeIdentifiers
import DroidBridgeCore

/// Tracks exact frame rectangles of every row/tile in a pane for Finder-style marquee selection.
private struct ItemFramePreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct FilePaneView: View {
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var pane: PaneState
    @ObservedObject private var thumbnailCache = ThumbnailCache.shared

    let title: String
    let subtitle: String
    let accent: Color
    let headerSymbol: String
    let onNavigate: (String) -> Void
    let onBack: () -> Void
    let onForward: () -> Void
    let onUp: () -> Void
    let onRefresh: () -> Void
    let onTransferSelected: () -> Void

    private var coordSpaceName: String { "pane-content-\(pane.location.rawValue)" }

    private var visibleItems: [FileItem] {
        pane.displayedItems(showHidden: viewModel.showHiddenFiles)
    }

    private var selectedCount: Int {
        pane.selectedIDs.count
    }

    private var selectedBytes: UInt64 {
        visibleItems
            .filter { pane.selectedIDs.contains($0.id) && !$0.isDirectory }
            .reduce(0) { $0 &+ $1.size }
    }

    var body: some View {
        VStack(spacing: 0) {
            paneHeader
            Divider().overlay(DroidTheme.dividerLine)
            breadcrumbBar
            Divider().overlay(DroidTheme.dividerLine)

            ZStack {
                DroidTheme.canvasBackground

                if let error = pane.errorMessage {
                    errorStateView(error)
                } else if pane.isLoading && pane.items.isEmpty {
                    ProgressView("Loading folder…")
                        .controlSize(.regular)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if visibleItems.isEmpty {
                    emptyFolderView
                } else if pane.viewMode == .list {
                    listContentView
                } else {
                    gridContentView
                }

                // Finder-style marquee selection rectangle overlay
                if let rect = pane.marqueeRect, (rect.width > 3 || rect.height > 3) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(accent.opacity(0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(accent.opacity(0.75), lineWidth: 1.2)
                        )
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                        .allowsHitTesting(false)
                }

                if pane.isTargetedForDrop {
                    dropOverlay
                }
            }
            .coordinateSpace(name: coordSpaceName)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onPreferenceChange(ItemFramePreferenceKey.self) { frames in
                pane.itemFrames = frames
            }
            // Dragging on blank space draws the Finder-style multi-select box!
            .simultaneousGesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .named(coordSpaceName))
                    .onChanged { value in
                        let start = value.startLocation
                        let startedOnHeader = (pane.viewMode == .list && start.y < 28)
                        let startedOnItem = pane.itemFrames.values.contains { $0.contains(start) }
                        if pane.marqueeStart == nil {
                            if startedOnHeader || startedOnItem {
                                return
                            }
                            let additive = NSEvent.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.shift)
                            pane.marqueeBaseSelection = additive ? pane.selectedIDs : []
                            pane.marqueeStart = start
                        }
                        let additive = NSEvent.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.shift)
                        pane.updateMarqueeSelection(current: value.location, additive: additive)
                    }
                    .onEnded { _ in
                        pane.endMarqueeSelection()
                    }
            )
            .onDrop(
                of: [UTType.fileURL, UTType.plainText],
                isTargeted: $pane.isTargetedForDrop
            ) { providers in
                handleDrop(providers: providers, destinationDirectory: pane.currentPath)
            }

            Divider().overlay(DroidTheme.dividerLine)
            paneFooter
        }
        .clipped()
    }

    // MARK: - Header

    private var paneHeader: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(accent.opacity(0.16))
                    .frame(width: 30, height: 30)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(accent.opacity(0.28), lineWidth: 1)
                    )
                Image(systemName: headerSymbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(accent)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            if pane.showSearchField || !pane.searchText.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    TextField("Filter…", text: $pane.searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .frame(width: 108)
                    if !pane.searchText.isEmpty {
                        Button {
                            pane.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(DroidTheme.elevatedCard)
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(DroidTheme.borderSubtle, lineWidth: 1))
                )
            }

            HStack(spacing: 2) {
                iconButton("magnifyingglass", help: "Filter current folder") {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        pane.showSearchField.toggle()
                        if !pane.showSearchField { pane.searchText = "" }
                    }
                }
                iconButton("checkmark.square", help: "Select All Items") {
                    pane.selectAll(showHidden: viewModel.showHiddenFiles)
                }
                iconButton("folder.badge.plus", help: "New Folder") {
                    viewModel.promptNewFolder(location: pane.location)
                }
                iconButton(
                    pane.viewMode == .list ? "square.grid.2x2" : "list.bullet",
                    help: pane.viewMode == .list ? "Switch to Grid View" : "Switch to List View"
                ) {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        pane.viewMode = (pane.viewMode == .list) ? .grid : .list
                    }
                }
                iconButton("arrow.clockwise", help: "Refresh folder") {
                    onRefresh()
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            ZStack {
                DroidTheme.chromeBackground
                LinearGradient(
                    colors: [accent.opacity(0.08), Color.clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
        )
    }

    // MARK: - Breadcrumb Navigation Bar

    private var breadcrumbBar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                navButton("chevron.left", disabled: !pane.canGoBack, action: onBack)
                navButton("chevron.right", disabled: !pane.canGoForward, action: onForward)
                navButton("chevron.up", disabled: !pane.canGoUp, action: onUp)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    let crumbs = pane.location == .android
                        ? POSIXPath.breadcrumbs(for: pane.currentPath, rootLabel: "Internal Storage", rootPrefix: "/storage/emulated/0")
                        : POSIXPath.breadcrumbs(for: pane.currentPath, rootLabel: "Mac", rootPrefix: nil)

                    ForEach(Array(crumbs.enumerated()), id: \.offset) { index, crumb in
                        if index > 0 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        Button {
                            onNavigate(crumb.path)
                        } label: {
                            Text(crumb.title)
                                .font(.system(size: 11.5, weight: index == crumbs.count - 1 ? .semibold : .regular))
                                .foregroundStyle(index == crumbs.count - 1 ? .primary : .secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(index == crumbs.count - 1 ? accent.opacity(0.14) : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Spacer(minLength: 4)

            if pane.isLoading {
                ProgressView()
                    .controlSize(.mini)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(DroidTheme.sidebarBackground)
    }

    // MARK: - List View

    private var listContentView: some View {
        VStack(spacing: 0) {
            // Sortable column header
            HStack(spacing: 8) {
                sortHeader(.name, width: nil, alignment: .leading)
                sortHeader(.size, width: 82, alignment: .trailing)
                sortHeader(.modifiedAt, width: 132, alignment: .trailing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .background(DroidTheme.chromeBackground)

            Divider().overlay(DroidTheme.dividerLine)

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(visibleItems) { item in
                        fileRow(item)
                    }
                    // Generous empty drop/marquee area below the rows so you can always drag-select from below too!
                    Color.clear
                        .frame(height: 120)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 8)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                pane.selectedIDs = []
            }
            .contextMenu {
                paneBackgroundContextMenu
            }
        }
    }

    private func fileRow(_ item: FileItem) -> some View {
        let isSelected = pane.selectedIDs.contains(item.id)
        let isHovered = pane.hoveredRowID == item.id
        let isFolderDropTarget = pane.hoveredFolderDropID == item.id
        let thumb = item.location == .mac ? thumbnailCache.thumbnail(for: item, pixelSize: 48) : nil

        return fileRowContent(item: item, isSelected: isSelected, isHovered: isHovered, thumbnail: thumb)
            .padding(.horizontal, 9)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isFolderDropTarget
                            ? accent.opacity(0.24)
                            : (isSelected ? accent.opacity(0.18) : (isHovered ? Color.primary.opacity(0.05) : Color.clear))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(isFolderDropTarget ? accent : (isSelected ? accent.opacity(0.35) : Color.clear), lineWidth: 1)
                    )
            )
            .background(
                GeometryReader { geo in
                    Color.clear.preference(
                        key: ItemFramePreferenceKey.self,
                        value: [item.id: geo.frame(in: .named(coordSpaceName))]
                    )
                }
            )
            .contentShape(Rectangle())
            .onHover { hovering in
                pane.hoveredRowID = hovering ? item.id : (pane.hoveredRowID == item.id ? nil : pane.hoveredRowID)
            }
            .onTapGesture(count: 2) {
                viewModel.openItem(item)
            }
            .onTapGesture(count: 1) {
                let flags = NSApp.currentEvent?.modifierFlags ?? []
                pane.handleClick(on: item, modifiers: flags, showHidden: viewModel.showHiddenFiles)
            }
            .onDrag {
                makeItemProvider(for: item)
            }
            .onDrop(
                of: [UTType.fileURL, UTType.plainText],
                isTargeted: Binding(
                    get: { pane.hoveredFolderDropID == item.id },
                    set: { targeted in
                        if item.isDirectory {
                            pane.hoveredFolderDropID = targeted ? item.id : (pane.hoveredFolderDropID == item.id ? nil : pane.hoveredFolderDropID)
                        }
                    }
                )
            ) { providers in
                guard item.isDirectory else { return false }
                return handleDrop(providers: providers, destinationDirectory: item.path)
            }
            .contextMenu {
                itemContextMenu(item)
            }
    }

    private func fileRowContent(item: FileItem, isSelected: Bool, isHovered: Bool, thumbnail: NSImage?) -> some View {
        HStack(spacing: 10) {
            FileIconBadge(item: item, size: 24, thumbnail: thumbnail)

            HStack(spacing: 5) {
                Text(item.name)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(item.isHidden ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if item.isSymlink {
                    Image(systemName: "arrow.turn.up.right")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            // Quick preview icon on row hover
            if isHovered {
                Button {
                    viewModel.previewItem(item)
                } label: {
                    Image(systemName: "eye")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(accent)
                        .frame(width: 22, height: 18)
                }
                .buttonStyle(.plain)
                .help("Preview")
            }

            Text(item.isDirectory ? "—" : DroidFormatters.byteSize(item.size))
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 82, alignment: .trailing)

            Text(DroidFormatters.modifiedDate(item.modifiedAt))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 132, alignment: .trailing)
        }
    }

    // MARK: - Grid View

    private var gridContentView: some View {
        let columns = [GridItem(.adaptive(minimum: 104, maximum: 128), spacing: 12)]
        return ScrollView {
            VStack {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(visibleItems) { item in
                        gridTile(item)
                    }
                }
                Color.clear.frame(height: 120)
            }
            .padding(14)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            pane.selectedIDs = []
        }
        .contextMenu {
            paneBackgroundContextMenu
        }
    }

    private func gridTile(_ item: FileItem) -> some View {
        let isSelected = pane.selectedIDs.contains(item.id)
        let isFolderDropTarget = pane.hoveredFolderDropID == item.id
        let isHovered = pane.hoveredRowID == item.id
        let thumb = item.location == .mac ? thumbnailCache.thumbnail(for: item, pixelSize: 96) : nil

        return gridTileContent(item: item, isSelected: isSelected, isHovered: isHovered, thumbnail: thumb)
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        isFolderDropTarget
                            ? accent.opacity(0.22)
                            : (isSelected ? accent.opacity(0.16) : (isHovered ? Color.primary.opacity(0.04) : Color.clear))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(isFolderDropTarget ? accent : (isSelected ? accent.opacity(0.55) : Color.clear), lineWidth: 1.5)
                    )
            )
            .background(
                GeometryReader { geo in
                    Color.clear.preference(
                        key: ItemFramePreferenceKey.self,
                        value: [item.id: geo.frame(in: .named(coordSpaceName))]
                    )
                }
            )
            .contentShape(Rectangle())
            .onHover { hovering in
                pane.hoveredRowID = hovering ? item.id : (pane.hoveredRowID == item.id ? nil : pane.hoveredRowID)
            }
            .onTapGesture(count: 2) {
                viewModel.openItem(item)
            }
            .onTapGesture(count: 1) {
                let flags = NSApp.currentEvent?.modifierFlags ?? []
                pane.handleClick(on: item, modifiers: flags, showHidden: viewModel.showHiddenFiles)
            }
            .onDrag {
                makeItemProvider(for: item)
            }
            .onDrop(
                of: [UTType.fileURL, UTType.plainText],
                isTargeted: Binding(
                    get: { pane.hoveredFolderDropID == item.id },
                    set: { targeted in
                        if item.isDirectory {
                            pane.hoveredFolderDropID = targeted ? item.id : (pane.hoveredFolderDropID == item.id ? nil : pane.hoveredFolderDropID)
                        }
                    }
                )
            ) { providers in
                guard item.isDirectory else { return false }
                return handleDrop(providers: providers, destinationDirectory: item.path)
            }
            .contextMenu {
                itemContextMenu(item)
            }
    }

    private func gridTileContent(item: FileItem, isSelected: Bool, isHovered: Bool, thumbnail: NSImage?) -> some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                FileIconBadge(item: item, size: 58, thumbnail: thumbnail)
                if isHovered && !item.isDirectory {
                    Button {
                        viewModel.previewItem(item)
                    } label: {
                        Image(systemName: "eye.fill")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(4)
                            .background(Circle().fill(accent))
                    }
                    .buttonStyle(.plain)
                    .offset(x: 5, y: -5)
                }
            }

            Text(item.name)
                .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(item.isHidden ? .secondary : .primary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .truncationMode(.middle)
                .frame(height: 29, alignment: .top)

            Text(item.isDirectory ? "Folder" : DroidFormatters.byteSize(item.size))
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Footer

    private var paneFooter: some View {
        HStack(spacing: 8) {
            Text("\(visibleItems.count) item\(visibleItems.count == 1 ? "" : "s")")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            if selectedCount > 0 {
                Text("·")
                    .foregroundStyle(.tertiary)
                if selectedBytes > 0 {
                    Text("\(selectedCount) selected (\(DroidFormatters.byteSize(selectedBytes)))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(accent)
                } else {
                    Text("\(selectedCount) selected")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(accent)
                }
            }

            Spacer()

            if selectedCount > 0 {
                Button {
                    let chosen = pane.selectedItems(showHidden: viewModel.showHiddenFiles)
                    if let first = chosen.first {
                        viewModel.previewItem(first)
                    }
                } label: {
                    Label("Preview", systemImage: "eye")
                        .font(.system(size: 11, weight: .medium))
                }
                .controlSize(.mini)

                if viewModel.isDeviceReady {
                    if pane.location == .android {
                        Button {
                            viewModel.downloadSelectedAskingLocation()
                        } label: {
                            Label("Download To…", systemImage: "arrow.down.circle.fill")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(DroidTheme.androidGreen)
                        .controlSize(.mini)
                    } else {
                        Button {
                            onTransferSelected()
                        } label: {
                            HStack(spacing: 4) {
                                Text("Send to Phone")
                                Image(systemName: "arrow.right")
                            }
                            .font(.system(size: 11, weight: .semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(DroidTheme.macBlue)
                        .controlSize(.mini)
                    }
                }
            } else {
                Text(pane.location == .android ? "Drag on empty area to multi-select" : "Drag files onto Android to send")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(DroidTheme.chromeBackground)
    }

    // MARK: - States & Drop Overlay

    private var dropOverlay: some View {
        let isMacPane = pane.location == .mac
        let label = isMacPane
            ? "Drop to copy into \(POSIXPath.lastComponent(of: pane.currentPath))"
            : "Drop to send to \(POSIXPath.lastComponent(of: pane.currentPath))"
        return RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(accent.opacity(0.11))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(accent, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
            )
            .overlay(
                VStack(spacing: 8) {
                    Image(systemName: isMacPane ? "arrow.down.to.line.circle.fill" : "arrow.up.to.line.circle.fill")
                        .font(.system(size: 38))
                        .foregroundStyle(accent)
                    Text(label)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("No file size limit · Full USB speed")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(22)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(DroidTheme.elevatedCard)
                        .shadow(color: .black.opacity(0.2), radius: 12, x: 0, y: 4)
                )
            )
            .padding(10)
            .allowsHitTesting(false)
    }

    private var emptyFolderView: some View {
        VStack(spacing: 12) {
            Image(systemName: pane.searchText.isEmpty ? "folder" : "magnifyingglass")
                .font(.system(size: 34))
                .foregroundStyle(.tertiary)
            Text(pane.searchText.isEmpty ? "This folder is empty" : "No matches for “\(pane.searchText)”")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.secondary)
            if pane.searchText.isEmpty {
                Text(pane.location == .android ? "Drag files here from your Mac or Finder to transfer." : "Drag files here from your Android phone to pull.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                if pane.location == .android && viewModel.isDeviceReady {
                    Button {
                        viewModel.chooseAndSendFilesFromMac()
                    } label: {
                        Label("Choose Files from Mac…", systemImage: "plus.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DroidTheme.androidGreen)
                    .controlSize(.small)
                    .padding(.top, 4)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorStateView(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 28))
                .foregroundStyle(.orange)
            Text("Couldn’t open folder")
                .font(.system(size: 13.5, weight: .semibold))
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            Button("Try Again", action: onRefresh)
                .controlSize(.small)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Context Menus

    @ViewBuilder
    private func itemContextMenu(_ item: FileItem) -> some View {
        let targetItems: [FileItem] = pane.selectedIDs.contains(item.id)
            ? pane.selectedItems(showHidden: viewModel.showHiddenFiles)
            : [item]

        if item.isDirectory {
            Button("Open Folder") { viewModel.openItem(item) }
        } else if item.location == .mac {
            Button("Open") { viewModel.openItem(item) }
        }

        if targetItems.count == 1 && !item.isDirectory {
            Button("Preview") { viewModel.previewItem(item) }
        }

        if viewModel.isDeviceReady {
            if pane.location == .mac {
                Button("Send \(targetItems.count > 1 ? "\(targetItems.count) Items " : "")to Android") {
                    viewModel.pushURLsToAndroid(
                        targetItems.map { URL(fileURLWithPath: $0.path) },
                        destinationDirectory: viewModel.androidPane.currentPath
                    )
                }
            } else {
                Button("Download To… (Choose Folder)") {
                    viewModel.downloadItemsAskingLocation(targetItems)
                }
                Button("Pull \(targetItems.count > 1 ? "\(targetItems.count) Items " : "")to Current Mac Folder") {
                    viewModel.pullItemsToMac(targetItems, destinationDirectory: viewModel.macPane.currentPath)
                }
            }
        }

        Divider()

        if pane.location == .mac {
            Button("Reveal in Finder") { viewModel.revealInFinder(item.path) }
        }
        Button("Copy Path") { viewModel.copyPath(item.path) }

        if targetItems.count == 1 {
            Button("Rename…") { viewModel.promptRename(item: item) }
        }
        Button("New Folder…") { viewModel.promptNewFolder(location: pane.location) }

        Divider()

        Button(pane.location == .mac ? "Move to Trash…" : "Delete Permanently…", role: .destructive) {
            viewModel.promptDelete(items: targetItems)
        }
    }

    @ViewBuilder
    private var paneBackgroundContextMenu: some View {
        Button("Select All") { pane.selectAll(showHidden: viewModel.showHiddenFiles) }
        Button("New Folder…") { viewModel.promptNewFolder(location: pane.location) }
        Button("Refresh", action: onRefresh)
        Button(viewModel.showHiddenFiles ? "Hide Hidden Files" : "Show Hidden Files") {
            viewModel.showHiddenFiles.toggle()
        }
        if pane.location == .mac {
            Divider()
            Button("Reveal Current Folder in Finder") {
                viewModel.revealInFinder(pane.currentPath)
            }
        }
        Divider()
        Button("Copy Folder Path") {
            viewModel.copyPath(pane.currentPath)
        }
    }

    // MARK: - Drag & Drop Plumbing

    private func makeItemProvider(for item: FileItem) -> NSItemProvider {
        let itemsToDrag: [FileItem]
        if pane.selectedIDs.contains(item.id) {
            itemsToDrag = pane.selectedItems(showHidden: viewModel.showHiddenFiles)
        } else {
            pane.selectedIDs = [item.id]
            pane.lastClickedID = item.id
            itemsToDrag = [item]
        }

        viewModel.activeDragPayloads = itemsToDrag.map(\.dragPayloadItem)

        if item.location == .mac {
            let url = URL(fileURLWithPath: item.path)
            let provider = NSItemProvider(object: url as NSURL)
            provider.suggestedName = item.name
            return provider
        } else {
            let provider = NSItemProvider()
            provider.suggestedName = item.name
            if let encoded = try? JSONEncoder().encode(itemsToDrag.map(\.dragPayloadItem)),
               let jsonString = String(data: encoded, encoding: .utf8) {
                provider.registerObject(jsonString as NSString, visibility: .ownProcess)
            }
            let serial = viewModel.selectedDevice?.serial
            let runner = viewModel.adbRunner
            let mode = viewModel.speedMode
            let preserve = viewModel.preserveTimestamps
            let capturedItem = item
            provider.registerFileRepresentation(
                forTypeIdentifier: UTType.data.identifier,
                fileOptions: [],
                visibility: .all
            ) { completion in
                guard let serial else {
                    completion(nil, false, ADBError.deviceOffline)
                    return nil
                }
                let tempDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("DroidBridge-Drop-\(UUID().uuidString)", isDirectory: true)
                try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                let destURL = tempDir.appendingPathComponent(capturedItem.name)
                let job = TransferJob(
                    serial: serial,
                    direction: .toMac,
                    itemName: capturedItem.name,
                    sourcePath: capturedItem.path,
                    destinationDirectory: tempDir.path,
                    destinationPath: destURL.path,
                    isDirectory: capturedItem.isDirectory,
                    totalBytes: capturedItem.size,
                    speedMode: mode,
                    preserveTimestamps: preserve
                )
                let token = CancellationToken()
                let progress = Progress(totalUnitCount: Int64(max(1, capturedItem.size)))
                progress.cancellationHandler = { token.cancel() }
                Task.detached(priority: .userInitiated) {
                    do {
                        _ = try await runner.execute(job: job, cancellation: token) { p in
                            progress.completedUnitCount = Int64(min(p.bytesTransferred, UInt64(Int64.max)))
                        }
                        completion(destURL, false, nil)
                    } catch {
                        completion(nil, false, error)
                    }
                }
                return progress
            }
            return provider
        }
    }

    private func handleDrop(providers: [NSItemProvider], destinationDirectory: String) -> Bool {
        let payloads = viewModel.activeDragPayloads
        viewModel.activeDragPayloads = []

        if pane.location == .android, !payloads.isEmpty, payloads.allSatisfy({ $0.location == FileLocation.mac.rawValue }) {
            let urls = payloads.map { URL(fileURLWithPath: $0.path) }
            viewModel.pushURLsToAndroid(urls, destinationDirectory: destinationDirectory)
            return true
        }

        if pane.location == .mac, !payloads.isEmpty, payloads.allSatisfy({ $0.location == FileLocation.android.rawValue }) {
            let items = payloads.map { p in
                FileItem(
                    path: p.path,
                    name: p.name,
                    isDirectory: p.isDirectory,
                    size: p.size,
                    location: .android
                )
            }
            viewModel.pullItemsToMac(items, destinationDirectory: destinationDirectory)
            return true
        }

        let fileURLProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileURLProviders.isEmpty else { return false }

        let destDir = destinationDirectory
        let targetLocation = pane.location
        let group = DispatchGroup()
        let collected = LockedBox<[URL]>([])

        for provider in fileURLProviders {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                defer { group.leave() }
                if let urlData = data as? Data,
                   let url = URL(dataRepresentation: urlData, relativeTo: nil) {
                    collected.value.append(url)
                } else if let url = data as? URL {
                    collected.value.append(url)
                } else if let nsURL = data as? NSURL, let url = nsURL as URL? {
                    collected.value.append(url)
                }
            }
        }

        group.notify(queue: .main) {
            let urls = collected.value
            guard !urls.isEmpty else { return }
            if targetLocation == .android {
                viewModel.pushURLsToAndroid(urls, destinationDirectory: destDir)
            } else {
                var copied = 0
                for url in urls {
                    let target = POSIXPath.join(destDir, url.lastPathComponent)
                    if POSIXPath.normalize(url.path) != POSIXPath.normalize(target) {
                        try? FileManager.default.copyItem(at: url, to: URL(fileURLWithPath: target))
                        copied += 1
                    }
                }
                if copied > 0 {
                    viewModel.showToast("Copied \(copied) item\(copied == 1 ? "" : "s") into folder", style: .success)
                    viewModel.refreshMacPane()
                }
            }
        }
        return true
    }

    // MARK: - Small UI Helpers

    private func sortHeader(_ field: SortField, width: CGFloat?, alignment: Alignment) -> some View {
        Button {
            pane.toggleSort(field)
        } label: {
            HStack(spacing: 3) {
                if alignment == .trailing { Spacer(minLength: 0) }
                Text(field.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(pane.sortField == field ? .primary : .secondary)
                if pane.sortField == field {
                    Image(systemName: pane.sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(accent)
                }
                if alignment == .leading { Spacer(minLength: 0) }
            }
            .frame(width: width, alignment: alignment)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func iconButton(_ systemImage: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(0.001))
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func navButton(_ systemImage: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(disabled ? Color.secondary.opacity(0.35) : Color.primary.opacity(0.85))
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}
