import AppKit
import OSLog
import CoreServices
import Foundation

/// Player controls and their answers, readable with `log show --predicate 'subsystem == "velvane.island"'`.
private let playerLog = Logger(subsystem: "velvane.island", category: "player")
private func say(_ s: String) { playerLog.notice("\(s, privacy: .public)") }

/// Watches Spotify and Music through the notifications they broadcast to every app (no permission needed),
/// fetches artwork from their public catalogues, and sends play/pause/next/previous with Apple Events
/// (macOS asks the user once per app the first time a control is used).
final class NowPlayingMonitor {
    private(set) var state: NowPlayingState?
    private(set) var artwork: CGImage?
    var onChange: ((NowPlayingState?, CGImage?) -> Void)?
    private var artworkKey: String?
    private let spotifyName: String
    private let musicName: String
    /// Tests turn these off: no network requests for covers, nothing written to the shared folder.
    var fetchArtwork = true
    var persist = true

    /// The notification names are the players' own; tests pass private names so nothing else on the Mac reacts.
    init(spotifyName: String = "com.spotify.client.PlaybackStateChanged", musicName: String = "com.apple.Music.playerInfo") {
        self.spotifyName = spotifyName
        self.musicName = musicName
    }

    deinit { DistributedNotificationCenter.default().removeObserver(self) }

    func start() {
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(spotify(_:)), name: .init(spotifyName), object: nil)
        dnc.addObserver(self, selector: #selector(music(_:)), name: .init(musicName), object: nil)
        if persist, let saved = NowPlayingState.load(), Date().timeIntervalSince(saved.updated) < 3600 {
            state = saved
            artwork = ImageLoader.cgImage(AppGroup.nowPlayingArtworkURL, maxPixel: 600)
        }
    }

    @objc private func spotify(_ n: Notification) { handle(Self.parseSpotify(n.userInfo ?? [:], now: Date())) }
    /// --hidden-check: a parsed track goes through the same state, saving and cover download as a notification.
    func inject(_ state: NowPlayingState) { handle(state) }
    @objc private func music(_ n: Notification) { handle(Self.parseMusic(n.userInfo ?? [:], now: Date())) }

    // MARK: parsing (static, tested)

    static func parseSpotify(_ info: [AnyHashable: Any], now: Date) -> NowPlayingState? {
        let stateText = info["Player State"] as? String ?? ""
        if stateText == "Stopped" { return nil }
        guard let title = info["Name"] as? String, !title.isEmpty else { return nil }
        let ms = (info["Duration"] as? NSNumber)?.doubleValue ?? 0
        return NowPlayingState(source: "Spotify", title: title, artist: info["Artist"] as? String ?? "", album: info["Album"] as? String ?? "",
                               duration: ms / 1000, position: (info["Playback Position"] as? NSNumber)?.doubleValue ?? 0,
                               playing: stateText == "Playing", updated: now, trackID: info["Track ID"] as? String)
    }

    static func parseMusic(_ info: [AnyHashable: Any], now: Date) -> NowPlayingState? {
        let stateText = info["Player State"] as? String ?? ""
        if stateText == "Stopped" { return nil }
        guard let title = info["Name"] as? String, !title.isEmpty else { return nil }
        let ms = (info["Total Time"] as? NSNumber)?.doubleValue ?? 0
        let id = (info["PersistentID"] as? NSNumber).map { String($0.int64Value) }
        return NowPlayingState(source: "Music", title: title, artist: info["Artist"] as? String ?? "", album: info["Album"] as? String ?? "",
                               duration: ms / 1000, position: 0, playing: stateText == "Playing", updated: now, trackID: id)
    }

    /// Spotify track id from "spotify:track:<id>".
    static func spotifyTrackID(_ uri: String?) -> String? {
        guard let uri, uri.hasPrefix("spotify:track:") else { return nil }
        return String(uri.dropFirst("spotify:track:".count))
    }

    // MARK: state

    private func handle(_ new: NowPlayingState?) {
        var new = new
        // Music doesn't report the position; keep counting from where it was for the same track
        if let n = new, n.source == "Music", let old = state, old.source == "Music", old.trackID == n.trackID {
            new?.position = old.position(at: n.updated)
        }
        state = new
        if persist { if let new { try? new.save() } else { try? FileManager.default.removeItem(at: AppGroup.nowPlayingURL) } }
        let key = new.map { "\($0.source)|\($0.trackID ?? $0.title)|\($0.album)" }
        if key != artworkKey {
            artworkKey = key
            artwork = nil
            if let new, fetchArtwork { Task { await self.loadArtwork(for: new, key: key) } }
        }
        onChange?(state, artwork)
    }

