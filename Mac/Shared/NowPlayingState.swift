import Foundation

/// What plays now, written by the engine for the island and the widgets.
struct NowPlayingState: Codable, Equatable {
    var source: String          // "Spotify" or "Music"
    var title: String
    var artist: String
    var album: String
    var duration: Double        // seconds, 0 when unknown
    var position: Double        // seconds at `updated`
    var playing: Bool
    var updated: Date
    var trackID: String?

    func position(at now: Date) -> Double {
        let p = playing ? position + now.timeIntervalSince(updated) : position
        return duration > 0 ? min(max(0, p), duration) : max(0, p)
    }

    static func load() -> NowPlayingState? {
        guard let d = try? Data(contentsOf: AppGroup.nowPlayingURL) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(NowPlayingState.self, from: d)
    }

    func save() throws {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: AppGroup.nowPlayingURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try enc.encode(self).write(to: AppGroup.nowPlayingURL, options: .atomic)
    }

    static let sample = NowPlayingState(source: "Spotify", title: "Midnight Silver", artist: "Harbour Lights", album: "Night Desk",
                                        duration: 214, position: 81, playing: true, updated: .now, trackID: nil)
}
