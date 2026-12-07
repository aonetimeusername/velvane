import AppKit
import SwiftUI

/// What the desk items need while they live: the track playing (for "now playing") and whether the wallpaper
/// plays (videos and clocks rest while the desktop is covered).
final class EngineLive: ObservableObject {
    static let shared = EngineLive()
    @Published var nowPlaying: NowPlayingState?
    @Published var artwork: CGImage?
    @Published var playing = true
}

/// The desk items over the wallpaper of the main screen, where they are in the config. Redrawn once a second only
/// when something shows the time, and never while the desktop is covered.
struct DeskItemsOverlay: View {
    var items: [DeskItem]
    @ObservedObject var live = EngineLive.shared

    var body: some View {
        let ticks = items.contains { [.clock, .calendar].contains($0.kind) }
        TimelineView(.animation(minimumInterval: 1, paused: !ticks || !live.playing)) { tl in
            ZStack(alignment: .topLeading) {
                ForEach(items) { it in
                    DeskItemView(item: it, now: tl.date, nowPlaying: live.nowPlaying, artwork: live.artwork, live: true, playing: live.playing)
                        .offset(x: it.x, y: it.y)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}
