import AVFoundation

/// The built-in camera for the island's mirror. Started only from the person's click, stopped as soon as the
/// mirror page is left or the island closes.
///
/// Every start builds a new capture session. A session that was stopped once and then started again fails to
/// rebuild its capture graph on macOS (error -11800 when the preview attaches), which left the mirror black from
/// the second time on.
///
/// A start goes in two steps so the main thread never waits for the camera: `open` hands over a session that isn't
/// running yet (attaching a preview to it is cheap then), and `run` starts it on the camera's own queue. Starting
/// is where macOS powers the camera up, about a second when it was off.
final class MirrorCamera {
    private let queue = DispatchQueue(label: "velvane.mirror")
    /// The session being opened or running. Touched only on `queue`.
    private var live: AVCaptureSession?

    static var access: IslandAccess {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return .allowed
        case .notDetermined: return .notAsked
        default: return .denied
        }
    }

    /// Loads macOS's camera plumbing and finds the camera, without opening it: no light, nothing captured. The
    /// first time in a run this takes 0.2 s to almost 2 s (macOS sets up its media components), so it's done when
    /// the engine starts and again when the mirror page shows (instant by then), and a click doesn't wait for it.
    /// Only once access was given: it never asks.
    func prepare(after delay: TimeInterval = 0) {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }
        queue.asyncAfter(deadline: .now() + delay) { _ = Self.findCamera() }
    }

    /// Asks macOS the first time (its own question), then hands over a new session with the camera as its input,
    /// not running yet. nil when there's no access or no camera.
    func open(_ done: @escaping (AVCaptureSession?) -> Void) {
        let ready = { [self] in
            queue.async { [self] in
                if live == nil { live = Self.makeSession() }
                let session = live
                DispatchQueue.main.async { done(session) }
            }
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: ready()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                if ok { ready() } else { DispatchQueue.main.async { done(nil) } }
            }
        default: done(nil)
        }
    }

    /// Starts an opened session on the camera's queue. `done(true)` once it runs, which is also about when the
    /// first frame reaches the preview.
    func run(_ session: AVCaptureSession, _ done: @escaping (Bool) -> Void) {
        queue.async { [self] in
            guard live === session else { DispatchQueue.main.async { done(false) }; return }
            if !session.isRunning { session.startRunning() }
            let running = session.isRunning
            DispatchQueue.main.async { done(running) }
        }
    }

    /// Stops the session and lets go of the camera, so the next start begins from scratch.
    func stop() {
        queue.async { [self] in
            guard let s = live else { return }
            live = nil
            if s.isRunning { s.stopRunning() }
            s.beginConfiguration()
            for input in s.inputs { s.removeInput(input) }
            s.commitConfiguration()
        }
    }

    /// The Mac's own camera (not an iPhone nearby used as a camera).
    private static func findCamera() -> AVCaptureDevice? {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .unspecified).devices.first
            ?? AVCaptureDevice.default(for: .video)
    }

    /// 720p is the frame a video call sends: the camera's whole 16:9 view, light on the Mac.
    private static func makeSession() -> AVCaptureSession? {
        guard let device = findCamera(), let input = try? AVCaptureDeviceInput(device: device) else { return nil }
        let s = AVCaptureSession()
        s.beginConfiguration()
        guard s.canAddInput(input) else { s.commitConfiguration(); return nil }
        s.addInput(input)
        s.sessionPreset = s.canSetSessionPreset(.hd1280x720) ? .hd1280x720 : .high
        s.commitConfiguration()
        return s
    }
}
