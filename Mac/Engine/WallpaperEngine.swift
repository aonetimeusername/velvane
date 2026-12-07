import SwiftUI
import AppKit
import AVFoundation

/// Draws the live wallpaper on every screen and every Space, under the desktop widgets, plus the live tiles on the
/// main screen. Pauses when the desktop is covered, on battery or in Low Power Mode (as configured) and while
/// the displays sleep.
final class WallpaperEngine: NSObject {
    private var windows: [NSWindow] = []
    private var players: [AVQueuePlayer] = []
    private var loopers: [AVPlayerLooper] = []
    private var animated: [CALayer] = []
    private var tilesLayer: CALayer?
    private var itemsHost: NSHostingView<DeskItemsOverlay>?
    private var tileLayers: [CALayer] = []
    private var tilesScreen: (height: CGFloat, scale: CGFloat) = (0, 2)
    private var timer: Timer?
    private var displaysAsleep = false
    private var config = VelvaneConfig()
    private(set) var playing = false
    private var lastReason = ""
    var onStateChange: ((Bool, String) -> Void)?

    override init() {
        super.init()
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(sleepNote), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(wakeNote), name: NSWorkspace.screensDidWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(sleepNote), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        ws.addObserver(self, selector: #selector(wakeNote), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        ws.addObserver(self, selector: #selector(evaluate), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(rebuild), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(evaluate), name: .NSProcessInfoPowerStateDidChange, object: nil)
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.evaluate() }
    }

    /// A change that leaves the wallpaper as it is (a tile moved, a pause rule) doesn't restart the video.
    func configure(_ c: VelvaneConfig) {
        let old = config
        config = c
        if !windows.isEmpty, old.wallpaperEnabled == c.wallpaperEnabled, old.wallpaper == c.wallpaper {
            if old.tiles != c.tiles { rebuildTiles() }
            if old.items != c.items { itemsHost?.rootView = DeskItemsOverlay(items: c.items) }
            evaluate()
            return
        }
        rebuild()
    }

    private func rebuildTiles() {
        guard let layer = tilesLayer else { rebuild(); return }
        tileLayers.forEach { $0.removeFromSuperlayer() }
        animated.removeAll { l in tileLayers.contains { $0 === l } }
        tileLayers = []
        addTiles(to: layer, screenHeight: tilesScreen.height, scale: tilesScreen.scale)
        if !playing { tileLayers.forEach { Self.pause($0) } }
    }

    func stop() {
        timer?.invalidate()
        players.forEach { $0.pause() }
        windows.forEach { $0.orderOut(nil) }
        windows = []; players = []; loopers = []; animated = []; tileLayers = []; tilesLayer = nil
    }

    /// What to show: a loop video, or a still picture (with a slow drift when `motion` is on).
    private func source() -> (video: URL?, still: URL?) {
        let w = config.wallpaper
        switch w.kind {
        case .bundled:
            let item = Catalog.manifest().wallpapers.first { $0.id == w.value } ?? Catalog.manifest().wallpapers.first
            return (item?.loop.flatMap(Catalog.file), item.flatMap { Catalog.file($0.still) })
        case .video:
            return (AppGroup.mediaFolder.appendingPathComponent(w.value), nil)
        case .image:
            return (nil, AppGroup.mediaFolder.appendingPathComponent(w.value))
        }
    }

    /// The desktop's own level, under the icons. Raised any higher, macOS lights up the window's edges like any
    /// window's (a bright line along the top that screenshots don't show), so the wallpaper stays here.
    private var level: NSWindow.Level {
        EngineDebug.hidden ? EngineDebug.hiddenLevel : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
    }

