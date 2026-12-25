import Foundation

public enum DeviceConnectionState: String, Sendable, Equatable {
    case device
    case unauthorized
    case offline
    case bootloader
    case recovery
    case sideload
    case unknown

    public init(adbState: String) {
        self = DeviceConnectionState(rawValue: adbState.lowercased()) ?? .unknown
    }

    public var isReady: Bool { self == .device }

    public var displayTitle: String {
        switch self {
        case .device: return "Connected"
        case .unauthorized: return "Awaiting Authorization"
        case .offline: return "Device Offline"
        case .bootloader: return "Bootloader Mode"
        case .recovery: return "Recovery Mode"
        case .sideload: return "Sideload Mode"
        case .unknown: return "Unknown State"
        }
    }
}

public struct DeviceInfo: Identifiable, Hashable, Sendable {
    public let serial: String
    public var state: DeviceConnectionState
    public var product: String?
    public var model: String?
    public var deviceCode: String?
    public var transportId: String?
    public var manufacturer: String?
    public var androidVersion: String?
    public var sdkLevel: Int?
    public var features: Set<String>
    public var storage: StorageInfo?

    public var id: String { serial }

    public init(
        serial: String,
        state: DeviceConnectionState,
        product: String? = nil,
        model: String? = nil,
        deviceCode: String? = nil,
        transportId: String? = nil,
        manufacturer: String? = nil,
        androidVersion: String? = nil,
        sdkLevel: Int? = nil,
        features: Set<String> = [],
        storage: StorageInfo? = nil
    ) {
        self.serial = serial
        self.state = state
        self.product = product
        self.model = model
        self.deviceCode = deviceCode
        self.transportId = transportId
        self.manufacturer = manufacturer
        self.androidVersion = androidVersion
        self.sdkLevel = sdkLevel
        self.features = features
        self.storage = storage
    }

    public var displayName: String {
        let cleanedModel = model?.replacingOccurrences(of: "_", with: " ")
        if let mfg = manufacturer, !mfg.isEmpty, let mdl = cleanedModel, !mdl.isEmpty {
            if mdl.lowercased().hasPrefix(mfg.lowercased()) {
                return mdl
            }
            return "\(mfg) \(mdl)"
        }
        return cleanedModel ?? product?.replacingOccurrences(of: "_", with: " ") ?? serial
    }

    public var supportsSyncV2: Bool {
        features.contains("ls_v2") && features.contains("stat_v2")
    }

    public var supportsDelayedAck: Bool {
        features.contains("delayed_ack")
    }

    public var supportsSendRecvV2: Bool {
        features.contains("sendrecv_v2")
    }

    public var isWireless: Bool {
        serial.contains(":") || serial.contains("_adb-tls-")
    }
}

public struct StorageInfo: Hashable, Sendable {
    public let totalBytes: UInt64
    public let usedBytes: UInt64
    public let availableBytes: UInt64
    public let mountPath: String

    public init(totalBytes: UInt64, usedBytes: UInt64, availableBytes: UInt64, mountPath: String) {
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.availableBytes = availableBytes
        self.mountPath = mountPath
    }

    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedBytes) / Double(totalBytes)))
    }
}

public enum FileLocation: String, Hashable, Sendable {
    case mac
    case android
}

public enum FileCategory: String, Sendable {
    case folder
    case video
    case audio
    case image
    case document
    case archive
    case apk
    case code
    case other
}

public struct FileItem: Identifiable, Hashable, Sendable {
    public let path: String
    public let name: String
    public let isDirectory: Bool
    public let isSymlink: Bool
    public let size: UInt64
    public let modifiedAt: Date?
    public let permissions: UInt32
    public let location: FileLocation

    public var id: String { "\(location.rawValue):\(path)" }

    public init(
        path: String,
        name: String,
        isDirectory: Bool,
        isSymlink: Bool = false,
        size: UInt64,
        modifiedAt: Date? = nil,
        permissions: UInt32 = 0,
        location: FileLocation
    ) {
        self.path = path
        self.name = name
        self.isDirectory = isDirectory
        self.isSymlink = isSymlink
        self.size = size
        self.modifiedAt = modifiedAt
        self.permissions = permissions
        self.location = location
    }

    public var isHidden: Bool {
        name.hasPrefix(".")
    }

