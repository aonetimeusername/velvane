import AppKit
import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

/// App state: the shared config (saved and pushed to the engine on every change), the catalog and the engine.
@MainActor
final class AppModel: ObservableObject {
    @Published var config: VelvaneConfig { didSet { if config != oldValue { save() } } }
    @Published private(set) var manifest = Catalog.manifest()
    @Published private(set) var media: [String] = []
    @Published private(set) var engineState = "not running"
    @Published var loginEnabled = false
    /// macOS widgets on the desktop (the Desk shows them where they are) and a word while they're being changed.
    @Published var placedWidgets: [DesktopWidgets.Placed] = []
    @Published var widgetMessage: String?
    /// macOS keeps Velvane from reading where the widgets are (the Desk says so and shows how to allow it).
    @Published var widgetsBlocked = false
    private var stateTimer: Timer?
    /// A preview model (screenshots) never writes the user's config or signals the engine.
    private let preview: Bool
    var isPreview: Bool { preview }
    /// What plays, for the Desk; screenshots and previews always show the sample track and cover.
    var deskNowPlaying: NowPlayingState? { preview ? .sample : NowPlayingState.load() }
    var deskArtwork: CGImage? { preview ? SampleArt.image : Thumbs.image(AppGroup.nowPlayingArtworkURL, 300) }

    /// Screenshots of other Macs: a 16:9 screen without a notch, say (nil: this Mac, or the sample MacBook).
    var deskOverride: DeskGeometry?

    init(preview: Bool = false) {
        self.preview = preview
        config = preview ? VelvaneConfig() : VelvaneConfig.load()
        if !preview {
            refreshMedia()
            loginEnabled = engineService.status == .enabled
            stateTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in Task { @MainActor in self?.readEngineState() } }
            readEngineState()
        }
    }

    var engineService: SMAppService { SMAppService.loginItem(identifier: AppGroup.bundlePrefix + ".engine") }

    private func save() {
        guard !preview else { return }
        try? config.save()
        VelvaneSignal.post(VelvaneSignal.reload)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: engine

    var engineURL: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Library/LoginItems/VelvaneEngine.app") }

    func startEngine() {
        let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = false
        NSWorkspace.shared.openApplication(at: engineURL, configuration: cfg) { _, _ in }
    }

    func stopEngine() { VelvaneSignal.post(VelvaneSignal.quit) }

    func setLaunchAtLogin(_ on: Bool) {
        do { if on { try engineService.register() } else { try engineService.unregister() } } catch { NSLog("Velvane login item: \(error)") }
        loginEnabled = engineService.status == .enabled
        // Switching it off ends the copy macOS started at login. If that was the one running, start it again from
        // here (when another copy is still running, the new one leaves at once).
        if !on, config.onboarded {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                self?.startEngine()
            }
        }
    }

    private func readEngineState() {
        guard let d = try? Data(contentsOf: AppGroup.engineStateURL),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { engineState = "not running"; return }
        let pid = (j["pid"] as? Int).map { pid_t($0) } ?? 0
        let alive = pid > 0 && kill(pid, 0) == 0
        engineState = alive ? (j["reason"] as? String ?? "running") : "not running"
    }

    // MARK: media

    func refreshMedia() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: AppGroup.mediaFolder.path)) ?? []
        media = names.filter { !$0.hasPrefix(".") }.sorted()
    }

    static func isVideo(_ name: String) -> Bool { ["mp4", "mov", "m4v"].contains((name as NSString).pathExtension.lowercased()) }

    /// Copies a file into the media folder and returns its name there.
    @discardableResult
    func importFile(_ url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        guard ["mp4", "mov", "m4v", "jpg", "jpeg", "png", "heic", "tiff"].contains(ext) else { return nil }
        let name = "\(UUID().uuidString.prefix(8))-\(url.deletingPathExtension().lastPathComponent.prefix(40)).\(ext)"
        do { try FileManager.default.copyItem(at: url, to: AppGroup.mediaFolder.appendingPathComponent(name)) } catch { return nil }
        refreshMedia()
        return name
    }

    func useMedia(_ name: String) {
        config.wallpaper = WallpaperChoice(kind: Self.isVideo(name) ? .video : .image, value: name, motion: config.wallpaper.motion)
        config.wallpaperEnabled = true
    }

    func deleteMedia(_ name: String) {
        try? FileManager.default.removeItem(at: AppGroup.mediaFolder.appendingPathComponent(name))
        if config.wallpaper.value == name { config.wallpaper = WallpaperChoice() }
        config.photos.removeAll { $0 == name }
        refreshMedia()
    }

    func chooseFiles(types: [UTType], multiple: Bool) -> [URL] {
        let p = NSOpenPanel()
        p.allowedContentTypes = types; p.allowsMultipleSelection = multiple; p.canChooseDirectories = false
        return p.runModal() == .OK ? p.urls : []
    }

    /// The still picture of the current wallpaper (for the system desktop picture and previews).
    var currentStill: URL? {
        switch config.wallpaper.kind {
        case .bundled: return manifest.wallpapers.first { $0.id == config.wallpaper.value }.flatMap { Catalog.file($0.still) }
        case .image: return AppGroup.mediaFolder.appendingPathComponent(config.wallpaper.value)
        case .video: return nil
        }
    }

    /// Sets the still as the regular desktop picture on every screen (shown whenever the engine isn't running).
    func setSystemDesktopPicture() {
        guard let still = currentStill else { return }
        for s in NSScreen.screens { try? NSWorkspace.shared.setDesktopImageURL(still, for: s, options: [:]) }
    }
}
