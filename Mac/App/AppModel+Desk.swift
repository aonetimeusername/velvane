import AVFoundation
import UniformTypeIdentifiers
import AppKit
import SwiftUI
import WidgetKit

/// What the Desk screen does: where things are, adding, moving and changing them.
extension AppModel {
    var desk: DeskGeometry { deskOverride ?? (isPreview ? .sample : .current()) }

    // MARK: macOS widgets

    func refreshWidgets() {
        guard !isPreview else { placedWidgets = Self.sampleWidgets; return }
        let geo = desk
        DispatchQueue.global(qos: .userInitiated).async {
            let prefs = DesktopWidgets.exportPrefs(), readable = prefs != nil
            let list = prefs.map { DesktopWidgets.placed(in: $0, menuBar: geo.menuBar, visibleSize: geo.visibleSize) } ?? []
            deskLog.notice("widgets: \(readable ? "read \(list.count) on the desktop" : "the layout can't be read", privacy: .public)")
            DispatchQueue.main.async {
                self.placedWidgets = list
                self.widgetsBlocked = !readable
            }
        }
    }

    /// Changes the desktop's widgets (Notification Center restarts, the widgets blink once) and reads them back.
    func applyWidget(_ change: DesktopWidgets.Change) {
        guard !isPreview else { return }
        let geo = desk
        // show the widget where it was put right away; Notification Center takes a moment to redraw
        if case let .move(id, to) = change, let i = placedWidgets.firstIndex(where: { $0.id == id }) { placedWidgets[i].frame.origin = to }
        if case let .remove(id) = change { placedWidgets.removeAll { $0.id == id } }
        widgetMessage = "Updating the desktop…"
        DispatchQueue.global(qos: .userInitiated).async {
            let error = DesktopWidgets.apply(change, menuBar: geo.menuBar, visibleSize: geo.visibleSize)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                self.widgetMessage = error
                self.refreshWidgets()
                if error == nil { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if self.widgetMessage == nil { self.refreshWidgets() } } }
            }
        }
    }

    func addWidget(kind: String, family: Int) {
        let geo = desk
        let taken = placedWidgets.map(\.frame) + config.tiles.map { CGRect(x: $0.x, y: $0.y, width: $0.size, height: $0.size) }
        let spot = DesktopWidgets.freeSpot(family: family, taken: taken, menuBar: geo.menuBar, screen: geo.screen)
        applyWidget(.add(kind: kind, family: family, at: spot))
    }

    func resizeWidget(_ w: DesktopWidgets.Placed, family: Int) {
        guard family != w.family else { return }
        applyWidget(.resize(id: w.id, family: family))
    }

    /// A new picture from the user, put on the desktop as its own Picture widget.
    func addPictureWidget() {
        guard let url = chooseFiles(types: [.image], multiple: false).first, let name = importFile(url), config.photos.count < 9 else { return }
        config.photos.append(name)
        addWidget(kind: "vitrina.picture.\(config.photos.count)", family: 1)
    }

    /// One of the user's pictures on the desktop: its widget is found (or made) behind the scenes.
    func addPicture(_ name: String) {
        if let i = config.photos.firstIndex(of: name) { addWidget(kind: "vitrina.picture.\(i + 1)", family: 1); return }
        guard config.photos.count < 9 else { return }
        config.photos.append(name)
        addWidget(kind: "vitrina.picture.\(config.photos.count)", family: 1)
    }

    func pictureNumber(_ kind: String) -> Int? { Int(kind.replacingOccurrences(of: "vitrina.picture.", with: "")) }

    func pictureURL(forWidgetKind kind: String) -> URL? {
        guard let n = pictureNumber(kind), config.photos.indices.contains(n - 1) else { return nil }
        return AppGroup.mediaFolder.appendingPathComponent(config.photos[n - 1])
    }

    func replacePicture(forWidgetKind kind: String) {
        guard let url = chooseFiles(types: [.image], multiple: false).first else { return }
        setPicture(url, forWidgetKind: kind)
    }

    private func setPicture(_ url: URL, forWidgetKind kind: String) {
        guard let n = pictureNumber(kind), let name = importFile(url) else { return }
        var photos = config.photos
        while photos.count < n { photos.append(name) }
        photos[n - 1] = name
        config.photos = photos              // saving reloads the widgets
    }

    // MARK: live tiles

    func updateTile(_ id: String, _ change: (inout TileCard) -> Void) {
        guard let i = config.tiles.firstIndex(where: { $0.id == id }) else { return }
        var t = config.tiles[i]; change(&t); config.tiles[i] = t
    }

    @discardableResult
    func addTile() -> String? {
        let geo = desk
        let taken = placedWidgets.map(\.frame) + config.tiles.map { CGRect(x: $0.x, y: $0.y, width: $0.size, height: $0.size) }
        let spot = DesktopWidgets.freeSpot(family: 1, taken: taken, menuBar: geo.menuBar, screen: geo.screen)
        let set = config.tiles.count % 2 == 0 ? "set:nature" : "set:cosmos"
        let t = TileCard(name: "Tile \(config.tiles.count + 1)", x: spot.x, y: spot.y, size: 164, pictures: [set])
        config.tiles.append(t)
        return t.id
    }

    func duplicateTile(_ id: String) -> String? {
        guard var t = config.tiles.first(where: { $0.id == id }) else { return nil }
        t.id = UUID().uuidString; t.name += " copy"; t.x = min(desk.screen.width - t.size, t.x + 180)
        config.tiles.append(t)
        return t.id
    }

    func addPictures(toTile id: String) {
        let names = chooseFiles(types: [.image], multiple: true).compactMap { importFile($0) }
        guard !names.isEmpty else { return }
        updateTile(id) { $0.pictures = $0.pictures.filter { !$0.hasPrefix("set:") } + names }
    }

    // MARK: files dropped on the desk

    func dropped(_ url: URL, on target: DeskSelection?) {
        let isImage = ["jpg", "jpeg", "png", "heic", "tiff", "gif", "webp"].contains(url.pathExtension.lowercased())
        switch target {
        case let .tile(id)?:
            guard isImage, let name = importFile(url) else { return }
            updateTile(id) { $0.pictures = $0.pictures.filter { !$0.hasPrefix("set:") } + [name] }
        case let .item(id)?:
            guard let it = config.items.first(where: { $0.id == id }) else { return }
            let isVideo = AppModel.isVideo(url.lastPathComponent)
            if it.kind == .sticker, isImage, let name = StickerMaker.cutOut(url) { refreshMedia(); updateItem(id) { $0.file = name } }
            else if (it.kind == .picture && isImage) || (it.kind == .video && isVideo), let name = importFile(url) { updateItem(id) { $0.file = name } }
        case let .widget(id)?:
            guard isImage, let w = placedWidgets.first(where: { $0.id == id }), w.kind.hasPrefix("vitrina.picture.") else { return }
            setPicture(url, forWidgetKind: w.kind)
        default:
            if let name = importFile(url) { useMedia(name) }
        }
    }

    // MARK: what the desk shows

    var wallpaperPreviewURL: URL? {
        guard config.wallpaperEnabled else { return NSScreen.screens.first.flatMap { NSWorkspace.shared.desktopImageURL(for: $0) } }
        switch config.wallpaper.kind {
        case .bundled: return manifest.wallpapers.first { $0.id == config.wallpaper.value }.flatMap { Catalog.file($0.still) }
        case .video, .image: return AppGroup.mediaFolder.appendingPathComponent(config.wallpaper.value)
        }
    }

    var wallpaperName: String {
        guard config.wallpaperEnabled else { return "macOS picture" }
        if config.wallpaper.kind == .bundled { return manifest.wallpapers.first { $0.id == config.wallpaper.value }?.title ?? "—" }
        return (config.wallpaper.value as NSString).deletingPathExtension
    }

    /// The user's own videos and pictures meant as wallpapers (not the ones used by tiles and widgets).
    var ownWallpapers: [String] {
        let used = Set(config.photos + config.tiles.flatMap(\.pictures))
        return media.filter { name in
            let ext = (name as NSString).pathExtension.lowercased()
            let fits = AppModel.isVideo(name) || ["jpg", "jpeg", "png", "heic", "tiff"].contains(ext)
            return fits && (!used.contains(name) || config.wallpaper.value == name)
        }
    }

    static let sampleWidgets: [DesktopWidgets.Placed] = [
        .init(id: "s1", extensionID: DesktopWidgets.extensionID, kind: "vitrina.label", family: 2, frame: CGRect(x: 16, y: 53, width: 344, height: 164)),
        .init(id: "s3", extensionID: DesktopWidgets.extensionID, kind: "vitrina.nowplaying", family: 2, frame: CGRect(x: 1152, y: 53, width: 344, height: 164)),
    ]
}