    public var fileExtension: String {
        guard !isDirectory else { return "" }
        let ext = (name as NSString).pathExtension.lowercased()
        return ext
    }

    public var category: FileCategory {
        if isDirectory { return .folder }
        switch fileExtension {
        case "mp4", "mov", "mkv", "avi", "webm", "m4v", "3gp", "flv", "wmv":
            return .video
        case "mp3", "m4a", "flac", "wav", "aac", "ogg", "opus", "aiff":
            return .audio
        case "jpg", "jpeg", "png", "heic", "heif", "webp", "gif", "bmp", "tiff", "dng", "raw", "svg":
            return .image
        case "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "md", "rtf", "csv", "pages", "numbers", "key", "epub":
            return .document
        case "zip", "rar", "7z", "tar", "gz", "bz2", "xz", "dmg", "iso":
            return .archive
        case "apk", "apks", "xapk", "aab":
            return .apk
        case "swift", "py", "js", "ts", "tsx", "jsx", "json", "xml", "html", "css", "sh", "c", "cpp", "h", "kt", "java", "go", "rs", "sql", "yaml", "yml":
            return .code
        default:
            return .other
        }
    }

    public var kindDescription: String {
        if isDirectory { return isSymlink ? "Alias Folder" : "Folder" }
        let ext = fileExtension.uppercased()
        switch category {
        case .folder: return "Folder"
        case .video: return ext.isEmpty ? "Video" : "\(ext) Video"
        case .audio: return ext.isEmpty ? "Audio" : "\(ext) Audio"
        case .image: return ext.isEmpty ? "Image" : "\(ext) Image"
        case .document: return ext.isEmpty ? "Document" : "\(ext) Document"
        case .archive: return ext.isEmpty ? "Archive" : "\(ext) Archive"
        case .apk: return "Android App"
        case .code: return ext.isEmpty ? "Source File" : "\(ext) File"
        case .other: return ext.isEmpty ? "File" : "\(ext) File"
        }
    }
}

public enum SortField: String, CaseIterable, Sendable {
    case name
    case size
    case modifiedAt
    case kind

    public var title: String {
        switch self {
        case .name: return "Name"
        case .size: return "Size"
        case .modifiedAt: return "Date Modified"
        case .kind: return "Kind"
        }
    }
}

public enum ViewMode: String, CaseIterable, Sendable {
    case list
    case grid
}

public enum TransferDirection: String, Sendable {
    case toAndroid
    case toMac

    public var title: String {
        switch self {
        case .toAndroid: return "Mac → Android"
        case .toMac: return "Android → Mac"
        }
    }
}

public enum TransferSpeedMode: String, CaseIterable, Identifiable, Sendable {
    case rawMaxSpeed
    case autoSmart
    case lz4Compressed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .rawMaxSpeed: return "Fastest Uncompressed"
        case .autoSmart: return "Smart (Recommended)"
        case .lz4Compressed: return "Compress Small Files"
        }
    }

    public var subtitle: String {
        switch self {
        case .rawMaxSpeed: return "Zero compression overhead — best for videos, photos, zips & USB 3 cables"
        case .autoSmart: return "Automatically leaves media uncompressed and speeds up docs, logs & code"
        case .lz4Compressed: return "Uses fast LZ4 compression — helpful for text & code over slower USB 2 cables"
        }
    }

    /// Returns ADB flags for this transfer mode and source file extension/folder status.
    public func adbCompressionFlags(forPath path: String, isDirectory: Bool) -> [String] {
        switch self {
        case .rawMaxSpeed:
            return ["-Z"]
        case .lz4Compressed:
            return ["-z", "lz4"]
        case .autoSmart:
            if isDirectory {
                return ["-z", "lz4"]
            }
            let ext = (path as NSString).pathExtension.lowercased()
            let incompressible: Set<String> = [
                "mp4", "mov", "mkv", "avi", "webm", "m4v", "3gp",
                "jpg", "jpeg", "heic", "heif", "png", "webp", "gif",
                "mp3", "m4a", "aac", "ogg", "opus", "flac",
                "zip", "rar", "7z", "gz", "bz2", "xz", "zst",
                "apk", "apks", "xapk", "dmg", "iso", "pdf"
            ]
            return incompressible.contains(ext) ? ["-Z"] : ["-z", "lz4"]
        }
    }
}

