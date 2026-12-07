import Foundation

/// Where the app, the engine (login item) and the widgets keep shared files and how they talk.
enum AppGroup {
    static let identifier: String = (Bundle.main.object(forInfoDictionaryKey: "VelvaneAppGroup") as? String) ?? ""
    static let bundlePrefix: String = (Bundle.main.object(forInfoDictionaryKey: "VelvaneBundlePrefix") as? String) ?? "velvane"

    /// The app group container, or Application Support/Velvane for builds without a team (Sign to Run Locally):
    /// the app and the engine still work there; the sandboxed widgets then only show bundled content.
    static var container: URL {
        if !identifier.isEmpty, !identifier.hasPrefix("."),
           let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) {
            return url
        }
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Velvane", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var configURL: URL { container.appendingPathComponent("config.json") }
    /// The user's imported videos, pictures and widget photos.
    static var mediaFolder: URL {
        let u = container.appendingPathComponent("Media", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static var nowPlayingURL: URL { container.appendingPathComponent("NowPlaying/state.json") }
    static var nowPlayingArtworkURL: URL { container.appendingPathComponent("NowPlaying/artwork.jpg") }
    static var engineStateURL: URL { container.appendingPathComponent("engine-state.json") }
}

/// Cross-process signals between the app and the engine.
enum VelvaneSignal {
    static var reload: Notification.Name { .init(AppGroup.bundlePrefix + ".reload") }
    static var quit: Notification.Name { .init(AppGroup.bundlePrefix + ".quit") }
    static var control: Notification.Name { .init(AppGroup.bundlePrefix + ".control") }

    static func post(_ name: Notification.Name, _ object: String? = nil) {
        DistributedNotificationCenter.default().postNotificationName(name, object: object, deliverImmediately: true)
    }
}
