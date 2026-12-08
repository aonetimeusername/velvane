import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum DeskSelection: Hashable { case wallpaper, island, tile(String), widget(String), item(String) }

/// Small pictures for the Desk, kept so dragging doesn't read files 60 times a second.
enum Thumbs {
    private static let cache = NSCache<NSString, CGImage>()
    static func image(_ url: URL?, _ px: Int) -> CGImage? {
        guard let url else { return nil }
        let key = "\(url.path)#\(px)" as NSString
        if let c = cache.object(forKey: key) { return c }
        let img = ["mp4", "mov", "m4v"].contains(url.pathExtension.lowercased()) ? VideoThumb.image(url) : ImageLoader.cgImage(url, maxPixel: px)
        if let img { cache.setObject(img, forKey: key) }
        return img
    }
}

// MARK: - Canvas

struct DeskCanvas: View {
    @EnvironmentObject var model: AppModel
    @Binding var selection: DeskSelection?
    /// The whole window is the desk (no frame round it); the tag opens beside the selected thing.
    var fullBleed = true
    var showsTag = true
    /// false: only the wallpaper (behind the island's close-up).
    var showsThings = true
    /// A wallpaper shown for a moment (the pointer over one in the Wallpaper panel).
    var wallpaperOverride: URL? = nil
    @State private var moving: (id: String, offset: CGSize)?
    @State private var resizing: (id: String, delta: CGFloat)?
    @State private var resizingItem: (id: String, size: CGSize)?
    @State private var dropping = false
    @State private var hovered: String?
    @State private var tagHeight: CGFloat = 320
    @State private var footHeight: CGFloat = 44