public enum TransferConflictPolicy: String, CaseIterable, Identifiable, Sendable {
    case overwrite
    case skip
    case keepBoth

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .overwrite: return "Replace existing"
        case .skip: return "Skip existing"
        case .keepBoth: return "Keep both (rename)"
        }
    }
}

public enum TransferStatus: Equatable, Sendable {
    case queued
    case preparing
    case active
    case completed
    case cancelled
    case failed(String)

    public var isTerminal: Bool {
        switch self {
        case .completed, .cancelled, .failed: return true
        case .queued, .preparing, .active: return false
        }
    }

    public var isRunning: Bool {
        switch self {
        case .preparing, .active: return true
        default: return false
        }
    }
}

public struct TransferJob: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let serial: String
    public let direction: TransferDirection
    public let itemName: String
    public let sourcePath: String
    public let destinationDirectory: String
    public let destinationPath: String
    public let isDirectory: Bool
    public var totalBytes: UInt64
    public var transferredBytes: UInt64
    public var fractionCompleted: Double
    public var bytesPerSecond: Double
    public var peakBytesPerSecond: Double
    public var averageBytesPerSecond: Double
    public var startedAt: Date?
    public var completedAt: Date?
    public var status: TransferStatus
    public var currentSubFile: String?
    public let speedMode: TransferSpeedMode
    public let preserveTimestamps: Bool
    public let syncOnlyChanged: Bool

    public init(
        id: UUID = UUID(),
        serial: String,
        direction: TransferDirection,
        itemName: String,
        sourcePath: String,
        destinationDirectory: String,
        destinationPath: String,
        isDirectory: Bool,
        totalBytes: UInt64,
        speedMode: TransferSpeedMode = .rawMaxSpeed,
        preserveTimestamps: Bool = true,
        syncOnlyChanged: Bool = false
    ) {
        self.id = id
        self.serial = serial
        self.direction = direction
        self.itemName = itemName
        self.sourcePath = sourcePath
        self.destinationDirectory = destinationDirectory
        self.destinationPath = destinationPath
        self.isDirectory = isDirectory
        self.totalBytes = totalBytes
        self.transferredBytes = 0
        self.fractionCompleted = 0
        self.bytesPerSecond = 0
        self.peakBytesPerSecond = 0
        self.averageBytesPerSecond = 0
        self.status = .queued
        self.currentSubFile = nil
        self.speedMode = speedMode
        self.preserveTimestamps = preserveTimestamps
        self.syncOnlyChanged = syncOnlyChanged
    }

    public var etaSeconds: TimeInterval? {
        guard status == .active, bytesPerSecond > 1024, totalBytes > transferredBytes else {
            return nil
        }
        return Double(totalBytes - transferredBytes) / bytesPerSecond
    }
}

public struct BookmarkItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let path: String
    public let systemImage: String
    public let location: FileLocation

    public init(title: String, path: String, systemImage: String, location: FileLocation) {
        self.id = "\(location.rawValue):\(path)"
        self.title = title
        self.path = path
        self.systemImage = systemImage
        self.location = location
    }
}

public enum ADBError: LocalizedError, Sendable {
    case binaryNotFound
    case serverConnectionFailed(String)
    case protocolError(String)
    case deviceOffline
    case deviceUnauthorized
    case remoteError(String)
    case commandFailed(String)
    case cancelled
    case invalidPath(String)

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            return "ADB executable could not be found. Reinstall DroidBridge or install android-platform-tools via Homebrew."
        case .serverConnectionFailed(let detail):
            return "Could not connect to the ADB server: \(detail)"
        case .protocolError(let detail):
            return "ADB protocol error: \(detail)"
        case .deviceOffline:
            return "The Android device is offline. Try unplugging and reconnecting the USB cable."
        case .deviceUnauthorized:
            return "Please unlock your Android phone and tap \"Allow\" on the USB debugging prompt."
        case .remoteError(let detail):
            return detail
        case .commandFailed(let detail):
            return detail.isEmpty ? "Operation failed." : detail
        case .cancelled:
            return "Transfer cancelled."
        case .invalidPath(let path):
            return "Invalid path: \(path)"
        }
    }
}
