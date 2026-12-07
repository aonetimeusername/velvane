import AVFoundation
import AppKit
import SwiftUI

/// Something Velvane draws on the desktop itself, over the wallpaper and under the windows: any size, anywhere,
/// as many as you like, and it can move (a clock ticks, a video plays). Unlike macOS widgets, nothing limits where
/// it goes or how big it is.
struct DeskItem: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable { case clock, text, picture, sticker, video, calendar, nowPlaying }
    enum Font: String, Codable, CaseIterable { case didot, bodoni, baskerville, serif, futura, avenir, helvetica, sans, mono, copperplate, script }
    enum Backdrop: String, Codable, CaseIterable { case none, card, glass }
    /// Around words and clocks.
    enum Frame: String, Codable, CaseIterable { case none, line, double, rounded, pill, corners, label }
    /// Around pictures, stickers and videos.
    enum PictureFrame: String, Codable, CaseIterable { case none, border, polaroid, shadow }
    /// The colour of words and clocks: white, black, polished silver, or any colour.
    enum Ink: String, Codable, CaseIterable { case white, black, silver, custom }
    enum Align: String, Codable, CaseIterable { case leading, center, trailing }

    var id = UUID().uuidString
    var kind: Kind = .text
    /// Top-left corner and size in desktop points, from the top-left of the main screen (menu bar included).
    var x: Double = 400, y: Double = 300, width: Double = 360, height: Double = 120
    var text = "Your words"             // text; the calendar's wordmark
    var font: Font = .didot
    var fontSize: Double = 56
    var dark = false                    // before `ink`: black instead of white (still read from older settings)
    var ink: Ink = .white
    var inkHex = "#FFFFFF"              // the colour when `ink` is custom
    var frameStyle: Frame = .none
    var pictureFrame: PictureFrame = .none
    var tracking: Double = 0            // letter spacing, as a share of the size
    var uppercase = false
    var align: Align = .center
    var glow = false                    // a soft light around words and clocks
    var mono = false                    // pictures, stickers and videos in black and white
    var file = ""                       // picture, sticker or video: a file in the media folder
    var seconds = true
    var hours24 = true
    var showDate = true
    var backdrop: Backdrop = .none
    var corner: Double = 22
    var opacity: Double = 1

    init(kind: Kind, x: Double = 400, y: Double = 300, width: Double = 360, height: Double = 120) {
        self.kind = kind; self.x = x; self.y = y; self.width = width; self.height = height
    }

    var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    /// Pictures, stickers and videos keep their shape when resized.
    var keepsAspect: Bool { [.picture, .sticker, .video].contains(kind) }

    static func title(_ k: Kind) -> String {
        switch k {
        case .clock: return "Clock"
        case .text: return "Words"
        case .picture: return "Picture"
        case .sticker: return "Sticker"
        case .video: return "Video"
        case .calendar: return "Calendar"
        case .nowPlaying: return "Now playing"
        }
    }
    static func fontName(_ f: Font) -> String {
        switch f {
        case .didot: return "Didot"
        case .bodoni: return "Bodoni"
        case .baskerville: return "Baskerville"
        case .serif: return "New York"
        case .futura: return "Futura"
        case .avenir: return "Avenir"
        case .helvetica: return "Helvetica"
        case .sans: return "SF Pro"
        case .mono: return "Mono"
        case .copperplate: return "Copperplate"
        case .script: return "Script"
        }
    }
    /// Fonts that come with every Mac.
    static func swiftUIFont(_ f: Font, size: CGFloat, weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font {
        switch f {
        case .didot: return .custom("Didot", size: size)
        case .bodoni: return .custom("Bodoni 72", size: size)
        case .baskerville: return .custom("Baskerville", size: size)
        case .serif: return .system(size: size, weight: weight, design: .serif)
        case .futura: return .custom("Futura", size: size).weight(weight == .regular ? .medium : weight)
        case .avenir: return .custom("Avenir Next", size: size).weight(weight == .regular ? .medium : weight)
        case .helvetica: return .custom("Helvetica Neue", size: size).weight(weight)
        case .sans: return .system(size: size, weight: weight == .regular ? .semibold : weight)
        case .mono: return .system(size: size, weight: weight, design: .monospaced)
        case .copperplate: return .custom("Copperplate", size: size)
        case .script: return .custom("SnellRoundhand-Bold", size: size)
        }
    }
    static func frameName(_ f: Frame) -> String {
        switch f {
        case .none: return "None"
        case .line: return "Line"
        case .double: return "Double"
        case .rounded: return "Rounded"
        case .pill: return "Pill"
        case .corners: return "Corners"
        case .label: return "Label"
        }
    }
    static func pictureFrameName(_ f: PictureFrame) -> String {
        switch f { case .none: return "None"; case .border: return "Border"; case .polaroid: return "Instant"; case .shadow: return "Shadow" }
    }
    static func inkName(_ i: Ink) -> String {
        switch i { case .white: return "White"; case .black: return "Black"; case .silver: return "Silver"; case .custom: return "Colour" }
    }
}

