import AppKit
import SwiftUI

/// Renders every screen offscreen (no window): `Velvane --render-screens <dir>`.
@MainActor
enum Screenshots {
    static func renderAll(to dir: URL) -> Bool {
        NSApplication.shared.setActivationPolicy(.prohibited)      // no Dock icon while it renders
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let model = AppModel(preview: true)
        model.config.onboarded = true
        var ok = true
        let window = CGSize(width: 1180, height: 766)       // a MacBook screen's proportions, like the real window
        // a sample desk (bundled pictures only, the sample track): the moonlit sea, two slideshows, a clock, a place name
        // on a woven label. The default wallpaper stays as it is for people; the README just shows another one.
        model.config.wallpaper = WallpaperChoice(kind: .bundled, value: "sea", motion: true)
        model.config.tiles = [TileCard(name: "Nature", x: 16, y: 593, pictures: ["set:nature"]),
                              TileCard(name: "Cosmos", x: 1332, y: 593, pictures: ["set:cosmos"], flashColor: "white")]
        var clock = DeskItem(kind: .clock, x: 64, y: 772, width: 480, height: 190)
        clock.font = .didot; clock.fontSize = 104; clock.seconds = false; clock.align = .leading
        var words = DeskItem(kind: .text, x: 940, y: 820, width: 330, height: 84)
        words.text = "Lisbon"; words.font = .didot; words.fontSize = 30; words.uppercase = true; words.tracking = 0.3
        words.frameStyle = .label
        model.config.items = [clock, words]
        let shots: [(String, RootView)] = [
            ("app-desk", RootView()), ("app-island", RootView(section: .island)), ("app-settings", RootView(section: .settings)),
            ("app-add", RootView(panel: .add)), ("app-wallpaper", RootView(panel: .wallpaper)), ("app-tag", RootView(select: .item(words.id))),
        ]
        for (name, root) in shots {
            let v = root.environmentObject(model).environment(\.colorScheme, .dark)
            ok = snapshot(v, window, dir.appendingPathComponent("\(name).png")) && ok
        }
        ok = snapshot(Curtain(begin: {}).environmentObject(model).environment(\.colorScheme, .dark), window,
                      dir.appendingPathComponent("welcome.png")) && ok
        // the island alone, both states, and the widgets as they look on the desktop
        for (name, mode) in [("island-compact", IslandModel.Mode.compact), ("island-expanded", .expanded)] {
            ok = write(ZStack(alignment: .top) { Color(white: 0.18); IslandPreview(mode: mode) }, CGSize(width: 560, height: 240), dir.appendingPathComponent("\(name).png")) && ok
        }
        // Layout checks (not for the README, kept out of git): the island exactly as the engine hosts it, in a
        // 560x260 panel hanging from the top of the screen. The island must hang from the top edge, and on a
        // screen without a notch the hidden island must draw nothing.
        let checks = dir.appendingPathComponent("checks", isDirectory: true)
        try? FileManager.default.createDirectory(at: checks, withIntermediateDirectories: true)
        // the first run as people see it: over the default wallpaper, not the README's
        let shown = model.config.wallpaper
        model.config.wallpaper = WallpaperChoice()
        ok = snapshot(Curtain(begin: {}).environmentObject(model).environment(\.colorScheme, .dark), window,
                      checks.appendingPathComponent("welcome-default.png")) && ok
        model.config.wallpaper = shown
        let wide = DeskGeometry(screen: CGSize(width: 1920, height: 1080), menuBar: 25, notch: nil)
        model.deskOverride = wide
        let wideWindow = CGSize(width: 1180, height: wide.windowHeight(for: 1180))
        for (name, root) in [("wide-desk", RootView()), ("wide-island", RootView(section: .island)), ("wide-tag", RootView(select: .item(clock.id)))] {
            ok = snapshot(root.environmentObject(model).environment(\.colorScheme, .dark), wideWindow, checks.appendingPathComponent("\(name).png")) && ok
        }
        model.deskOverride = nil
        model.widgetsBlocked = true
        ok = snapshot(RootView(panel: .add).environmentObject(model).environment(\.colorScheme, .dark), window, checks.appendingPathComponent("add-no-disk-access.png")) && ok
        model.widgetsBlocked = false
        let panels: [(String, IslandModel.Mode, Bool)] = [("panel-hidden", .hidden, true), ("panel-hidden-no-notch", .hidden, false),
                                                          ("panel-compact", .compact, true), ("panel-expanded", .expanded, true)]
        for (name, mode, hasNotch) in panels {
            let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
            var np = NowPlayingState.sample; np.updated = now
            var m = IslandModel(mode: mode, notch: CGSize(width: 186, height: 32), nowPlaying: mode == .hidden ? nil : np, artwork: SampleArt.image, now: now)
            m.hasNotch = hasNotch
            ok = write(ZStack { Color(white: 0.3); IslandView(model: m) }, CGSize(width: 560, height: 260), checks.appendingPathComponent("\(name).png")) && ok
        }
        // widgets with the desktop's rounded corners (transparent outside), at the size macOS gives them
        let photo = Catalog.tilePictures(["set:cosmos"]).dropFirst(2).first.flatMap { ImageLoader.cgImage($0, maxPixel: 400) }
        ok = write(widget(LabelCalendarView(date: .now)), CGSize(width: 344, height: 164), dir.appendingPathComponent("widget-label.png")) && ok
        ok = write(widget(LabelClockView(date: .now)), CGSize(width: 164, height: 164), dir.appendingPathComponent("widget-clock.png")) && ok
        ok = write(widget(PhotoFill(image: photo)), CGSize(width: 164, height: 164), dir.appendingPathComponent("widget-photo.png")) && ok
        ok = write(widget(NowPlayingTileView(state: .sample, artwork: SampleArt.image, wide: true)), CGSize(width: 344, height: 164), dir.appendingPathComponent("widget-nowplaying.png")) && ok
        print(ok ? "rendered screens to \(dir.path)" : "some screens failed")
        return ok
    }