    var body: some View {
        let geo = model.desk
        GeometryReader { g in
            let s = g.size.width / geo.screen.width
            ZStack(alignment: .topLeading) {
                wallpaper(size: g.size)
                    .contentShape(Rectangle())
                    .onTapGesture { selection = .wallpaper }
                Rectangle().fill(Color.black.opacity(0.28)).frame(width: g.size.width, height: geo.menuBar * s)
                    .allowsHitTesting(false)
                if let n = geo.notch { notch(n, s) }
                if showsThings {
                    ForEach(model.placedWidgets) { w in widget(w, s, geo) }
                    ForEach(model.config.tiles) { t in tile(t, s, geo) }
                    ForEach(model.config.items) { it in item(it, s, geo) }
                    if showsTag { tag(s, g.size, geo) }
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            // drags measure in the canvas, not in the thing being moved (which moves with them: that made it jitter)
            .coordinateSpace(name: "desk")
            .overlay(Rectangle().strokeBorder(Color.white.opacity(dropping ? 0.8 : 0), lineWidth: 1))
            .onDrop(of: [.fileURL], isTargeted: $dropping) { providers, location in
                drop(providers, at: CGPoint(x: location.x / s, y: location.y / s))
            }
        }
        .aspectRatio(geo.screen.width / geo.screen.height, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: fullBleed ? 0 : 10))
    }

    private func wallpaper(size: CGSize) -> some View {
        PhotoFill(image: Thumbs.image(wallpaperOverride ?? model.wallpaperPreviewURL, 1200)).frame(width: size.width, height: size.height).clipped()
            .animation(.easeInOut(duration: 0.35), value: wallpaperOverride)
    }

    // MARK: the tag

    /// Where the selected thing is on the canvas.
    private func rect(of sel: DeskSelection, _ s: CGFloat) -> CGRect? {
        switch sel {
        case let .tile(id): return model.config.tiles.first { $0.id == id }.map { CGRect(x: $0.x * s, y: $0.y * s, width: $0.size * s, height: $0.size * s) }
        case let .item(id): return model.config.items.first { $0.id == id }.map { CGRect(x: $0.x * s, y: $0.y * s, width: $0.width * s, height: $0.height * s) }
        case let .widget(id): return model.placedWidgets.first { $0.id == id }.map { CGRect(x: $0.frame.minX * s, y: $0.frame.minY * s, width: $0.frame.width * s, height: $0.frame.height * s) }
        default: return nil
        }
    }

    /// The selected thing's settings, on a glass tag beside it (left of it when there's no room on the right);
    /// hidden while it's dragged.
    @ViewBuilder private func tag(_ s: CGFloat, _ size: CGSize, _ geo: DeskGeometry) -> some View {
        if moving == nil, resizing == nil, resizingItem == nil, let sel = selection, let r = rect(of: sel, s) {
            let w: CGFloat = 256, bar = geo.menuBar * s, margin: CGFloat = 16
            // as tall as it needs, never taller than the desk; beside the thing's top, moved up if it would run off
            let h = min(tagHeight + footHeight, size.height - bar - margin * 2)
            let y = min(max(bar + margin, r.minY), size.height - margin - h)
            // the side that fits and covers less of the other things on the desk
            let rightX = r.maxX + 12, leftX = r.minX - 12 - w
            let fitsRight = rightX + w <= size.width - margin, fitsLeft = leftX >= margin
            let right = fitsRight && (!fitsLeft || covered(CGRect(x: rightX, y: y, width: w, height: h), s, except: sel)
                                                 <= covered(CGRect(x: leftX, y: y, width: w, height: h), s, except: sel))
            let x = right ? rightX : max(margin, leftX)
            VStack(spacing: 0) {
                ScrollView(showsIndicators: false) {
                    TagView(selection: $selection)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tagHeight = $0 }
                }
                .mask {     // a soft bottom edge when there is more to scroll
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .black.opacity(tagHeight + footHeight > h + 1 ? 0 : 1)], startPoint: .top, endPoint: .bottom).frame(height: 20)
                    }
                }
                TagActions(selection: $selection)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footHeight = $0 }
            }
            .frame(width: w, height: h)
            .glass()
            .offset(x: x, y: y)
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: right ? .topLeading : .topTrailing)))
            .id(sel)
        }
    }

    /// How much of the other things a rectangle would cover (in points squared).
    private func covered(_ box: CGRect, _ s: CGFloat, except sel: DeskSelection) -> CGFloat {
        let others: [DeskSelection] = model.config.items.map { .item($0.id) } + model.config.tiles.map { .tile($0.id) }
            + model.placedWidgets.map { .widget($0.id) }
        return others.filter { $0 != sel }.compactMap { rect(of: $0, s) }.reduce(0) { sum, r in
            let i = r.intersection(box)
            return sum + (i.isNull ? 0 : i.width * i.height)
        }
    }

    private func hover(_ id: String) -> (Bool) -> Void {
        { inside in withAnimation(Look.hover) { if inside { hovered = id } else if hovered == id { hovered = nil } } }
    }

    private func notch(_ n: CGRect, _ s: CGFloat) -> some View {
        let w = (n.width + 40) * s, h = n.height * s
        let swell: CGFloat = hovered == "notch" ? 6 : 0
        return UnevenRoundedRectangle(bottomLeadingRadius: h * 0.45, bottomTrailingRadius: h * 0.45)
            .fill(Color.black)
            .frame(width: w + swell, height: h + swell / 2)
            .frame(width: w, height: h, alignment: .top)
            .onHover(perform: hover("notch"))
            .contentShape(Rectangle())
            .onTapGesture { selection = .island }
            .help("The island")
            .offset(x: n.midX * s - w / 2, y: 0)
    }

    // MARK: live tiles

    private func tile(_ t: TileCard, _ s: CGFloat, _ geo: DeskGeometry) -> some View {
        let off = moving?.id == t.id ? moving!.offset : .zero
        let side = max(60, t.size + (resizing?.id == t.id ? resizing!.delta : 0)) * s
        let selected = selection == .tile(t.id)
        let first = Catalog.tilePictures(t.pictures).first
        return PhotoFill(image: Thumbs.image(first, 300))
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: t.corner * s, style: .continuous))
            .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
            .overlay(Stitches(strength: selected ? 1 : hovered == t.id ? 0.5 : 0))
            .overlay(alignment: .bottomTrailing) { if selected { resizeHandle(t, s) } }
            .contentShape(Rectangle())
            .onHover(perform: hover(t.id))
            .onTapGesture { selection = .tile(t.id) }
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("desk"))
                .onChanged { v in selection = .tile(t.id); moving = (t.id, v.translation) }
                .onEnded { v in
                    moving = nil
                    let p = geo.snapped(CGPoint(x: t.x + v.translation.width / s, y: t.y + v.translation.height / s), size: CGSize(width: t.size, height: t.size))
                    model.updateTile(t.id) { $0.x = p.x; $0.y = p.y }
                })
            .contextMenu {
                Button("Add Pictures…") { model.addPictures(toTile: t.id) }
                Button("Duplicate") { selection = model.duplicateTile(t.id).map { .tile($0) } }
                Divider()
                Button("Delete", role: .destructive) { model.config.tiles.removeAll { $0.id == t.id }; selection = nil }
            }
            .offset(x: t.x * s + off.width, y: t.y * s + off.height)
    }

    /// The bottom-right stitch is the handle: a 20-point spot round it takes the drag.
    private static var handle: some View { Color.white.opacity(0.001).frame(width: 20, height: 20).offset(x: 8, y: 8) }

    private func resizeHandle(_ t: TileCard, _ s: CGFloat) -> some View {
        Self.handle
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("desk"))
                .onChanged { v in resizing = (t.id, max(v.translation.width, v.translation.height) / s) }
                .onEnded { v in
                    resizing = nil
                    let d = max(v.translation.width, v.translation.height) / s
                    model.updateTile(t.id) { $0.size = min(600, max(60, ($0.size + d).rounded())) }
                })
            .help("Drag to resize")
    }

    // MARK: Velvane's own things

    private func item(_ it: DeskItem, _ s: CGFloat, _ geo: DeskGeometry) -> some View {
        let off = moving?.id == it.id ? moving!.offset : .zero
        let selected = selection == .item(it.id)
        var shown = it
        if let r = resizingItem, r.id == it.id { shown.width = r.size.width; shown.height = r.size.height }
        // only "Now playing" needs the track: reading it for every item made each mouse move read files
        let music = it.kind == .nowPlaying
        return DeskItemView(item: shown, now: .now, nowPlaying: music ? model.deskNowPlaying : nil,
                            artwork: music ? model.deskArtwork : nil)
            .frame(width: shown.width, height: shown.height)
            .scaleEffect(s, anchor: .topLeading)
            .frame(width: shown.width * s, height: shown.height * s, alignment: .topLeading)
            .overlay(Stitches(strength: selected ? 1 : hovered == it.id ? 0.5 : 0))
            .overlay(alignment: .bottomTrailing) { if selected { itemHandle(it, s) } }
            .contentShape(Rectangle())
            .onHover(perform: hover(it.id))
            .onTapGesture { selection = .item(it.id) }
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("desk"))
                .onChanged { v in selection = .item(it.id); moving = (it.id, v.translation) }
                .onEnded { v in
                    moving = nil
                    let p = geo.snapped(CGPoint(x: it.x + v.translation.width / s, y: it.y + v.translation.height / s), size: it.frame.size)
                    model.updateItem(it.id) { $0.x = p.x; $0.y = p.y }
                })
            .contextMenu {
                if [.picture, .sticker, .video].contains(it.kind) { Button("Choose Another…") { model.replaceItemFile(it.id) } }
                Button("Duplicate") { selection = model.duplicateItem(it.id).map { .item($0) } }
                Button("Bring to Front") { model.bringToFront(it.id) }
                Divider()
                Button("Delete", role: .destructive) { model.config.items.removeAll { $0.id == it.id }; selection = nil }
            }
            .offset(x: it.x * s + off.width, y: it.y * s + off.height)
    }

    private func itemHandle(_ it: DeskItem, _ s: CGFloat) -> some View {
        Self.handle
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("desk"))
                .onChanged { v in resizingItem = (it.id, Self.resized(it, by: v.translation, scale: s)) }
                .onEnded { v in
                    resizingItem = nil
                    let size = Self.resized(it, by: v.translation, scale: s)
                    model.updateItem(it.id) { $0.width = size.width.rounded(); $0.height = size.height.rounded() }
                })
            .help("Drag to resize")
    }

    /// Pictures, stickers and videos keep their shape; words and clocks stretch freely.
    static func resized(_ it: DeskItem, by t: CGSize, scale s: CGFloat) -> CGSize {
        let w = max(40, it.width + t.width / s), h = max(30, it.height + t.height / s)
        guard it.keepsAspect else { return CGSize(width: w, height: h) }
        let k = max(w / it.width, h / it.height)
        return CGSize(width: max(40, it.width * k), height: max(40, it.height * k))
    }

    // MARK: macOS widgets

    private func widget(_ w: DesktopWidgets.Placed, _ s: CGFloat, _ geo: DeskGeometry) -> some View {
        let off = moving?.id == w.id ? moving!.offset : .zero
        let selected = selection == .widget(w.id)
        let r = w.frame
        return WidgetPreview(widget: w)
            .frame(width: r.width * s, height: r.height * s)
            .clipShape(RoundedRectangle(cornerRadius: 22 * s, style: .continuous))
            .opacity(w.isOurs ? 1 : 0.6)
            .overlay(Stitches(strength: selected ? 1 : hovered == w.id ? 0.5 : 0))
            .contentShape(Rectangle())
            .onHover(perform: hover(w.id))
            .onTapGesture { selection = .widget(w.id) }
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("desk"))
                .onChanged { v in guard w.isOurs else { return }; selection = .widget(w.id); moving = (w.id, v.translation) }
                .onEnded { v in
                    moving = nil
                    guard w.isOurs else { return }
                    let p = geo.snapped(CGPoint(x: r.minX + v.translation.width / s, y: r.minY + v.translation.height / s), size: r.size)
                    model.applyWidget(.move(id: w.id, to: p))
                })
            .contextMenu { WidgetMenu(widget: w, selection: $selection) }
            .offset(x: r.minX * s + off.width, y: r.minY * s + off.height)
    }

    // MARK: dropping files

    private func drop(_ providers: [NSItemProvider], at p: CGPoint) -> Bool {
        let target: DeskSelection? = {
            if let t = model.config.tiles.first(where: { CGRect(x: $0.x, y: $0.y, width: $0.size, height: $0.size).contains(p) }) { return .tile(t.id) }
            if let it = model.config.items.last(where: { $0.frame.contains(p) }) { return .item(it.id) }
            if let w = model.placedWidgets.first(where: { $0.isOurs && $0.frame.contains(p) }) { return .widget(w.id) }
            return nil
        }()
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in model.dropped(url, on: target) }
            }
        }
        if let target { selection = target } else { selection = .wallpaper }
        return true
    }
}

