import Foundation

public enum ADBLocator {
    /// Default ADB server TCP port (respects ANDROID_ADB_SERVER_PORT if set).
    public static func serverPort(
        arguments: [String] = CommandLine.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> UInt16 {
        if let idx = arguments.firstIndex(of: "--adb-server-port"),
           idx + 1 < arguments.count,
           let port = UInt16(arguments[idx + 1]), port > 0 {
            return port
        }
        if let envPort = environment["ANDROID_ADB_SERVER_PORT"],
           let port = UInt16(envPort), port > 0 {
            return port
        }
        return 5037
    }

    /// Finds the best executable `adb` path: app bundle first, then Homebrew / Android SDK / PATH.
    public static func findADBBinary() -> String? {
        let fm = FileManager.default
        var candidates: [String] = []

        if let bundled = Bundle.main.url(forResource: "adb", withExtension: nil)?.path {
            candidates.append(bundled)
        }

        // Also check relative to executable when running from Contents/MacOS/
        let execURL = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let contentsResources = execURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/adb").path
        candidates.append(contentsResources)

        candidates.append(contentsOf: [
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb",
            (NSHomeDirectory() as NSString).appendingPathComponent("Library/Android/sdk/platform-tools/adb"),
            "/usr/bin/adb"
        ])

        if let envHome = ProcessInfo.processInfo.environment["ANDROID_HOME"] {
            candidates.append((envHome as NSString).appendingPathComponent("platform-tools/adb"))
        }
        if let envSDK = ProcessInfo.processInfo.environment["ANDROID_SDK_ROOT"] {
            candidates.append((envSDK as NSString).appendingPathComponent("platform-tools/adb"))
        }

        for path in candidates where fm.isExecutableFile(atPath: path) {
            return path
        }

        // Fallback: search PATH
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                let candidate = String(dir) + "/adb"
                if fm.isExecutableFile(atPath: candidate) {
                    return candidate
                }
            }
        }
        return nil
    }
}
