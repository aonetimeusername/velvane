import AVFoundation
import ImagePlayground
import SwiftUI

/// A video's first frame, for thumbnails.
enum VideoThumb {
    static func image(_ url: URL) -> CGImage? {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 520, height: 520)
        var result: CGImage?
        let done = DispatchSemaphore(value: 0)
        g.generateCGImageAsynchronously(for: .zero) { image, _, _ in result = image; done.signal() }
        _ = done.wait(timeout: .now() + 2)
        return result
    }
}

/// Apple's on-device image generation (Apple Intelligence Macs); hidden where it can't generate.
@available(macOS 15.2, *)
struct PlaygroundButton: View {
    var onImage: (URL) -> Void
    /// Screenshots show the button whatever the Mac can do.
    var alwaysShow = false
    @Environment(\.supportsImagePlayground) private var supported
    @State private var generation: PlaygroundAvailability.Generation = .unknown
    @State private var open = false
    var body: some View {
        if alwaysShow || PlaygroundAvailability.showsButton(sheetSupported: supported, generation: generation) {
            WordButton("Make one with Image Playground", weight: .regular) { open = true }
                .help("Make a picture on this Mac with Image Playground")
                .imagePlaygroundSheet(isPresented: $open, concepts: [.text("dark, elegant, black and white desktop wallpaper")]) { url in onImage(url) }
        } else {
            Color.clear.frame(width: 0, height: 0).task { generation = await PlaygroundAvailability.probe() }
        }
    }
}

/// The island on its own with a sample track, for screenshots.
struct IslandPreview: View {
    var mode: IslandModel.Mode
    var body: some View {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)      // fixed, so previews and screenshots don't change
        var np = NowPlayingState.sample
        np.updated = now
        var m = IslandModel(mode: mode, notch: CGSize(width: 180, height: 32), nowPlaying: np, artwork: SampleArt.image, now: now)
        m.battery = IslandBattery(percent: 82, pluggedIn: false, charging: false)
        return IslandView(model: m)
            .frame(width: m.size(for: .expanded).width, height: m.size(for: .expanded).height, alignment: .top)
    }
}

/// A cover for previews and screenshots: the moonlit sea from the bundled set, sharp enough for a wide widget.
enum SampleArt {
    static let image: CGImage? = {
        if let u = Catalog.file("sets/nature/sea.jpg") { return ImageLoader.cgImage(u, maxPixel: 800) }
        return nil
    }()
}