/// What a macOS widget looks like, for the Desk: Velvane's own drawn as they are, others as a labelled card.
struct WidgetPreview: View {
    @EnvironmentObject var model: AppModel
    var widget: DesktopWidgets.Placed

    var body: some View {
        if widget.isOurs {
            ours
        } else {
            ZStack {
                Color.white.opacity(0.12)
                VStack(spacing: 4) {
                    Image(systemName: "square.dashed").font(.system(size: 14))
                    Text(DeskNames.app(widget.extensionID)).font(.system(size: 9, weight: .medium)).lineLimit(1)
                }
                .foregroundStyle(.white.opacity(0.8))
            }
        }
    }

    @ViewBuilder private var ours: some View {
        let size = DesktopWidgets.size(family: widget.family)
        Group {
            switch widget.kind {
            case "vitrina.label":
                LabelCalendarView(date: .now, wordmark: model.config.labelText, line: model.config.labelLine)
            case "vitrina.clock":
                LabelClockView(date: .now, wordmark: model.config.labelText)
            case "vitrina.nowplaying":
                NowPlayingTileView(state: model.deskNowPlaying ?? .sample, artwork: model.deskArtwork ?? SampleArt.image, wide: widget.family != 1)
            default:
                PhotoFill(image: Thumbs.image(model.pictureURL(forWidgetKind: widget.kind), 400))
            }
        }
        .frame(width: size.width, height: size.height)
        .scaleEffect(1, anchor: .topLeading)
        .background(Color.black)
        .modifier(FitInside(size: size))
    }
}

