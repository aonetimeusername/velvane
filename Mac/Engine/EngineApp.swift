import AppKit
import WidgetKit

final class EngineApp: NSObject, NSApplicationDelegate {
    private var wallpaper: WallpaperEngine?
    private var island: IslandController?
    private let nowPlaying = NowPlayingMonitor()
    private var config = VelvaneConfig.load()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // One engine at a time. Turning on "Open at login" while the engine runs makes macOS start a second copy
        // (launchd doesn't ask LaunchServices); two would draw two wallpapers and two islands and undo each
        // other's play/pause. The newer copy leaves quietly. The hidden check runs beside the real engine on purpose.
        if !EngineDebug.hidden, let id = Bundle.main.bundleIdentifier {
            let me = ProcessInfo.processInfo.processIdentifier
            if NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0.processIdentifier != me && !$0.isTerminated }) {
                exit(0)
            }
        }
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(reload), name: VelvaneSignal.reload, object: nil)
        dnc.addObserver(self, selector: #selector(quit), name: VelvaneSignal.quit, object: nil)
        // the hidden check must not act on the real island's buttons (two engines would undo each other's play/pause)
        if !EngineDebug.hidden { dnc.addObserver(self, selector: #selector(control(_:)), name: VelvaneSignal.control, object: nil) }
        // other apps' live activities for the island (docs/ISLAND-ACTIVITIES.md)
        if !EngineDebug.hidden {
            for name in [IslandActivity.channel, IslandActivity.legacyChannel] {
                dnc.addObserver(self, selector: #selector(activity(_:)), name: name, object: nil)
            }
        }
        nowPlaying.onChange = { [weak self] state, artwork in
            self?.island?.update(nowPlaying: state, artwork: artwork)
            EngineLive.shared.nowPlaying = state; EngineLive.shared.artwork = artwork
            WidgetCenter.shared.reloadTimelines(ofKind: "vitrina.nowplaying")
        }
        nowPlaying.onControlFailed = { [weak self] app, code in
            if code == -1743 || code == -1744 { self?.island?.notice(.needsPermission(app)) }
        }
        nowPlaying.start()
        EngineLive.shared.nowPlaying = nowPlaying.state; EngineLive.shared.artwork = nowPlaying.artwork
        apply()
        if EngineDebug.hidden { runHiddenCheck() }
    }

    /// --hidden-check: shows a sample track in the island, reports the window numbers with the island small, then
    /// open, and quits. The windows sit under the desktop picture the whole time (see EngineDebug).
    private func runHiddenCheck() {
        let env = ProcessInfo.processInfo.environment
        if let uri = env["VELVANE_CHECK_TRACK"] {
            // a real Spotify catalogue track: the cover comes the normal way (oEmbed, download, island)
            let track = NowPlayingState(source: "Spotify", title: env["VELVANE_CHECK_TITLE"] ?? "Spotify track", artist: env["VELVANE_CHECK_ARTIST"] ?? "",
                                        album: "", duration: 200, position: 60, playing: true, updated: Date(), trackID: uri)
            nowPlaying.inject(track)
        } else {
            var track = NowPlayingState.sample
            track.updated = Date()
            let art = Catalog.file("sets/nature/sea.jpg").flatMap { ImageLoader.cgImage($0, maxPixel: 300) }
            island?.update(nowPlaying: track, artwork: art)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { EngineDebug.reportWindows("compact") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { self.island?.debugHover(true) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 7) { EngineDebug.reportWindows("expanded") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { self.island?.debugClickPlay() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 11) { self.quit() }
    }

    /// Re-read the config and bring every part in line with it.
    @objc func reload() {
        config = VelvaneConfig.load()
        apply()
    }

    private func apply() {
        if config.wallpaperEnabled || !config.tiles.isEmpty {
            if wallpaper == nil {
                let w = WallpaperEngine()
                w.onStateChange = { [weak self] playing, why in self?.writeState(playing: playing, reason: why) }
                wallpaper = w
            }
            wallpaper?.configure(config)
        } else {
            wallpaper?.stop(); wallpaper = nil
            writeState(playing: false, reason: "wallpaper off")
        }
        if config.island.enabled {
            if island == nil { island = IslandController() }
            island?.configure(config.island)
            island?.update(nowPlaying: nowPlaying.state, artwork: nowPlaying.artwork)
        } else {
            island?.close(); island = nil
        }
        // With everything switched off the engine still stays: it keeps the Now playing widget current, and it
        // costs nothing while idle. Quit (menu bar or Settings) stops it.
    }

    @objc func activity(_ n: Notification) {
        guard let json = n.object as? String else { return }
        island?.receiveActivity(json)
    }

    @objc func control(_ n: Notification) {
        guard let action = n.object as? String else { return }
        islandLog.notice("engine control \(action, privacy: .public)")
        nowPlaying.control(action)
    }

    @objc func quit() {
        wallpaper?.stop(); island?.close()
        writeState(playing: false, reason: "quit")
        NSApp.terminate(nil)
    }

    private func writeState(playing: Bool, reason: String) {
        let d: [String: Any] = ["playing": playing, "reason": reason, "pid": ProcessInfo.processInfo.processIdentifier,
                                "island": island != nil, "at": ISO8601DateFormatter().string(from: Date())]
        if let data = try? JSONSerialization.data(withJSONObject: d, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: AppGroup.engineStateURL, options: .atomic)
        }
    }
}
