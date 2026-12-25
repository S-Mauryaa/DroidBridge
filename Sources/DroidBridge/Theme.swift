import SwiftUI
import AppKit
import DroidBridgeCore

enum DroidTheme {
    // Brand accents
    static let androidGreen = Color(red: 0.16, green: 0.74, blue: 0.46)
    static let androidGreenDark = Color(red: 0.10, green: 0.56, blue: 0.34)
    static let macBlue = Color(red: 0.22, green: 0.52, blue: 0.98)
    static let accentGradient = LinearGradient(
        colors: [macBlue, androidGreen],
        startPoint: .leading,
        endPoint: .trailing
    )

    // Layered adaptive surfaces (solid opaque colors eliminate Core Animation flicker artifacts)
    static let canvasBackground = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(calibratedRed: 0.09, green: 0.095, blue: 0.11, alpha: 1.0)
            : NSColor(calibratedRed: 0.985, green: 0.988, blue: 0.995, alpha: 1.0)
    })

    static let sidebarBackground = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(calibratedRed: 0.115, green: 0.12, blue: 0.138, alpha: 1.0)
            : NSColor(calibratedRed: 0.945, green: 0.952, blue: 0.968, alpha: 1.0)
    })

    static let chromeBackground = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(calibratedRed: 0.125, green: 0.132, blue: 0.152, alpha: 1.0)
            : NSColor(calibratedRed: 0.962, green: 0.968, blue: 0.98, alpha: 1.0)
    })

    static let elevatedCard = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(calibratedRed: 0.145, green: 0.152, blue: 0.175, alpha: 1.0)
            : NSColor.white
    })

    static let borderSubtle = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.085)
            : NSColor.black.withAlphaComponent(0.08)
    })

    static let dividerLine = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.09)
            : NSColor.black.withAlphaComponent(0.09)
    })

    static func iconName(for item: FileItem) -> String {
        if item.isDirectory {
            if item.isSymlink { return "folder.fill.badge.gearshape" }
            switch item.name.lowercased() {
            case "dcim", "camera", "pictures", "screenshots": return "photo.on.rectangle.angled"
            case "download", "downloads": return "arrow.down.circle.fill"
            case "movies", "video", "videos": return "film.stack.fill"
            case "music", "audio", "podcasts", "ringtones": return "music.note.list"
            case "documents": return "doc.text.fill"
            case "desktop": return "menubar.dock.rectangle"
            default: return "folder.fill"
            }
        }
        switch item.category {
        case .folder: return "folder.fill"
        case .video: return "film.fill"
        case .audio: return "music.note"
        case .image: return "photo.fill"
        case .document:
            return item.fileExtension == "pdf" ? "doc.richtext.fill" : "doc.text.fill"
        case .archive: return "archivebox.fill"
        case .apk: return "shippingbox.fill"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .other: return "doc.fill"
        }
    }

    static func iconColor(for item: FileItem) -> Color {
        if item.isDirectory {
            return item.location == .android ? androidGreen : macBlue
        }
        switch item.category {
        case .folder: return macBlue
        case .video: return Color(red: 0.62, green: 0.36, blue: 0.96)
        case .audio: return Color(red: 0.95, green: 0.30, blue: 0.46)
        case .image: return Color(red: 0.98, green: 0.56, blue: 0.16)
        case .document: return item.fileExtension == "pdf" ? Color(red: 0.92, green: 0.28, blue: 0.26) : Color(red: 0.28, green: 0.55, blue: 0.92)
        case .archive: return Color(red: 0.84, green: 0.58, blue: 0.18)
        case .apk: return androidGreen
        case .code: return Color(red: 0.12, green: 0.70, blue: 0.78)
        case .other: return Color.secondary
        }
    }

    static func storageColor(for fraction: Double) -> Color {
        if fraction >= 0.92 { return Color(red: 0.92, green: 0.26, blue: 0.24) }
        if fraction >= 0.78 { return Color(red: 0.96, green: 0.62, blue: 0.14) }
        return androidGreen
    }
}

/// Custom drag payload identifier for internal dual-pane transfers.
struct DragPayloadItem: Codable, Hashable {
    let location: String
    let path: String
    let name: String
    let isDirectory: Bool
    let size: UInt64
}

extension FileItem {
    var dragPayloadItem: DragPayloadItem {
        DragPayloadItem(
            location: location.rawValue,
            path: path,
            name: name,
            isDirectory: isDirectory,
            size: size
        )
    }

    var isPreviewableMediaOrDoc: Bool {
        guard !isDirectory else { return false }
        let previewExts: Set<String> = [
            "jpg", "jpeg", "png", "heic", "heif", "webp", "gif", "bmp", "tiff",
            "pdf",
            "mp4", "mov", "m4v", "mp3", "m4a", "wav", "aac", "flac",
            "txt", "md", "log", "json", "xml", "csv", "yaml", "yml", "html", "css",
            "js", "ts", "py", "swift", "kt", "java", "c", "cpp", "h", "sh", "sql", "rtf"
        ]
        return previewExts.contains(fileExtension)
    }
}

/// Rounded icon squircle used in list rows and grid tiles for a crisp modern macOS look.
struct FileIconBadge: View {
    let item: FileItem
    let size: CGFloat
    var thumbnail: NSImage?

    var body: some View {
        let color = DroidTheme.iconColor(for: item)
        ZStack {
            if let thumbnail, !item.isDirectory {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                            .strokeBorder(DroidTheme.borderSubtle, lineWidth: 0.75)
                    )
            } else {
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .fill(color.opacity(item.isDirectory ? 0.16 : 0.13))
                    .frame(width: size, height: size)
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                            .strokeBorder(color.opacity(0.22), lineWidth: 0.75)
                    )
                Image(systemName: DroidTheme.iconName(for: item))
                    .font(.system(size: size * 0.50, weight: .semibold))
                    .foregroundStyle(color)
            }
        }
        .frame(width: size, height: size)
    }
}