    private func loadArtwork(for s: NowPlayingState, key: String?) async {
        var url: URL?
        if s.source == "Spotify", let id = Self.spotifyTrackID(s.trackID),
           let api = URL(string: "https://open.spotify.com/oembed?url=https://open.spotify.com/track/\(id)"),
           let (data, _) = try? await URLSession.shared.data(from: api),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let thumb = json["thumbnail_url"] as? String {
            url = URL(string: thumb)
        } else if !s.artist.isEmpty || !s.album.isEmpty {
            var c = URLComponents(string: "https://itunes.apple.com/search")!
            c.queryItems = [.init(name: "term", value: "\(s.artist) \(s.album)"), .init(name: "entity", value: "album"), .init(name: "limit", value: "1")]
            if let api = c.url, let (data, _) = try? await URLSession.shared.data(from: api),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let first = (json["results"] as? [[String: Any]])?.first, let a = first["artworkUrl100"] as? String {
                url = URL(string: a.replacingOccurrences(of: "100x100", with: "600x600"))
            }
        }
        guard let url, let (data, _) = try? await URLSession.shared.data(from: url) else { return }
        try? FileManager.default.createDirectory(at: AppGroup.nowPlayingArtworkURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: AppGroup.nowPlayingArtworkURL, options: .atomic)
        let img = ImageLoader.cgImage(AppGroup.nowPlayingArtworkURL, maxPixel: 600)
        await MainActor.run {
            guard key == self.artworkKey else { return }
            self.artwork = img
            self.onChange?(self.state, img)
        }
    }

    // MARK: controls

    /// Called on the main thread when a player refuses a control: the app's name and the Apple Event error
    /// (-1743: not allowed in Privacy & Security › Automation).
    var onControlFailed: ((String, Int) -> Void)?
    private let permissions = DispatchQueue(label: "velvane.player-permissions")
    private static let players = ["Spotify": "com.spotify.client", "Music": "com.apple.Music"]

    /// playpause, next, previous, `seek:<seconds>`, open (bring the player forward), or permission (only ask macOS
    /// for the right to control the running players, so its prompt shows up when the user wants it).
    func control(_ action: String) {
        if action == "permission" {
            for (app, id) in Self.players where !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
                send(nil, to: id, app: app)
            }
            return
        }
        let app = state?.source ?? "Spotify"
        guard let bundleID = Self.players[app] else { return }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        if action == "open" {
            if let running { running.activate() }
            else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
            return
        }
        guard running != nil else { return }
        let command: String
        if action.hasPrefix("seek:"), let seconds = Double(action.dropFirst(5)) {
            command = "set player position to \(Int(seconds))"
            // the players don't always say so after a jump; count on from the new place right away
            if var s = state { s.position = seconds; s.updated = Date(); state = s; if persist { try? s.save() }; onChange?(state, artwork) }
        } else if let verb = ["playpause": "playpause", "next": "next track", "previous": "previous track"][action] {
            command = verb
        } else {
            return                                  // unknown: do nothing (never guess play/pause)
        }
        send(command, to: bundleID, app: app)
    }

    /// Runs the command through /usr/bin/osascript, off the main thread, with a time limit. The first time macOS
    /// shows its "Velvane wants to control Spotify" prompt for the real Apple Event and waits for the answer; the
    /// island keeps moving meanwhile and a stuck event can't hold up the next ones. A nil command only asks:
    /// it reads the player's state, which needs the same permission.
    private func send(_ command: String?, to bundleID: String, app: String) {
        let script = "tell application id \"\(bundleID)\" to " + (command ?? "get player state")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script]
            let err = Pipe(); p.standardError = err; p.standardOutput = Pipe()
            do { try p.run() } catch { say("couldn't run osascript: \(error.localizedDescription)"); return }
            let deadline = Date().addingTimeInterval(120)          // long enough to answer macOS's prompt
            while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
            if p.isRunning { p.terminate(); say("\(app) didn't answer \(command ?? "the permission check")"); return }
            let message = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            if p.terminationStatus == 0 { say("\(app) did \(command ?? "the permission check")"); return }
            let code = message.range(of: #"\((-?\d+)\)"#, options: .regularExpression).flatMap { Int(message[$0].dropFirst().dropLast()) } ?? 0
            say("\(app) refused \(command ?? "the permission check"): \(code) \(message.trimmingCharacters(in: .whitespacesAndNewlines))")
            DispatchQueue.main.async { self?.onControlFailed?(app, code) }
        }
    }
}