/// Draws a fixed-size view scaled down to whatever frame it is given.
struct FitInside: ViewModifier {
    var size: CGSize
    func body(content: Content) -> some View {
        GeometryReader { g in
            content.scaleEffect(min(g.size.width / size.width, g.size.height / size.height), anchor: .topLeading)
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        }
    }
}

enum DeskNames {
    static func widget(_ kind: String) -> String {
        switch kind {
        case "vitrina.label": return "Label calendar"
        case "vitrina.clock": return "Label clock"
        case "vitrina.nowplaying": return "Now playing"
        case "vitrina.photo": return "Photo"
        default:
            if kind.hasPrefix("vitrina.picture.") { return "Picture" }
            return kind
        }
    }
    static func app(_ extensionID: String) -> String {
        let parts = extensionID.split(separator: ".")
        return parts.count >= 3 ? String(parts[2]).capitalized : extensionID
    }
    static func family(_ f: Int) -> String { [1: "Small", 2: "Medium", 3: "Large"][f] ?? "Small" }
}

struct WidgetMenu: View {
    @EnvironmentObject var model: AppModel
    var widget: DesktopWidgets.Placed
    @Binding var selection: DeskSelection?

    var body: some View {
        if widget.isOurs {
            if widget.kind.hasPrefix("vitrina.picture.") {
                Button("Change Picture…") { model.replacePicture(forWidgetKind: widget.kind) }
            }
            if widget.kind != "vitrina.clock" {
                Menu("Size") {
                    ForEach(sizes, id: \.self) { f in
                        Button(DeskNames.family(f)) { model.resizeWidget(widget, family: f) }.disabled(f == widget.family)
                    }
                }
            }
            Divider()
            Button("Remove from Desktop", role: .destructive) { model.applyWidget(.remove(id: widget.id)); selection = nil }
        } else {
            Text("\(DeskNames.app(widget.extensionID)) widget — change it on the desktop")
        }
    }