// MARK: Velvane's own things (desk items)

extension AppModel {
    func updateItem(_ id: String, _ change: (inout DeskItem) -> Void) {
        guard let i = config.items.firstIndex(where: { $0.id == id }) else { return }
        var it = config.items[i]; change(&it); config.items[i] = it
    }

    /// Puts a new thing on a free spot; pictures, stickers and videos take their file's shape.
    @discardableResult
    func addItem(_ kind: DeskItem.Kind, file: String = "") -> String? {
        var size = DeskItem.defaultSize(kind)
        if !file.isEmpty, let ratio = mediaRatio(file) {
            let longest = max(size.width, size.height)
            size = ratio >= 1 ? CGSize(width: longest, height: (longest / ratio).rounded()) : CGSize(width: (longest * ratio).rounded(), height: longest)
        }
        let geo = desk
        let taken = placedWidgets.map(\.frame) + config.tiles.map { CGRect(x: $0.x, y: $0.y, width: $0.size, height: $0.size) } + config.items.map(\.frame)
        let spot = freeSpot(size, taken: taken, geo: geo)
        var it = DeskItem(kind: kind, x: spot.x, y: spot.y, width: size.width, height: size.height)
        it.file = file
        switch kind {
        case .clock: it.font = .sans; it.fontSize = 96
        case .text: it.text = "Your words"; it.font = .didot; it.fontSize = 64
        case .calendar: it.text = config.labelText; it.backdrop = .card
        case .nowPlaying: it.backdrop = .card
        default: break
        }
        config.items.append(it)
        return it.id
    }