extension DeskItem {
    enum CodingKeys: String, CodingKey {
        case id, kind, x, y, width, height, text, font, fontSize, dark, file, seconds, hours24, showDate, backdrop, corner, opacity
        case ink, inkHex, frameStyle, pictureFrame, tracking, uppercase, align, glow, mono
    }
    /// Tolerant: anything missing or unreadable keeps its default.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var d = DeskItem(kind: .text)
        d.id = c.value(.id, d.id); d.kind = c.value(.kind, d.kind)
        d.x = c.value(.x, d.x); d.y = c.value(.y, d.y); d.width = c.value(.width, d.width); d.height = c.value(.height, d.height)
        d.text = c.value(.text, d.text); d.font = c.value(.font, d.font); d.fontSize = c.value(.fontSize, d.fontSize)
        d.dark = c.value(.dark, d.dark); d.file = c.value(.file, d.file)
        d.seconds = c.value(.seconds, d.seconds); d.hours24 = c.value(.hours24, d.hours24); d.showDate = c.value(.showDate, d.showDate)
        d.backdrop = c.value(.backdrop, d.backdrop); d.corner = c.value(.corner, d.corner); d.opacity = c.value(.opacity, d.opacity)
        d.ink = c.value(.ink, d.dark ? .black : .white); d.inkHex = c.value(.inkHex, d.inkHex)
        d.frameStyle = c.value(.frameStyle, d.frameStyle); d.pictureFrame = c.value(.pictureFrame, d.pictureFrame)
        d.tracking = c.value(.tracking, d.tracking); d.uppercase = c.value(.uppercase, d.uppercase); d.align = c.value(.align, d.align)
        d.glow = c.value(.glow, d.glow); d.mono = c.value(.mono, d.mono)
        self = d
    }
}

/// Pictures for desk items, read once (a clock redraws every second).
enum MediaCache {
    private static let cache = NSCache<NSString, CGImage>()
    static func image(_ url: URL?, maxPixel: Int) -> CGImage? {
        guard let url else { return nil }
        let key = "\(url.path)#\(maxPixel)" as NSString
        if let c = cache.object(forKey: key) { return c }
        guard let img = ImageLoader.cgImage(url, maxPixel: maxPixel) else { return nil }
        cache.setObject(img, forKey: key)
        return img
    }
    static func videoStill(_ url: URL) -> CGImage? {
        let key = "\(url.path)#still" as NSString
        if let c = cache.object(forKey: key) { return c }
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 600, height: 600)
        var result: CGImage?
        let done = DispatchSemaphore(value: 0)
        g.generateCGImageAsynchronously(for: .zero) { image, _, _ in result = image; done.signal() }
        _ = done.wait(timeout: .now() + 2)
        if let result { cache.setObject(result, forKey: key) }
        return result
    }
}

