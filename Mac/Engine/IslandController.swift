import AppKit
import AVFoundation
import OSLog
import SwiftUI

/// What the island did, for `log show --predicate 'subsystem == "velvane.island"'` (pointer, clicks, controls).
let islandLog = Logger(subsystem: "velvane.island", category: "island")

/// The engine is never the active app, so every click on the island is a "first click" for its window. A plain
/// hosting view spends that click on activating the window: the button lights up but its action never runs.
final class IslandHostingView<Content: View>: NSHostingView<Content> {
    /// Two-finger swipes on the island (trackpad only, one per gesture, the coasting after it ignored).
    var onSwipe: ((IslandSwipe) -> Void)?
    private var swipe = CGSize.zero
    private var swiped = false

    override func scrollWheel(with e: NSEvent) {
        guard e.hasPreciseScrollingDeltas, e.momentumPhase.isEmpty else { return }
        if e.phase.contains(.began) { swipe = .zero; swiped = false }
        // the way the fingers moved, whatever the scroll direction setting
        let k: CGFloat = e.isDirectionInvertedFromDevice ? 1 : -1
        swipe.width += e.scrollingDeltaX * k
        swipe.height += e.scrollingDeltaY * k
        if !swiped, let s = IslandSwipe.classify(dx: swipe.width, dy: swipe.height) {
            swiped = true
            onSwipe?(s)
        }
    }

    /// Files dragged onto the island (the shelf); nil while nothing wants them.
    var onFilesEntered: ((Int) -> Void)?
    var onFilesDropped: (([URL]) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func fileURLs(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let n = fileURLs(sender).count
        islandLog.notice("files over the island: \(n, privacy: .public)")
        onFilesEntered?(n)
        return n > 0 ? .copy : []
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { fileURLs(sender).isEmpty ? [] : .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = fileURLs(sender)
        islandLog.notice("files dropped on the island: \(urls.count, privacy: .public)")
        guard !urls.isEmpty else { return false }
        onFilesDropped?(urls)
        return true
    }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        islandLog.notice("click at \(Int(p.x), privacy: .public),\(Int(self.bounds.height - p.y), privacy: .public)")
        super.mouseDown(with: event)
    }
}

/// AirDrop from the island: the panel is where its window comes from, and what happened goes to the log
/// (counts and error codes only, never file names).
final class ShareWatcher: NSObject, NSSharingServiceDelegate {
    weak var window: NSWindow?
    func sharingService(_ s: NSSharingService, willShareItems items: [Any]) {
        islandLog.notice("airdrop: opening for \(items.count, privacy: .public) files")
    }
    func sharingService(_ s: NSSharingService, didShareItems items: [Any]) {
        islandLog.notice("airdrop: sent \(items.count, privacy: .public) files")
    }
    func sharingService(_ s: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        let e = error as NSError
        islandLog.notice("airdrop: failed \(e.domain, privacy: .public) \(e.code, privacy: .public)")
    }
    func sharingService(_ s: NSSharingService, sourceWindowForShareItems items: [Any], sharingContentScope: UnsafeMutablePointer<NSSharingService.SharingContentScope>) -> NSWindow? {
        islandLog.notice("airdrop: asked for a window")
        return window
    }
}

/// What the live island draws. Each animated value has its own spring (see LiveIsland).
final class IslandStore: ObservableObject {
    @Published var model = IslandModel()
    @Published var pose = IslandPose()
    @Published var playing: Double = 0
    @Published var swap: Double = 1
    @Published var pulse: Double = 0
    @Published var page: Double = 0
    /// Read on every frame while music plays (not published: it changes a hundred times a second).
    var levels: () -> [Double]? = { nil }
}

/// The island as the engine hosts it: the store's values animated by SwiftUI, and a clock for the bars, the
/// progress line, a timer and the idle clock that only runs while one of them is on screen.
struct LiveIsland: View {
    @ObservedObject var store: IslandStore
    var onControl: (String) -> Void

