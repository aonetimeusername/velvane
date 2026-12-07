import AVFoundation
import SwiftUI

/// Muted, endlessly looping video.
struct LoopingVideo: UIViewRepresentable {
    let url: URL?

    final class PlayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        var looper: AVPlayerLooper?
    }

    func makeUIView(context: Context) -> PlayerView {
        let v = PlayerView()
        v.backgroundColor = .black
        v.playerLayer.videoGravity = .resizeAspectFill
        if let url {
            let player = AVQueuePlayer()
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            v.looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            v.playerLayer.player = player
            player.play()
        }
        return v
    }

    func updateUIView(_ uiView: PlayerView, context: Context) {}
}