/// One desk item as it looks. `live` plays videos (the engine); the app's Desk shows their first frame.
struct DeskItemView: View {
    var item: DeskItem
    var now: Date
    var nowPlaying: NowPlayingState?
    var artwork: CGImage?
    var live = false
    var playing = true

    private var url: URL { AppGroup.mediaFolder.appendingPathComponent(item.file) }
    private var isWords: Bool { item.kind == .text || item.kind == .clock }
    private var isPicture: Bool { [.picture, .sticker, .video].contains(item.kind) }

    var body: some View {
        styled
            .frame(width: item.width, height: item.height)
            .background(backdrop)
            .clipShape(RoundedRectangle(cornerRadius: clips ? item.corner : 0, style: .continuous))
            .shadow(color: .black.opacity(isPicture && item.pictureFrame == .shadow ? 0.6 : 0), radius: 18, y: 10)
            .opacity(item.opacity)
    }

    private var clips: Bool { item.backdrop != .none || [.picture, .video, .calendar, .nowPlaying].contains(item.kind) }

    @ViewBuilder private var backdrop: some View {
        switch item.backdrop {
        case .none: Color.clear
        case .card: (item.ink == .black ? Color.white : Color.black)
        case .glass: Rectangle().fill(.ultraThinMaterial).environment(\.colorScheme, item.ink == .black ? .light : .dark)
        }
    }

    // MARK: colour

    static let silver = LinearGradient(colors: [Color(white: 0.97), Color(white: 0.62), Color(white: 0.92), Color(white: 0.5)],
                                       startPoint: .top, endPoint: .bottom)
    /// The colour as a plain colour (frames, the label's fill).
    private var inkColor: Color {
        switch item.ink {
        case .white, .silver: return .white
        case .black: return .black
        case .custom: return Color(hex: item.inkHex) ?? .white
        }
    }
    private var inkStyle: AnyShapeStyle { item.ink == .silver ? AnyShapeStyle(Self.silver) : AnyShapeStyle(inkColor) }

    // MARK: frames

    @ViewBuilder private var styled: some View {
        if isWords {
            framedWords
        } else if isPicture {
            framedPicture
        } else {
            content
        }
    }

    private var line: CGFloat { max(1, item.fontSize * 0.028) }

    @ViewBuilder private var framedWords: some View {
        let inset = line / 2 + 1
        switch item.frameStyle {
        case .none:
            content
        case .line:
            content.overlay(Rectangle().strokeBorder(inkStyle, lineWidth: line).padding(inset))
        case .double:
            content.overlay(ZStack {
                Rectangle().strokeBorder(inkStyle, lineWidth: line).padding(inset)
                Rectangle().strokeBorder(inkStyle, lineWidth: line * 0.6).padding(inset + line * 3)
            })
        case .rounded:
            content.overlay(RoundedRectangle(cornerRadius: min(item.width, item.height) * 0.2, style: .continuous)
                .strokeBorder(inkStyle, lineWidth: line).padding(inset))
        case .pill:
            content.overlay(Capsule().strokeBorder(inkStyle, lineWidth: line).padding(inset))
        case .corners:
            content.overlay(CornerMarks(length: min(item.width, item.height) * 0.18).stroke(inkStyle, lineWidth: line).padding(inset + line))
        case .label:
            // a sewn-in label: a solid tag in the colour, the words in the opposite, a line of stitches round it
            content.environment(\.labelInverted, true)
                .background(Rectangle().fill(inkStyle))
                .overlay(Rectangle().strokeBorder(style: StrokeStyle(lineWidth: max(1, line * 0.7), dash: [line * 3, line * 2.2]))
                    .foregroundStyle(inkColor == .black ? Color.white.opacity(0.55) : Color.black.opacity(0.45)).padding(line * 3.2))
        }
    }