    var body: some View {
        let m = store.model
        let music = (m.nowPlaying?.playing ?? false) && m.mode != .hidden
        let ticking = m.mode != .hidden && ((m.timerEnabled && m.timer.map { !$0.isPaused } == true) || m.mode == .idle && m.idleStyle == .clock
                                            || m.mode == .expanded
                                            || (m.activity != nil && m.activity?.progress == nil))
        TimelineView(.animation(minimumInterval: music ? 1.0 / 60 : 0.5, paused: !(music || ticking))) { clock in
            Animated(store.pose) { pose in
                Animated(store.playing) { playing in
                    Animated(store.swap) { swap in
                        Animated(store.pulse) { pulse in
                            Animated(store.page) { page in
                                IslandView(model: m, pose: pose, playing: playing, swap: swap, pulse: pulse, page: page,
                                           now: clock.date, levels: music ? store.levels() : nil, onControl: onControl)
                                    .environment(\.islandLive, true)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// The island: a borderless panel over the notch (or a pill at the top of screens without one). It takes the
/// mouse only over the island itself, so the menu bar around it keeps working.
final class IslandController {
    private let panel: NSPanel
    private let store = IslandStore()
    private let power = PowerMonitor()
    private var settings = IslandSettings()
    private var notch = CGRect.zero
    private var screenFrame = CGRect.zero
    private var monitors: [Any] = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var hovering = false
    private var pinned = false              // opened by a click; closes when the pointer leaves
    private var peeking = false
    private var pausedHidden = false        // paused long enough to go back into the notch
    private var hoverWork: DispatchWorkItem?
    private var hoverTarget: Bool?
    private var peekWork: DispatchWorkItem?
    private var noticeWork: DispatchWorkItem?
    private var fullScreenFront = false     // a window covers the whole screen, menu bar included
    private var activities: [String: IslandActivity] = [:]
    private var activityIcons: [String: CGImage] = [:]
    private var staleCheck: Timer?
    /// A live activity asked for quiet (a game in front): the island hides completely, takes no mouse, polls nothing.
    private var quiet: Bool { activities.values.contains { $0.quiet } }
    private var pauseWork: DispatchWorkItem?
    private var swapWork: DispatchWorkItem?
    private var timerEnd: Timer?
    private var poller: Timer?
    private var space: IslandSpace?
    private var latest: (state: NowPlayingState?, artwork: CGImage?) = (nil, nil)
    /// Something is being dragged (the drag pasteboard changed since the button went down) and it reached the top.
    private var fileDrag = false
    private var currentPage: IslandModel.Page = .music
    private var dismissed = false           // swiped closed: stays closed until the pointer has left
    private var shelf: [URL] = []
    private var shelfIcons: [String: CGImage] = [:]
    private let calendarFeed = CalendarFeed()
    private let shareWatcher = ShareWatcher()
    private let camera = MirrorCamera()
    private var mirrorOpening = false       // a click on Turn On Camera is waiting for the session
    private var announced: Set<String> = []          // events already announced before they start
    private let meter = AudioMeter()
    private var meterStop: DispatchWorkItem?
    private var meterTried = Date.distantPast
    private var dragBase = NSPasteboard(name: .drag).changeCount
    private static let maxSize = CGSize(width: 600, height: 260)

    private var motion: IslandMotion {
        IslandMotion(speed: settings.speed, reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    init() {
        panel = NSPanel(contentRect: CGRect(origin: .zero, size: Self.maxSize), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = EngineDebug.hidden ? EngineDebug.hiddenLevel : .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        panel.title = "Velvane Island"
        let host = IslandHostingView(rootView: LiveIsland(store: store, onControl: { [weak self] in self?.handle($0) }))
        host.frame = CGRect(origin: .zero, size: Self.maxSize)
        host.registerForDraggedTypes([.fileURL])
        host.onFilesDropped = { [weak self] urls in self?.filesDropped(urls) }
        host.onSwipe = { [weak self] s in self?.swiped(s) }
        panel.contentView = host
        layout()
        observe(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification) { [weak self] in self?.layout() }
        let ws = NSWorkspace.shared.notificationCenter
        // an app that quits takes its live activities (and the quiet they asked for) with it
        let terminated = ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let app = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier,
                  self.activities.values.contains(where: { $0.app == app }) else { return }
            islandLog.notice("activity: \(app, privacy: .public) quit; its activities end")
            self.activities = self.activities.filter { $0.value.app != app }
            self.updateActivities()
        }
        observers.append((ws, terminated))
        // a camera that fails while the mirror shows goes back to its button instead of a black picture
        let cameraFailed = NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let failed = n.object as? AVCaptureSession, failed === self.store.model.mirror.preview?.session else { return }
            let error = n.userInfo?[AVCaptureSessionErrorKey] as? Error
            islandLog.error("mirror: camera failed: \(error?.localizedDescription ?? "unknown", privacy: .public)")
            self.stopMirror()
        }
        observers.append((NotificationCenter.default, cameraFailed))
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            observe(ws, name) { [weak self] in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self?.checkFullScreen() }
            }
        }
        let move: (NSEvent) -> Void = { [weak self] _ in self?.mouseMoved() }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved], handler: move) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved], handler: { move($0); return $0 }) { monitors.append(m) }
        // dragging files to the notch: no mouse-moved events come while a button is down
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown], handler: { [weak self] _ in self?.buttonDown() }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged], handler: { [weak self] _ in self?.dragged() }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp], handler: { [weak self] _ in self?.dragEnded() }) { monitors.append(m) }
        panel.orderFrontRegardless()
        // its own space, so swiping between desktops doesn't draw it twice (not for --hidden-check: it must stay unseen)
        if !EngineDebug.hidden, let s = IslandSpace() { s.add(panel); space = s }
        setShelf(IslandShelf.load(), save: false)
        store.levels = { [meter] in meter.levels }
        meter.onStale = { [weak self] in
            guard let self else { return }
            islandLog.notice("audio: no sound blocks for 2 s; listening again")
            self.meter.stop(); self.meterTried = .distantPast
            self.updateMeter()
        }
        calendarFeed.onChange = { [weak self] in self?.calendarChanged($0) }
        power.onChange = { [weak self] in self?.batteryChanged($0) }
        power.start()
        store.model.battery = power.battery
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping () -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in action() }
        observers.append((center, token))
    }

    func configure(_ s: IslandSettings) {
        let pauseChanged = s.hideWhenPausedAfter != settings.hideWhenPausedAfter
        settings = s
        var m = store.model
        m.idleStyle = s.idleStyle; m.coverColours = s.coverColours; m.timerEnabled = s.timer; m.batteryInOpen = s.batteryInOpen
        m.pages = IslandModel.pages(for: s)
        m.siri = s.siri && Self.siriApp != nil
        if !s.timer { m.timer = nil }
        store.model = m
        if !s.timer { scheduleTimerEnd() }
        if !m.pages.contains(currentPage) { currentPage = .music }
        if s.calendar && !EngineDebug.hidden { calendarFeed.start() } else { calendarFeed.stop() }
        if !s.mirror { stopMirror() }
        // the first camera lookup in a run loads macOS's camera plumbing (0.2 s, once 1.8 s): done ahead, unseen
        if s.mirror && !EngineDebug.hidden { camera.prepare(after: 3) }
        store.model.mirror.access = MirrorCamera.access
        store.page = Double(m.index(of: currentPage) ?? 0)       // a page switched off: back to music, no slide
        if pauseChanged { pauseWork?.cancel(); pauseWork = nil; pausedHidden = false }
        apply(allowed(latest.state) ? latest.state : nil, latest.artwork)
        checkFullScreen()
    }

    /// A new state from the player (filtered by the players the user wants in the island).
    func update(nowPlaying new: NowPlayingState?, artwork: CGImage?) {
        latest = (new, artwork)
        apply(allowed(new) ? new : nil, artwork)
    }

    private func allowed(_ s: NowPlayingState?) -> Bool {
        guard let s else { return false }
        return s.source == "Music" ? settings.appleMusic : settings.spotify
    }

    /// Music starting shows at once (and peeks its title); a new track waits briefly for its cover so the title
    /// and the cover swap in together; the same track only updates (play/pause, position, its cover arriving).
    private func apply(_ new: NowPlayingState?, _ artwork: CGImage?) {
        let shown = store.model.nowPlaying
        switch (shown, new) {
        case (nil, nil):
            break
        case (nil, let n?):
            swapWork?.cancel(); swapWork = nil
            var m = store.model
            m.nowPlaying = n; m.artwork = artwork; m.accent = IslandAccent.from(artwork); m.previousAccent = m.accent
            m.previous = nil; m.previousArtwork = nil; m.lingering = nil; m.lingeringArtwork = nil
            store.model = m
            setNow(swap: 1)
            if settings.peekNewTrack && n.playing { peek(.track(n)) }
        case (let s?, nil):
            swapWork?.cancel(); swapWork = nil
            var m = store.model
            m.lingering = s; m.lingeringArtwork = m.artwork
            m.nowPlaying = nil
            store.model = m
        case (let s?, let n?):
            if IslandModel.sameTrack(s, n) {
                let coverArrived = artwork != nil && store.model.artwork == nil
                var m = store.model
                m.nowPlaying = n
                if coverArrived {
                    m.previous = n; m.previousArtwork = nil; m.previousAccent = m.accent
                    m.artwork = artwork; m.accent = IslandAccent.from(artwork)
                } else if let artwork { m.artwork = artwork }
                store.model = m
                if coverArrived { swapIn(bump: false) }
            } else if artwork != nil {
                commit(n, artwork)
            } else if swapWork == nil {
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.swapWork = nil
                    if let l = self.latest.state, self.allowed(l), let shown = self.store.model.nowPlaying, !IslandModel.sameTrack(l, shown) {
                        self.commit(l, self.latest.artwork)
                    }
                }
                swapWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + IslandMotion.coverWait, execute: work)
            }
        }
        updatePauseHide()
        refresh()
    }

    func close() {
        monitors.forEach { NSEvent.removeMonitor($0) }; monitors = []
        observers.forEach { $0.0.removeObserver($0.1) }; observers = []
        [hoverWork, swapWork, peekWork, pauseWork, noticeWork].forEach { $0?.cancel() }
        staleCheck?.invalidate(); staleCheck = nil
        timerEnd?.invalidate(); timerEnd = nil
        poller?.invalidate(); poller = nil
        power.stop()
        calendarFeed.stop()
        meter.stop()
        stopMirror()
        panel.orderOut(nil)
        space = nil      // gives the space back to the window server
    }

    /// --hidden-check only: open or close the island as if the pointer were over it.
    func debugHover(_ on: Bool) { hovering = on; refresh() }

    /// --hidden-check only: a real click (mouse down and up) on the open island's play button, through the window,
    /// to prove clicks reach the buttons in a window that never becomes key.
    func debugClickPlay() {
        let rows = IslandLayout.rows(notch: notch.size)
        let y = Self.maxSize.height - (rows.buttons.lowerBound + rows.buttons.upperBound) / 2     // window coordinates, bottom up
        let point = CGPoint(x: Self.maxSize.width / 2, y: y)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                panel.sendEvent(e)
            }
        }
    }

    /// Another app's live activity (IslandActivity.channel): start, update or end, maybe with an alert.
    func receiveActivity(_ json: String) {
        guard let msg = IslandActivity.parse(json, now: Date()) else {
            islandLog.notice("activity ignored (not format v1): \(String(json.prefix(300)), privacy: .public)")
            return
        }
        islandLog.notice("activity \(msg.state, privacy: .public) \(msg.activity.kind.rawValue, privacy: .public) \(msg.activity.id, privacy: .public) from \(msg.activity.app, privacy: .public): \(msg.activity.title, privacy: .public) · \(msg.activity.subtitle, privacy: .public) \(msg.activity.value ?? "", privacy: .public)\(msg.activity.quiet ? " quiet" : "", privacy: .public)\(msg.alert ? " alert" : "", privacy: .public)")
        let a = msg.activity
        if msg.state == "end" { activities[a.id] = nil } else { activities[a.id] = a }
        if a.kind != .background, msg.alert, !a.quiet || msg.state == "end" {
            if activityIcons[a.app] == nil { activityIcons[a.app] = Self.icon(for: a.app) }
            store.model.activityIcon = activityIcons[a.app]
            peek(.activity(a))
        }
        updateActivities()
    }

    /// Drops activities whose app went silent, picks the one to draw, and hides the island while one wants quiet.
    private func updateActivities() {
        let now = Date()
        func running(_ app: String) -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: app).isEmpty }
        var runningApps: [String: Bool] = [:]
        for a in activities.values where runningApps[a.app] == nil { runningApps[a.app] = running(a.app) }
        activities = activities.filter { !$0.value.isStale(at: now, appRunning: runningApps[$0.value.app] ?? false) }
        var shownActivity = IslandActivity.primary(Array(activities.values))
        // a quiet background update never pushes the music or a timer aside
        if let a = shownActivity, a.kind == .background, store.model.nowPlaying != nil || store.model.timer != nil { shownActivity = nil }
        if let a = shownActivity, activityIcons[a.app] == nil { activityIcons[a.app] = Self.icon(for: a.app) }
        store.model.activity = shownActivity
        if let a = shownActivity { store.model.activityIcon = activityIcons[a.app] }
        // one check at the next moment something can go stale (none for quiet activities of running apps)
        staleCheck?.invalidate(); staleCheck = nil
        if let next = activities.values.compactMap({ $0.expiry(appRunning: runningApps[$0.app] ?? false) }).min() {
            let t = Timer(fire: next.addingTimeInterval(0.5), interval: 0, repeats: false) { [weak self] _ in self?.updateActivities() }
            RunLoop.main.add(t, forMode: .common)
            staleCheck = t
        }
        if quiet { poller?.invalidate(); poller = nil; hovering = false; pinned = false }
        updateVisibility()
        refresh()
    }

    /// Siri's launcher (the app macOS opens Siri with), if this Mac has it.
    static let siriApp: URL? = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.siri.launcher")

    /// The app's icon at 64 px, from macOS (nothing is bundled).
    private static func icon(for bundleID: String) -> CGImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        var rect = CGRect(x: 0, y: 0, width: 64, height: 64)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    /// Something the engine wants to say in the island (a player that refused a control).
    func notice(_ p: IslandPeek) {
        store.model.notice = p                  // the open island shows it in place of the title
        noticeWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.store.model.notice = nil; self?.noticeWork = nil }
        noticeWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + p.duration, execute: w)
        peek(p)                                 // and the small island as a peek
    }

    // MARK: actions from the island

    private func handle(_ action: String) {
        islandLog.notice("action \(action, privacy: .public)")
        let parts = action.split(separator: ":").map(String.init)
        switch parts.first ?? "" {
        case "island":                          // a click on the small island or the notch
            guard store.model.mode != .expanded else { return }
            pinned = true; dismissed = false
            refresh()
        case "page":
            if parts.count > 1, let p = IslandModel.Page(rawValue: parts[1]) { show(page: p) }
        case "timer":
            handleTimer(parts)
        case "shelf":
            handleShelf(parts)
        case "siri":                            // macOS's own Siri, as if started from its icon
            if let app = Self.siriApp { NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) }
        case "calendar":
            handleCalendar(parts)
        case "mirror":
            handleMirror(parts.count > 1 ? parts[1] : "")
        case "activity":                        // click on another app's activity: bring that app forward
            guard let id = store.model.activity?.app else { return }
            if let running = NSRunningApplication.runningApplications(withBundleIdentifier: id).first { running.activate() }
            else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
        case "seek":
            if parts.count > 1, let s = Double(parts[1]), var np = store.model.nowPlaying {
                np.position = s; np.updated = Date(); store.model.nowPlaying = np
            }
            VelvaneSignal.post(VelvaneSignal.control, action)
        default:                                // playpause, next, previous, open: the engine talks to the player
            if EngineDebug.hidden { print("island control \(action)"); fflush(stdout); return }
            VelvaneSignal.post(VelvaneSignal.control, action)
        }
    }

    /// Sideways: the next or previous page of the open island. Down on the small island opens it; up closes it.
    private func swiped(_ s: IslandSwipe) {
        let open = store.model.mode == .expanded
        islandLog.notice("swipe \(String(describing: s), privacy: .public)\(open ? " on the open island" : "", privacy: .public)")
        switch s {
        case .left, .right:
            guard open, let i = store.model.index(of: currentPage) else { return }
            let next = i + (s == .left ? 1 : -1)
            guard store.model.pages.indices.contains(next) else { return }
            show(page: store.model.pages[next])
            if settings.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        case .down:
            guard !open else { return }
            dismissed = false; pinned = true
            refresh()
        case .up:
            guard open else { return }
            pinned = false; dismissed = true
            refresh()
        }
    }

    private func handleMirror(_ what: String) {
        switch what {
        case "start":
            guard !store.model.mirror.on, !mirrorOpening else { return }
            mirrorOpening = true
            camera.open { [weak self] session in
                guard let self else { return }
                self.mirrorOpening = false
                self.store.model.mirror.access = MirrorCamera.access
                // still on the mirror page of an open island? otherwise don't start the camera at all
                guard let session, self.currentPage == .mirror, self.store.model.mode == .expanded else {
                    islandLog.notice("mirror: camera not on")
                    self.camera.stop()
                    return
                }
                // the picture's frame shows at once, saying it's starting; the camera powers up off the main thread
                let preview = CameraPreview.layer(for: session)
                self.store.model.mirror.preview = preview
                self.store.model.mirror.running = false
                self.store.model.mirror.on = true
                self.camera.run(session) { [weak self] running in
                    guard let self, self.store.model.mirror.preview === preview else { return }
                    islandLog.notice("mirror: camera \(running ? "on" : "not on", privacy: .public)")
                    if running {
                        withAnimation(.easeOut(duration: 0.2)) { self.store.model.mirror.running = true }
                    } else {
                        self.stopMirror()
                    }
                }
            }
        case "stop": stopMirror()
        case "settings":
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") { NSWorkspace.shared.open(url) }
        default: break
        }
    }

    private func stopMirror() {
        camera.stop()   // also lets go of a session still opening
        guard store.model.mirror.on else { return }
        store.model.mirror.on = false
        store.model.mirror.running = false
        store.model.mirror.preview = nil
        islandLog.notice("mirror: camera off")
    }

    private func show(page p: IslandModel.Page) {
        guard let i = store.model.index(of: p) else { return }
        if p != .mirror { stopMirror() } else { camera.prepare() }
        currentPage = p
        withAnimation(.spring(motion.page)) { store.page = Double(i) }
    }

    private func handleTimer(_ parts: [String]) {
        let now = Date()
        let arg = parts.count > 2 ? Double(parts[2]) : nil
        switch parts.count > 1 ? parts[1] : "" {
        case "start": if let s = arg, s > 0 { store.model.timer = .start(s, at: now) }
        case "add": store.model.timer = store.model.timer?.adding(arg ?? 60, at: now)
        case "toggle": if let t = store.model.timer { store.model.timer = t.isPaused ? t.resumed(at: now) : t.paused(at: now) }
        case "stop": store.model.timer = nil
        default: return
        }
        scheduleTimerEnd()
        refresh()
    }

    private func scheduleTimerEnd() {
        timerEnd?.invalidate(); timerEnd = nil
        guard let t = store.model.timer, let end = t.endsAt else { return }
        let tm = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in self?.timerFinished() }
        RunLoop.main.add(tm, forMode: .common)
        timerEnd = tm
    }

    private func timerFinished() {
        timerEnd = nil
        guard let t = store.model.timer else { return }
        guard t.isDone(at: Date().addingTimeInterval(0.05)) else { scheduleTimerEnd(); return }
        store.model.timer = nil
        NSSound(named: "Glass")?.play()
        if hovering || pinned { refresh() } else { peek(.timerDone(t.length)) }
    }

    // MARK: peeks, swaps, pause

    private func peek(_ p: IslandPeek) {
        guard !hovering, !pinned else { return }
        store.model.peek = p
        peeking = true
        peekWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.peekWork = nil; self.peeking = false
            self.refresh()
        }
        peekWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + p.duration * motion.factor.squareRoot(), execute: w)
        refresh()
    }

    private func batteryChanged(_ b: IslandBattery?) {
        let old = store.model.battery
        store.model.battery = b
        if settings.charging, let p = IslandBattery.peek(old: old, new: b) { peek(p) }
    }

    /// Swap to another track: the old title and cover fade out as the new ones come in, with a small bump.
    private func commit(_ n: NowPlayingState, _ artwork: CGImage?) {
        swapWork?.cancel(); swapWork = nil
        var m = store.model
        m.previous = m.nowPlaying; m.previousArtwork = m.artwork; m.previousAccent = m.accent
        m.nowPlaying = n; m.artwork = artwork; m.accent = IslandAccent.from(artwork)
        store.model = m
        swapIn(bump: true)
        if settings.peekNewTrack && n.playing && !pausedHidden { peek(.track(n)) }
        refresh()
    }

    private func swapIn(bump: Bool) {
        setNow(swap: 0)
        let spring = motion.swap
        DispatchQueue.main.async { [store] in
            withAnimation(.spring(spring)) { store.swap = 1 }
        }
        let mo = motion
        guard bump, mo.bumps else { return }
        withAnimation(.spring(mo.pulseOut)) { store.pulse = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + mo.pulseHold) { [store] in
            withAnimation(.spring(mo.pulseBack)) { store.pulse = 0 }
        }
    }

    private func setNow(swap: Double) {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { store.swap = swap }
    }

    /// Paused long enough (setting), the island goes back into the notch; playing again brings it out.
    private func updatePauseHide() {
        let paused = store.model.nowPlaying.map { !$0.playing } ?? false
        guard paused else {
            pauseWork?.cancel(); pauseWork = nil
            pausedHidden = false
            return
        }
        guard pauseWork == nil, !pausedHidden, settings.hideWhenPausedAfter > 0 else { return }
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pauseWork = nil; self.pausedHidden = true
            self.refresh()
        }
        pauseWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + settings.hideWhenPausedAfter, execute: w)
    }

    // MARK: full screen

    private func checkFullScreen() {
        fullScreenFront = frontIsFullScreen()
        updateVisibility()
        refresh()
    }

    /// Fades the whole island out while an activity wants quiet, or over a full-screen app if the setting says so.
    private func updateVisibility() {
        let hide = quiet || (settings.hideInFullScreen && fullScreenFront)
        guard (panel.alphaValue < 0.5) != hide else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            panel.animator().alphaValue = hide ? 0 : 1
        }
        if hide { panel.ignoresMouseEvents = true }
    }

    /// A window of the front app covering the whole screen, menu bar included.
    private func frontIsFullScreen() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return false }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { w in
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == front.processIdentifier, (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { return false }
            return abs((b["Width"] ?? 0) - screenFrame.width) < 1 && abs((b["Height"] ?? 0) - screenFrame.height) < 1
        }
    }

    // MARK: screen and pointer

    private func layout() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else { return }
        screenFrame = screen.frame
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        let real = IslandGeometry.notch(screenFrame: screen.frame, safeTop: screen.safeAreaInsets.top,
                                        leftArea: screen.auxiliaryTopLeftArea, rightArea: screen.auxiliaryTopRightArea)
        notch = real ?? IslandGeometry.virtualNotch(screenFrame: screen.frame, menuBarHeight: menuBar)
        var m = store.model
        m.notch = notch.size
        m.hasNotch = real != nil
        store.model = m
        store.pose = m.pose(for: m.mode)       // a new screen: jump, don't animate
        if EngineDebug.hidden {   // for tools/engine-check.sh: where the notch is, in top-left screen coordinates
            print("notch \(Int(notch.minX)),\(Int(screen.frame.maxY - notch.maxY)) \(Int(notch.width))x\(Int(notch.height)) real \(real != nil)")
            fflush(stdout)
        }
        panel.setFrame(IslandGeometry.hanging(Self.maxSize, under: notch, screenFrame: screenFrame), display: true)
        refresh()
    }

    /// The area that counts as "over the island": the island in its current mode, shoulders and a margin. It
    /// reaches past the top edge, because a pointer pushed against the top of the screen sits exactly on it.
    private var hitRect: CGRect {
        IslandGeometry.hoverArea(island: store.model.size(for: store.model.mode), under: notch, screenFrame: screenFrame)
    }

    /// In front of a full-screen window the island also opens from just under the notch (see reachArea), after a
    /// slightly longer rest, so reaching for it doesn't bring the menu bar down.
    private func inReach(_ p: CGPoint) -> Bool {
        fullScreenFront && store.model.mode != .expanded && IslandGeometry.reachArea(notch: notch, screenFrame: screenFrame).contains(p)
    }

    /// The panel takes the mouse only over the island itself (its buttons, or a click to open it), never over the
    /// transparent rest, and not over the hidden pill of a screen without a notch.
    private func takesMouse(at p: CGPoint) -> Bool {
        guard panel.alphaValue > 0.5, !EngineDebug.hidden else { return false }
        if fileDrag && store.model.mode == .expanded && dropArea.contains(p) { return true }
        let mode = store.model.mode
        if mode == .hidden && !store.model.hasNotch { return false }
        return IslandGeometry.islandArea(island: store.model.size(for: mode), under: notch, screenFrame: screenFrame).contains(p)
    }

    private var dropArea: CGRect { IslandGeometry.dropArea(notch: notch, screenFrame: screenFrame) }
    /// Files have to come right up to the island to open it; once open, the wider drop area keeps it open.
    private var dragTrigger: CGRect { hitRect.insetBy(dx: -30, dy: -20) }

    private func buttonDown() {
        dragBase = NSPasteboard(name: .drag).changeCount
        if fileDrag { dragEnded() }
    }

    /// A drag that changed the drag pasteboard (files, not a window or a selection rectangle) reaching the top of
    /// the screen opens the island to take them.
    private func dragged() {
        guard !EngineDebug.hidden, !quiet, settings.shelf, panel.alphaValue > 0.5 else { return }
        let p = NSEvent.mouseLocation
        guard IslandGeometry.nearTop(p, screenFrame: screenFrame) else { return }
        if !fileDrag {
            // a new drag that carries files (only the types are read, never the files themselves)
            guard NSPasteboard(name: .drag).changeCount != dragBase else { return }
            dragBase = NSPasteboard(name: .drag).changeCount
            guard NSPasteboard(name: .drag).types?.contains(.fileURL) == true else { return }
            fileDrag = true
            islandLog.notice("files dragged to the top of the screen")
        }
        startPolling()
        track(p)
    }

    private func dragEnded() {
        guard fileDrag else { return }
        fileDrag = false
        store.model.dropTargeted = false
        dragBase = NSPasteboard(name: .drag).changeCount
        track(NSEvent.mouseLocation)
    }

    private func filesDropped(_ urls: [URL]) {
        dragEnded()
        guard settings.shelf else { return }
        setShelf(IslandShelf.adding(urls, to: shelf))
        show(page: .shelf)
    }

    /// The shelf as the island draws it (icons read once per file) and as it's kept for next time.
    private func setShelf(_ urls: [URL], save: Bool = true) {
        shelf = urls
        if save { IslandShelf.save(urls) }
        for u in urls where shelfIcons[u.path] == nil { shelfIcons[u.path] = IslandShelf.icon(for: u) }
        shelfIcons = shelfIcons.filter { k, _ in urls.contains { $0.path == k } }
        store.model.shelf = urls.map { IslandShelfFile(url: $0, icon: shelfIcons[$0.path]) }
    }

    /// Files deleted or moved away since they were dropped leave the shelf.
    private func pruneShelf() {
        let present = shelf.filter { FileManager.default.fileExists(atPath: $0.path) }
        if present.count != shelf.count { setShelf(present) }
    }

    /// Listens to the player while its music plays and the island shows it (setting "Bars follow the sound");
    /// stops a few seconds after the music does.
    private func updateMeter() {
        let m = store.model
        let wants = settings.liveBars && !EngineDebug.hidden && !quiet && m.mode != .hidden && (m.nowPlaying?.playing ?? false)
        let player = m.nowPlaying.map { $0.source == "Music" ? "com.apple.Music" : "com.spotify.client" }
        if wants, let player {
            meterStop?.cancel(); meterStop = nil
            guard !meter.running || meter.player != player else { return }
            guard Date().timeIntervalSince(meterTried) > 5 else { return }       // the player may not be making sound yet
            meterTried = Date()
            meter.start(player: player)
        } else if meter.running && meterStop == nil {
            let w = DispatchWorkItem { [weak self] in self?.meter.stop(); self?.meterStop = nil }
            meterStop = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: w)
        }
    }

    private func calendarChanged(_ c: IslandCalendar) {
        if c.access != store.model.calendar.access || c.events.count != store.model.calendar.events.count {
            islandLog.notice("calendar \(String(describing: c.access), privacy: .public): \(c.events.count, privacy: .public) events")
        }
        store.model.calendar = c
        announced = announced.filter { id in c.events.contains { $0.id == id } }
        let now = Date()
        if let e = IslandCalendar.dueAlert(c.events, now: now, lead: settings.meetingAlert * 60, announced: announced) {
            announced.insert(e.id)
            peek(.meeting(e, now: now))
        }
    }

    private func handleCalendar(_ parts: [String]) {
        switch parts.count > 1 ? parts[1] : "" {
        case "allow":
            calendarFeed.requestAccess()
        case "settings":
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) }
        case "open":
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
                NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
            }
        case "join":
            let id = parts.dropFirst(2).joined(separator: ":")
            if let link = store.model.calendar.events.first(where: { $0.id == id })?.link { NSWorkspace.shared.open(link) }
        default: break
        }
    }

    private func handleShelf(_ parts: [String]) {
        let i = parts.count > 2 ? Int(parts[2]) : nil
        let file = i.flatMap { shelf.indices.contains($0) ? shelf[$0] : nil }
        switch parts.count > 1 ? parts[1] : "" {
        case "open": if let file { NSWorkspace.shared.open(file) }
        case "remove": if let i, shelf.indices.contains(i) { var s = shelf; s.remove(at: i); setShelf(s) }
        case "clear": setShelf([])
        case "airdrop":
            guard !shelf.isEmpty, let airdrop = NSSharingService(named: .sendViaAirDrop), airdrop.canPerform(withItems: shelf) else {
                islandLog.notice("airdrop not available")
                return
            }
            shareWatcher.window = panel
            airdrop.delegate = shareWatcher
            NSApp.activate(ignoringOtherApps: true)      // the AirDrop window comes up in front
            airdrop.perform(withItems: shelf)
        default: return
        }
        islandLog.notice("shelf \(parts.count > 1 ? parts[1] : "", privacy: .public): \(self.shelf.count, privacy: .public) files")
    }

    /// Games hide the cursor and it still bumps into the top edge; a hidden cursor never opens the island.
    private static let cursorIsVisible: (@convention(c) () -> Int32)? = {
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGCursorIsVisible") else { return nil }
        return unsafeBitCast(f, to: (@convention(c) () -> Int32).self)
    }()
    static func cursorVisible() -> Bool { (cursorIsVisible?() ?? 1) != 0 }

    /// Mouse-moved events stop arriving once the pointer is over the menu bar or over the island's own panel, so
    /// near the top of the screen the pointer is polled instead (30 times a second, only while it's there).
    private func mouseMoved() {
        guard !EngineDebug.hidden, !quiet, Self.cursorVisible() else { return }
        let p = NSEvent.mouseLocation
        if IslandGeometry.nearTop(p, screenFrame: screenFrame) { startPolling() }
        track(p)
    }

    private func startPolling() {
        guard poller == nil else { return }
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(t, forMode: .common)
        poller = t
    }

    private func poll() {
        guard !quiet, Self.cursorVisible() else { poller?.invalidate(); poller = nil; return }
        if fileDrag && NSEvent.pressedMouseButtons & 1 == 0 { dragEnded() }   // dropped on the island: no global mouse-up
        let p = NSEvent.mouseLocation
        track(p)
        if !IslandGeometry.nearTop(p, screenFrame: screenFrame) && !hovering && hoverWork == nil {
            poller?.invalidate(); poller = nil
        }
    }

    /// The pointer opens the island after resting on it for a moment and closes it a moment after leaving, so
    /// passing by on the way to the menu bar doesn't make it jump. Clicks go through as soon as it has left.
    private func track(_ p: CGPoint) {
        let reach = !hitRect.contains(p) && inReach(p)
        let inside = hitRect.contains(p) || reach || (fileDrag && (store.model.mode == .expanded ? dropArea : dragTrigger).contains(p))
        if !inside && dismissed && !hitRect.insetBy(dx: -20, dy: -20).contains(p) { dismissed = false }
        let takes = takesMouse(at: p)
        if takes == panel.ignoresMouseEvents { islandLog.notice("takes clicks: \(takes, privacy: .public) mode \(String(describing: self.store.model.mode), privacy: .public)") }
        panel.ignoresMouseEvents = !takes
        if inside == hovering { hoverWork?.cancel(); hoverWork = nil; hoverTarget = nil; return }
        if hoverTarget == inside { return }       // already on its way
        hoverWork?.cancel()
        hoverTarget = inside
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hoverWork = nil; self.hoverTarget = nil
            self.hovering = inside
            if !inside { self.pinned = false }
            if inside && self.fileDrag {                          // files on their way: open on the shelf, even with nothing playing
                self.pinned = true
                self.store.model.dropTargeted = true
                self.show(page: .shelf)
            }
            self.refresh()
        }
        hoverWork = work
        let delay = inside ? (reach ? max(0.12, motion.hoverIn) : motion.hoverIn) : motion.hoverOut
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func refresh() {
        let m = store.model
        let hasTrack = m.nowPlaying != nil && !pausedHidden
        let timerRunning = settings.timer && m.timer != nil
        let mode = IslandModel.mode(playing: hasTrack, hovering: hovering && !dismissed, settings: settings, peeking: peeking,
                                    timerRunning: timerRunning, pinned: pinned, activity: m.activity != nil, quiet: quiet)
        let old = m.mode
        if mode != old { store.model.mode = mode }
        let target = store.model.pose(for: mode)
        if target != store.pose {
            withAnimation(.spring(motion.spring(from: old, to: mode))) { store.pose = target }
            if mode == .expanded && old != .expanded { pruneShelf() }
            if mode != .expanded { stopMirror() }
            if mode == .expanded && old != .expanded && currentPage == .mirror { camera.prepare() }
            if mode == .expanded && old != .expanded && settings.haptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            }
        }
        let playing: Double = (m.nowPlaying?.playing ?? false) ? 1 : 0
        if store.playing != playing { withAnimation(.spring(motion.playing)) { store.playing = playing } }
        updateMeter()
        panel.ignoresMouseEvents = !takesMouse(at: NSEvent.mouseLocation)
    }
}