    /// The first spot where the thing fits without covering anything, scanning the middle of the screen first.
    private func freeSpot(_ size: CGSize, taken: [CGRect], geo: DeskGeometry) -> CGPoint {
        let top = geo.menuBar + 40
        var candidates: [CGPoint] = []
        var y = top
        while y + size.height < geo.screen.height - 20 {
            var x = (geo.screen.width - size.width) / 2
            for k in 0..<12 {
                let dx = CGFloat((k + 1) / 2) * 120 * (k % 2 == 0 ? 1 : -1)
                candidates.append(CGPoint(x: min(max(16, x + dx), geo.screen.width - size.width - 16), y: y))
            }
            x = 0; y += 90
        }
        return candidates.first { p in !taken.contains { $0.insetBy(dx: -6, dy: -6).intersects(CGRect(origin: p, size: size)) } }
            ?? CGPoint(x: (geo.screen.width - size.width) / 2, y: top)
    }

    private func mediaRatio(_ file: String) -> CGFloat? {
        let url = AppGroup.mediaFolder.appendingPathComponent(file)
        if AppModel.isVideo(file) {
            guard let t = AVURLAsset(url: url).tracks(withMediaType: .video).first else { return nil }
            let s = t.naturalSize.applying(t.preferredTransform)
            return abs(s.height) > 0 ? abs(s.width / s.height) : nil
        }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? CGFloat, let h = p[kCGImagePropertyPixelHeight] as? CGFloat, h > 0 else { return nil }
        let o = (p[kCGImagePropertyOrientation] as? Int) ?? 1
        return o >= 5 ? h / w : w / h
    }

    func addItemFromMac(_ kind: DeskItem.Kind) -> String? {
        let types: [UTType] = kind == .video ? [.movie] : [.image]
        guard let url = chooseFiles(types: types, multiple: false).first else { return nil }
        if kind == .sticker {
            guard let name = StickerMaker.cutOut(url) else { widgetMessage = "Couldn't find a subject to cut out in that photo."; return nil }
            refreshMedia()
            return addItem(.sticker, file: name)
        }
        guard let name = importFile(url) else { return nil }
        return addItem(kind, file: name)
    }

    func replaceItemFile(_ id: String) {
        guard let it = config.items.first(where: { $0.id == id }) else { return }
        let types: [UTType] = it.kind == .video ? [.movie] : [.image]
        guard let url = chooseFiles(types: types, multiple: false).first else { return }
        let name = it.kind == .sticker ? StickerMaker.cutOut(url) : importFile(url)
        guard let name else { widgetMessage = "Couldn't use that file."; return }
        refreshMedia()
        updateItem(id) { $0.file = name }
    }

    func duplicateItem(_ id: String) -> String? {
        guard var it = config.items.first(where: { $0.id == id }) else { return nil }
        it.id = UUID().uuidString; it.x = min(desk.screen.width - it.width, it.x + 40); it.y = min(desk.screen.height - it.height, it.y + 40)
        config.items.append(it)
        return it.id
    }

    func bringToFront(_ id: String) {
        guard let i = config.items.firstIndex(where: { $0.id == id }) else { return }
        let it = config.items.remove(at: i); config.items.append(it)
    }

    /// The first run's "Begin": a desk that already looks finished. Only fills what is empty: a clock in Didot low
    /// on the left, and two changing-picture tiles, one at each side.
    func dressDefaults() {
        let geo = desk
        if !config.onboarded {
            config.island.showWhenIdle = true
            config.island.idleStyle = geo.notch == nil ? .dot : .clock
        }
        if config.items.isEmpty {
            var clock = DeskItem(kind: .clock, x: 64, y: geo.screen.height - 300, width: 520, height: 200)
            clock.font = .didot; clock.fontSize = 120; clock.seconds = false; clock.showDate = true; clock.align = .leading
            config.items.append(clock)
        }
        if config.tiles.isEmpty {
            _ = addTile()
            if var right = config.tiles.first {
                right.id = UUID().uuidString; right.name = "Tile 2"; right.pictures = ["set:cosmos"]
                right.x = geo.screen.width - right.size - 24
                config.tiles.append(right)
            }
        }
    }
}