    /// Hosts the view in a borderless window placed far off screen (never ordered front), lets SwiftUI lay it
    /// out, and caches its drawing: native controls and scroll views come out as in the app.
    static func snapshot<V: View>(_ view: V, _ size: CGSize, _ url: URL) -> Bool {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        let w = NSWindow(contentRect: CGRect(x: -30000, y: -30000, width: size.width, height: size.height), styleMask: [.borderless],
                         backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = host
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return false }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: url)) != nil
    }

    /// `Velvane --hidden-windows [seconds]`: every screen in a real window at the lowest window level, under the
    /// system desktop picture (nobody sees it, the window server draws it). Prints the window numbers for
    /// tools/engine-check.sh, which captures them, then quits. No Dock icon, no menu bar, no focus change.
    static func showHidden(seconds: Double) -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let model = AppModel(preview: true)
        model.config.onboarded = true
        var windows: [NSWindow] = []
        for section in Section.allCases {
            if section == .desk {
                model.config.tiles = [TileCard(name: "Nature", x: 16, y: 593, pictures: ["set:nature"]),
                                      TileCard(name: "Cosmos", x: 1332, y: 593, pictures: ["set:cosmos"], flashColor: "white")]
                var clock = DeskItem(kind: .clock, x: 566, y: 330, width: 380, height: 160); clock.font = .sans; clock.fontSize = 96
                var words = DeskItem(kind: .text, x: 506, y: 520, width: 500, height: 90); words.text = "Good things take time"; words.font = .script; words.fontSize = 54
                model.config.items = [clock, words]
            }
            let v = RootView(section: section).environmentObject(model).environment(\.colorScheme, .dark)
            windows.append(hiddenWindow(v, CGSize(width: 1180, height: 820), title: "app-" + section.id.lowercased().replacingOccurrences(of: " ", with: "-")))
        }
        windows.append(hiddenWindow(Curtain(begin: {}).environmentObject(model).environment(\.colorScheme, .dark),
                                    CGSize(width: 560, height: 420), title: "onboarding"))
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        for w in windows { print("app window \(w.windowNumber) \(w.title)") }
        fflush(stdout)
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        exit(0)
    }

    private static func hiddenWindow<V: View>(_ view: V, _ size: CGSize, title: String) -> NSWindow {
        let w = NSWindow(contentRect: CGRect(origin: CGPoint(x: 40, y: 40), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        w.level = .init(rawValue: Int(CGWindowLevelForKey(.minimumWindow)))
        w.title = title
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        w.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        w.orderFrontRegardless()
        return w
    }

    static func widget<V: View>(_ view: V) -> some View {
        view.clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    static func write<V: View>(_ view: V, _ size: CGSize, _ url: URL) -> Bool {
        let r = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        r.scale = 2
        guard let img = r.cgImage, let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, img, nil)
        return CGImageDestinationFinalize(dest)
    }
}