    private var sizes: [Int] {
        switch widget.kind {
        case "vitrina.label", "vitrina.nowplaying": return widget.kind == "vitrina.label" ? [2] : [1, 2]
        default: return [1, 2, 3]
        }
    }
}

/// Selection drawn as four tacking stitches, one at each corner, three points outside the thing: as if sewn on.
/// When a thing becomes selected they are drawn in one after another.
struct Stitches: View {
    var strength: Double            // 0 hidden, 0.5 under the pointer, 1 selected
    @State private var drawn: CGFloat = 1
    var body: some View {
        GeometryReader { g in
            let r = CGRect(origin: .zero, size: g.size).insetBy(dx: -3, dy: -3)
            ZStack {
                stitch(at: CGPoint(x: r.minX, y: r.minY), dir: -1, order: 0)
                stitch(at: CGPoint(x: r.maxX, y: r.minY), dir: 1, order: 1)
                stitch(at: CGPoint(x: r.maxX, y: r.maxY), dir: -1, order: 2)
                stitch(at: CGPoint(x: r.minX, y: r.maxY), dir: 1, order: 3)
            }
        }
        .opacity(strength)
        .allowsHitTesting(false)
        .onChange(of: strength >= 1) { _, selected in
            guard selected else { return }
            drawn = 0
            withAnimation(.easeOut(duration: 0.28)) { drawn = 1 }
        }
    }
    /// A 7-point stroke at 45° through the corner point.
    private func stitch(at p: CGPoint, dir: CGFloat, order: Int) -> some View {
        let d: CGFloat = 2.5
        let a = CGPoint(x: p.x - d * dir, y: p.y - d), b = CGPoint(x: p.x + d * dir, y: p.y + d)
        let from = min(1, max(0, drawn * 4 - CGFloat(order)))
        return Path { path in path.move(to: a); path.addLine(to: b) }
            .trim(from: 0, to: from)
            .stroke(Color.white, style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
    }
}
