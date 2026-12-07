import SwiftUI

/// A picture filling its frame.
struct PhotoFill: View {
    var image: CGImage?
    var body: some View {
        GeometryReader { g in
            if let image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: g.size.width, height: g.size.height).clipped()
            } else {
                ZStack { Color.black; Image(systemName: "photo").font(.system(size: 28)).foregroundStyle(.white.opacity(0.35)) }
            }
        }
    }
}

/// Now playing as a tile: artwork full bleed, title and artist on a soft shade.
struct NowPlayingTileView: View {
    var state: NowPlayingState?
    var artwork: CGImage?
    var wide = false

    var body: some View {
        GeometryReader { g in
            let k = g.size.height / 164
            ZStack(alignment: .bottomLeading) {
                PhotoFill(image: artwork)
                LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 2 * k) {
                    HStack(spacing: 4 * k) {
                        Image(systemName: state?.playing == true ? "waveform" : "pause.fill").font(.system(size: 10 * k, weight: .bold))
                        Text((state?.source ?? "Not playing").uppercased()).font(.system(size: 9 * k, weight: .semibold)).tracking(1.2 * k)
                    }
                    .opacity(0.75)
                    Text(state?.title ?? "Play something in Spotify or Music").font(.system(size: (wide ? 17 : 14) * k, weight: .bold)).lineLimit(2)
                    if let a = state?.artist, !a.isEmpty { Text(a).font(.system(size: 11 * k)).opacity(0.8).lineLimit(1) }
                }
                .foregroundStyle(.white)
                .padding(12 * k)
            }
        }
    }
}
