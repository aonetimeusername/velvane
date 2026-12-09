import AVFoundation
import SwiftUI

/// Whether the person let Velvane use something macOS guards (calendars, the camera).
enum IslandAccess: Equatable { case notAsked, allowed, denied }

/// The mirror page: the Mac's own camera, flipped like a mirror, on only while the page shows and only after a
/// click on its button.
struct IslandMirror {
    var access: IslandAccess = .notAsked
    var on = false
    /// The camera has started (its picture shows); until then the page says it's starting.
    var running = false
    /// The camera's picture, attached to the session before the session starts.
    var preview: AVCaptureVideoPreviewLayer?
}

/// The camera's picture: the whole frame, as a video call shows it, flipped like a mirror.
struct CameraPreview: NSViewRepresentable {
    var layer: AVCaptureVideoPreviewLayer

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        if view.layer !== layer { view.layer = layer }
    }

    /// The preview for a session that isn't running yet: attaching it then is cheap, so it can be done on the main
    /// thread, and the session's start (the slow part) builds the picture's path in one go off it.
    static func layer(for session: AVCaptureSession) -> AVCaptureVideoPreviewLayer {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = .clear
        if let c = layer.connection, c.isVideoMirroringSupported {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = true
        }
        return layer
    }
}
