import AVFoundation
import SwiftUI

/// Whether the person let Velvane use something macOS guards (calendars, the camera).
enum IslandAccess: Equatable { case notAsked, allowed, denied }

/// The mirror page: the Mac's own camera, flipped like a mirror, on only while the page shows and only after a
/// click on its button.
struct IslandMirror {
    var access: IslandAccess = .notAsked
    var on = false
    var session: AVCaptureSession?
}

/// The camera's picture, flipped like a mirror, filling its frame.
struct CameraPreview: NSViewRepresentable {
    var session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        view.layer = layer
        view.wantsLayer = true
        mirror(layer)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let layer = view.layer as? AVCaptureVideoPreviewLayer else { return }
        if layer.session !== session { layer.session = session }
        mirror(layer)
    }

    private func mirror(_ layer: AVCaptureVideoPreviewLayer) {
        guard let c = layer.connection, c.isVideoMirroringSupported else { return }
        c.automaticallyAdjustsVideoMirroring = false
        c.isVideoMirrored = true
    }
}