    @ViewBuilder private var framedPicture: some View {
        switch item.pictureFrame {
        case .none, .shadow:
            content
        case .border:
            content.overlay(RoundedRectangle(cornerRadius: item.corner, style: .continuous)
                .strokeBorder(Color.white.opacity(0.92), lineWidth: max(2, min(item.width, item.height) * 0.014)))
        case .polaroid:
            let side = min(item.width, item.height) * 0.06
            content
                .clipShape(RoundedRectangle(cornerRadius: 2))
                .padding(EdgeInsets(top: side, leading: side, bottom: side * 3.2, trailing: side))
                .background(Color(white: 0.96))
        }
    }

    // MARK: content

    @Environment(\.labelInverted) private var inverted

    private func words(_ s: String) -> String { item.uppercase ? s.uppercased() : s }
    private var textAlign: TextAlignment { item.align == .leading ? .leading : item.align == .trailing ? .trailing : .center }
    private var frameAlign: Alignment { item.align == .leading ? .leading : item.align == .trailing ? .trailing : .center }
    private var wordsStyle: AnyShapeStyle {
        guard item.frameStyle == .label else { return inkStyle }
        return AnyShapeStyle(inkColor == .black ? Color.white : Color.black)
    }
    private var padding: CGFloat { item.frameStyle == .none ? 8 : max(12, item.fontSize * 0.35) }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .clock:
            VStack(alignment: item.align == .leading ? .leading : item.align == .trailing ? .trailing : .center, spacing: item.fontSize * 0.08) {
                Text(timeText).font(DeskItem.swiftUIFont(item.font, size: item.fontSize, weight: .medium)).monospacedDigit()
                    .tracking(item.tracking * item.fontSize)
                if item.showDate {
                    Text(words(now.formatted(.dateTime.weekday(.wide).day().month(.wide))))
                        .font(DeskItem.swiftUIFont(item.font == .script ? .serif : item.font, size: max(10, item.fontSize * 0.26)))
                        .tracking(max(item.tracking, item.uppercase ? 0.12 : 0) * max(10, item.fontSize * 0.26))
                        .opacity(0.75)
                }
            }
            .foregroundStyle(wordsStyle).lineLimit(1).minimumScaleFactor(0.2)
            .shadow(color: .white.opacity(item.glow ? 0.55 : 0), radius: item.fontSize * 0.18)
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: frameAlign)
        case .text:
            Text(words(item.text)).font(DeskItem.swiftUIFont(item.font, size: item.fontSize))
                .tracking(item.tracking * item.fontSize)
                .foregroundStyle(wordsStyle).multilineTextAlignment(textAlign).minimumScaleFactor(0.1)
                .shadow(color: .white.opacity(item.glow ? 0.55 : 0), radius: item.fontSize * 0.18)
                .padding(padding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: frameAlign)
        case .picture:
            PhotoFill(image: MediaCache.image(url, maxPixel: Int(max(item.width, item.height) * 2))).grayscale(item.mono ? 1 : 0)
        case .sticker:
            if let img = MediaCache.image(url, maxPixel: Int(max(item.width, item.height) * 2)) {
                Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fit).grayscale(item.mono ? 1 : 0)
            } else { Color.white.opacity(0.1) }
        case .video:
            Group {
                if live { VideoLoop(url: url, playing: playing) } else { PhotoFill(image: MediaCache.videoStill(url)) }
            }
            .grayscale(item.mono ? 1 : 0)
        case .calendar:
            LabelCalendarView(date: now, wordmark: item.text, line: "")
                .frame(width: 344, height: 164).modifier(ScaledToFit(size: CGSize(width: 344, height: 164)))
        case .nowPlaying:
            let wide = item.width > item.height * 1.4
            let base = wide ? CGSize(width: 344, height: 164) : CGSize(width: 164, height: 164)
            NowPlayingTileView(state: nowPlaying, artwork: artwork, wide: wide)
                .frame(width: base.width, height: base.height).modifier(ScaledToFit(size: base))
        }
    }

    private var timeText: String { DeskItemView.time(now, hours24: item.hours24, seconds: item.seconds) }

    /// Fixed patterns: a format style takes the hour cycle from the system language, so "24-hour" showed 02 for 14.
    private static let formatters: [String: DateFormatter] = {
        var d: [String: DateFormatter] = [:]
        for pattern in ["HH:mm", "HH:mm:ss", "h:mm a", "h:mm:ss a"] {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = pattern
            d[pattern] = f
        }
        return d
    }()
    static func time(_ date: Date, hours24: Bool, seconds: Bool) -> String {
        let pattern = hours24 ? (seconds ? "HH:mm:ss" : "HH:mm") : (seconds ? "h:mm:ss a" : "h:mm a")
        return formatters[pattern]!.string(from: date)
    }
}