    @objc func rebuild() {
        players.forEach { $0.pause() }
        windows.forEach { $0.orderOut(nil) }
        windows = []; players = []; loopers = []; animated = []; tileLayers = []; tilesLayer = nil; itemsHost = nil
        let src = source()
        for screen in NSScreen.screens {
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false, screen: screen)
            w.level = level
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            w.ignoresMouseEvents = true
            w.isOpaque = true
            w.hasShadow = false
            w.backgroundColor = .black
            w.isReleasedWhenClosed = false
            w.title = "Velvane Wallpaper"
            // a plain container: the wallpaper's layer-hosting view, and over it (main screen) the desk items
            let container = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
            container.wantsLayer = true
            let view = NSView(frame: container.bounds)
            view.autoresizingMask = [.width, .height]
            view.wantsLayer = true
            let root = CALayer()
            root.frame = view.bounds
            root.backgroundColor = NSColor.black.cgColor
            view.layer = root
            if config.wallpaperEnabled {
                if let video = src.video, FileManager.default.fileExists(atPath: video.path) {
                    let player = AVQueuePlayer()
                    player.isMuted = true
                    player.preventsDisplaySleepDuringVideoPlayback = false
                    let looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: video))
                    let layer = AVPlayerLayer(player: player)
                    layer.videoGravity = .resizeAspectFill
                    layer.frame = root.bounds
                    root.addSublayer(layer)
                    players.append(player); loopers.append(looper)
                } else if let still = src.still, let img = ImageLoader.cgImage(still, maxPixel: Int(max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor)) {
                    let layer = CALayer()
                    layer.frame = root.bounds
                    layer.contents = img
                    layer.contentsGravity = .resizeAspectFill
                    root.addSublayer(layer)
                    if config.wallpaper.motion { addDrift(to: layer); animated.append(layer) }
                }
            }
            if screen == NSScreen.screens.first {
                let layer = CALayer(); layer.frame = root.bounds
                root.addSublayer(layer)
                tilesLayer = layer
                tilesScreen = (screen.frame.height, screen.backingScaleFactor)
                addTiles(to: layer, screenHeight: screen.frame.height, scale: screen.backingScaleFactor)
            }
            container.addSubview(view)
            if screen == NSScreen.screens.first {
                let host = NSHostingView(rootView: DeskItemsOverlay(items: config.items))
                host.frame = container.bounds
                host.autoresizingMask = [.width, .height]
                container.addSubview(host)
                itemsHost = host
            }
            w.contentView = container
            w.setFrame(screen.frame, display: true)
            w.orderBack(nil)
            windows.append(w)
        }
        playing = false
        lastReason = ""
        evaluate()
    }

    /// Ken Burns: a slow zoom and pan, back and forth, 40 s each way.
    private func addDrift(to layer: CALayer) {
        let a = CABasicAnimation(keyPath: "transform")
        a.fromValue = CATransform3DIdentity
        a.toValue = CATransform3DConcat(CATransform3DMakeScale(1.07, 1.07, 1), CATransform3DMakeTranslation(-layer.bounds.width * 0.015, layer.bounds.height * 0.01, 0))
        a.duration = 40; a.autoreverses = true; a.repeatCount = .infinity
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        a.isRemovedOnCompletion = false
        layer.add(a, forKey: "drift")
    }

    // MARK: live tiles

    private func addTiles(to root: CALayer, screenHeight: CGFloat, scale: CGFloat) {
        for t in config.tiles {
            let imgs = Catalog.tilePictures(t.pictures).compactMap { ImageLoader.cgImage($0, maxPixel: Int(t.size * scale)) }
            guard let first = imgs.first else { continue }
            let rect = CGRect(x: t.x, y: screenHeight - t.y - t.size, width: t.size, height: t.size)
            let bounds = CGRect(origin: .zero, size: rect.size)
            let holder = CALayer()
            holder.frame = rect
            holder.shadowColor = NSColor.black.cgColor
            holder.shadowOpacity = 0.45; holder.shadowRadius = 10; holder.shadowOffset = CGSize(width: 0, height: -4)
            holder.shadowPath = CGPath(roundedRect: bounds, cornerWidth: t.corner, cornerHeight: t.corner, transform: nil)
            let clip = CALayer()
            clip.frame = bounds; clip.cornerRadius = t.corner; clip.cornerCurve = .continuous; clip.masksToBounds = true
            clip.backgroundColor = NSColor.black.cgColor
            let pic = CALayer()
            pic.frame = bounds; pic.contents = first; pic.contentsGravity = .resizeAspectFill; pic.contentsScale = scale
            clip.addSublayer(pic); holder.addSublayer(clip); root.addSublayer(holder); tileLayers.append(holder)
            if imgs.count > 1 {
                Self.addFlicker(tile: t, images: imgs, pic: pic, clip: clip, bounds: bounds)
                animated.append(holder)
            }
        }
    }

    /// Pictures change every `interval` s; each change hits with a one-frame flash (white or black) that dies in
    /// `flashLength` and a small zoom kick. Core Animation keyframes: nothing is redrawn by the CPU.
    static func addFlicker(tile t: TileCard, images: [CGImage], pic: CALayer, clip: CALayer, bounds: CGRect) {
        let step = max(0.08, t.interval)
        let starts = images.indices.map { Double($0) * step }
        let round = step * Double(images.count)
        let begin = 0.2
        let (cv, ck) = TileTiming.contents(starts: starts, round: round)
        let c = CAKeyframeAnimation(keyPath: "contents")
        c.values = images; c.keyTimes = ck.map { NSNumber(value: $0) }; c.calculationMode = .discrete
        _ = cv
        c.duration = round; c.repeatCount = .infinity; c.timeOffset = begin; c.isRemovedOnCompletion = false
        pic.add(c, forKey: "flicker")
        if t.flash > 0 {
            let flash = CALayer()
            flash.frame = bounds
            flash.backgroundColor = (t.flashColor == "white" ? NSColor.white : NSColor.black).cgColor
            flash.opacity = 0
            clip.addSublayer(flash)
            let (v, k) = TileTiming.kicks(starts: starts, round: round, peak: min(1, t.flash), rest: 0, decay: min(t.flashLength, step * 0.5))
            let a = CAKeyframeAnimation(keyPath: "opacity")
            a.values = v.map { NSNumber(value: $0) }; a.keyTimes = k.map { NSNumber(value: $0) }; a.calculationMode = .linear
            a.duration = round; a.repeatCount = .infinity; a.timeOffset = begin; a.isRemovedOnCompletion = false
            flash.add(a, forKey: "flash")
        }
        if t.punch > 0 {
            let (v, k) = TileTiming.kicks(starts: starts, round: round, peak: 1 + t.punch, rest: 1, decay: min(0.1, step * 0.6))
            let a = CAKeyframeAnimation(keyPath: "transform.scale")
            a.values = v.map { NSNumber(value: $0) }; a.keyTimes = k.map { NSNumber(value: $0) }; a.calculationMode = .linear
            a.duration = round; a.repeatCount = .infinity; a.timeOffset = begin; a.isRemovedOnCompletion = false
            pic.add(a, forKey: "punch")
        }
    }

    // MARK: pause rules

    @objc private func sleepNote() { displaysAsleep = true; evaluate() }
    @objc private func wakeNote() { displaysAsleep = false; evaluate() }

    @objc func evaluate() {
        let state = PauseRules.State(displaysAsleep: displaysAsleep, lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
                                     onBattery: PowerSource.onBattery)
        let (should, reason) = PauseRules.decide(state, config: config) {
            NSScreen.screens.map { 1 - DesktopCoverage.coveredFraction(of: $0) }.max() ?? 1
        }
        if should != playing {
            playing = should
            players.forEach { should ? $0.play() : $0.pause() }
            EngineLive.shared.playing = should
            for l in animated { should ? Self.resume(l) : Self.pause(l) }
        }
        if reason != lastReason { lastReason = reason; onStateChange?(should, reason) }
    }

    static func pause(_ l: CALayer) {
        guard l.speed != 0 else { return }
        let now = l.convertTime(CACurrentMediaTime(), from: nil)
        l.speed = 0; l.timeOffset = now
    }

    static func resume(_ l: CALayer) {
        guard l.speed == 0 else { return }
        let paused = l.timeOffset
        l.speed = 1; l.timeOffset = 0; l.beginTime = 0
        l.beginTime = l.convertTime(CACurrentMediaTime(), from: nil) - paused
    }
}
