import AVFoundation

/// The built-in camera for the island's mirror. Started only from the person's click, stopped as soon as the
/// mirror page is left or the island closes.
final class MirrorCamera {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "velvane.mirror")
    private var configured = false

    static var access: IslandAccess {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return .allowed
        case .notDetermined: return .notAsked
        default: return .denied
        }
    }

    /// Asks macOS the first time (its own question), then turns the camera on. `done(true)` once it runs.
    func start(_ done: @escaping (Bool) -> Void) {
        let run = { [self] in
            queue.async { [self] in
                if !configured { configure() }
                guard configured else { DispatchQueue.main.async { done(false) }; return }
                if !session.isRunning { session.startRunning() }
                let running = session.isRunning
                DispatchQueue.main.async { done(running) }
            }
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: run()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                if ok { run() } else { DispatchQueue.main.async { done(false) } }
            }
        default: done(false)
        }
    }

    func stop() {
        queue.async { [session] in if session.isRunning { session.stopRunning() } }
    }

    /// The Mac's own camera (not an iPhone nearby used as a camera).
    private func configure() {
        let builtIn = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .unspecified).devices.first
        guard let device = builtIn ?? AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device) else { return }
        session.beginConfiguration()
        session.sessionPreset = .medium
        if session.canAddInput(input) { session.addInput(input); configured = true }
        session.commitConfiguration()
    }
}