/// Scales a fixed-size design to fill the frame it is given (keeps its proportions, centred).
struct ScaledToFit: ViewModifier {
    var size: CGSize
    func body(content: Content) -> some View {
        GeometryReader { g in
            let k = min(g.size.width / size.width, g.size.height / size.height)
            content.scaleEffect(k).frame(width: g.size.width, height: g.size.height)
        }
    }
}

/// A muted video that loops seamlessly, paused when `playing` is off.
struct VideoLoop: NSViewRepresentable {
    var url: URL
    var playing: Bool

    final class LoopView: NSView {
        let player = AVQueuePlayer()
        var looper: AVPlayerLooper?
        var current: URL?
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            let l = AVPlayerLayer(player: player)
            l.videoGravity = .resizeAspectFill
            layer = l
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
        }
        required init?(coder: NSCoder) { nil }
        func load(_ url: URL) {
            guard url != current else { return }
            current = url
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        }
    }

    func makeNSView(context: Context) -> LoopView { let v = LoopView(); v.load(url); return v }
    func updateNSView(_ v: LoopView, context: Context) {
        v.load(url)
        if playing { v.player.play() } else { v.player.pause() }
    }
}

extension DeskItem {
    static func symbol(_ k: Kind) -> String {
        switch k {
        case .clock: return "clock"
        case .text: return "textformat"
        case .picture: return "photo"
        case .sticker: return "scissors"
        case .video: return "film"
        case .calendar: return "calendar"
        case .nowPlaying: return "music.note"
        }
    }
    /// A sensible first size for each kind.
    static func defaultSize(_ k: Kind) -> CGSize {
        switch k {
        case .clock: return CGSize(width: 380, height: 160)
        case .text: return CGSize(width: 440, height: 110)
        case .picture: return CGSize(width: 240, height: 240)
        case .sticker: return CGSize(width: 260, height: 260)
        case .video: return CGSize(width: 360, height: 220)
        case .calendar, .nowPlaying: return CGSize(width: 344, height: 164)
        }
    }
}

/// Short marks at the four corners, like a viewfinder.
struct CornerMarks: Shape {
    var length: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path(), l = min(length, r.width / 2, r.height / 2)
        p.move(to: CGPoint(x: r.minX, y: r.minY + l)); p.addLine(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + l, y: r.minY))
        p.move(to: CGPoint(x: r.maxX - l, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + l))
        p.move(to: CGPoint(x: r.maxX, y: r.maxY - l)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX - l, y: r.maxY))
        p.move(to: CGPoint(x: r.minX + l, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY - l))
        return p
    }
}

private struct LabelInvertedKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Words drawn on a filled label (their colour is the opposite of the label's).
    var labelInverted: Bool {
        get { self[LabelInvertedKey.self] }
        set { self[LabelInvertedKey.self] = newValue }
    }
}

extension Color {
    /// "#RRGGBB" (or "RRGGBB").
    init?(hex: String) {
        var h = hex.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
    /// "#RRGGBB" of this colour (sRGB).
    var hexString: String {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "#FFFFFF" }
        return String(format: "#%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
    }
}
