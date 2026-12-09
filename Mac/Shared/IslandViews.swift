import SwiftUI

/// The island's state for drawing (the engine drives it; the app renders samples and a scripted run for previews).
struct IslandModel {
    enum Mode { case hidden, idle, compact, peek, expanded }
    /// The open island's pages, in the order the switch shows them.
    enum Page: String, CaseIterable { case music, calendar, shelf, timer, mirror }
    var mode: Mode = .hidden
    var notch: CGSize = CGSize(width: 190, height: 32)
    /// false on screens without a notch: there the hidden island draws nothing instead of a black pill
    var hasNotch: Bool = true
    var nowPlaying: NowPlayingState?
    var artwork: CGImage?
    var now: Date = .now
    /// The track shown before the last change, drawn while the new one swaps in.
    var previous: NowPlayingState?
    var previousArtwork: CGImage?
    /// The last track after the music stopped, so the island can fade it out on its way back into the notch.
    var lingering: NowPlayingState?
    var lingeringArtwork: CGImage?
    /// Bar colours taken from the covers (the current one and the one before, blended during a swap).
    var accent: IslandAccent = .white
    var previousAccent: IslandAccent = .white
    /// The message shown while the mode is .peek (kept afterwards, so it can fade out).
    var peek: IslandPeek?
    var timer: IslandTimer?
    var battery: IslandBattery?
    /// A message for the open island (a player that refused a control), shown in place of the title.
    var notice: IslandPeek?
    /// Another app's live activity (see IslandActivity) and that app's icon.
    var activity: IslandActivity?
    var activityIcon: CGImage?
    // settings that change the drawing
    var idleStyle: IslandSettings.IdleStyle = .dot
    var coverColours = true
    var timerEnabled = true
    var batteryInOpen = true
    /// The pages the open island has (music first, always); the switch in its left wing goes between them.
    var pages: [Page] = [.music, .timer]
    /// Files on the shelf, oldest first, and whether files are being dragged over the island right now.
    var shelf: [IslandShelfFile] = []
    var dropTargeted = false
    var calendar = IslandCalendar()
    /// Previews only: draw the page switch as if the pointer were over it (the live island finds out itself).
    var switchShown = false
    /// A Siri button beside the notch in the open island.
    var siri = false
    var mirror = IslandMirror()

    static func pages(for s: IslandSettings) -> [Page] {
        var p: [Page] = [.music]
        if s.calendar { p.append(.calendar) }
        if s.shelf { p.append(.shelf) }
        if s.timer { p.append(.timer) }
        if s.mirror { p.append(.mirror) }
        return p
    }
    func index(of p: Page) -> Int? { pages.firstIndex(of: p) }

    /// Which mode the island shows. Opened by a click (pinned) or by the pointer when it is out of the notch;
    /// a peek shows for a moment; small while music plays or a timer runs; a dot or a clock when idle, if wanted.
    static func mode(playing: Bool, hovering: Bool, settings: IslandSettings, peeking: Bool = false,
                     timerRunning: Bool = false, pinned: Bool = false, activity: Bool = false, quiet: Bool = false) -> Mode {
        if quiet { return .hidden }                       // a game in front: out of the way completely
        let timerRunning = timerRunning || activity
        let out = playing || timerRunning || settings.showWhenIdle
        if pinned || (hovering && settings.expandOnHover && out) { return .expanded }
        if peeking { return .peek }
        if playing || timerRunning { return .compact }
        if settings.showWhenIdle { return .idle }
        return .hidden
    }

    /// "Artist · Spotify", or just "Spotify" when the player sends no artist (radio, podcasts).
    static func subtitle(_ s: NowPlayingState) -> String {
        [s.artist, s.source].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Same track (the player may resend it with a new position or play state).
    static func sameTrack(_ a: NowPlayingState, _ b: NowPlayingState) -> Bool {
        if let x = a.trackID, let y = b.trackID { return x == y }
        return a.title == b.title && a.artist == b.artist && a.source == b.source
    }

    var compactWidth: CGFloat { notch.width + 2 * (notch.height + IslandLayout.wingExtra) }
    /// Wide enough for the page switch in the left wing, so it grows a little with each page.
    var openWidth: CGFloat {
        let wing = IslandLayout.switchWidth(pages: pages.count)
        return max(IslandLayout.openWidth, notch.width + 170, notch.width + 2 * (IslandLayout.side + wing + 8))
    }

    /// The island's size in each mode, from the notch it grows out of.
    func size(for mode: Mode) -> CGSize {
        switch mode {
        case .hidden:
            return hasNotch ? notch : CGSize(width: (notch.width * 0.5).rounded(), height: (notch.height * 0.8).rounded())
        case .idle:
            return idleStyle == .clock ? CGSize(width: notch.width + 2 * (notch.height + 16), height: notch.height)
                                       : CGSize(width: notch.width + 40, height: notch.height)
        case .compact:
            return CGSize(width: compactWidth, height: notch.height)
        case .peek:
            guard let p = peek, p.hasLine else { return CGSize(width: compactWidth, height: notch.height) }
            return CGSize(width: max(compactWidth, IslandLayout.peekWidth),
                          height: notch.height + (p.subtitle == nil ? IslandLayout.peekLine : IslandLayout.peekLines))
        case .expanded:
            return CGSize(width: openWidth, height: notch.height + IslandLayout.openBody)
        }
    }

    /// Where the island rests in each mode. SwiftUI springs between these poses (IslandMotion picks the spring).
    func pose(for mode: Mode) -> IslandPose {
        let s = size(for: mode)
        var p = IslandPose(width: s.width, height: s.height)
        switch mode {
        // like the iPhone's island: a capsule when small, a card with every corner rounded when open
        case .hidden: p.radius = notch.height * 0.3
        case .idle: p.radius = s.height / 2; p.top = s.height / 2; p.presence = 1; p.idle = 1
        case .compact: p.radius = s.height / 2; p.top = s.height / 2; p.presence = 1; p.compact = 1
        case .peek:
            let k = peek ?? IslandPeek()
            p.radius = k.hasLine ? 26 : s.height / 2; p.top = k.hasLine ? 20 : s.height / 2; p.presence = 1
            p.compact = k.hasWings ? 0 : 1; p.badge = k.hasWings ? 1 : 0; p.line = k.hasLine ? 1 : 0
        case .expanded: p.radius = 34; p.top = 26; p.presence = 1; p.open = 1
        }
        return p
    }
}

/// Sizes and spacing of the island in one place (the view, the engine's hit area and the tests use them).
enum IslandLayout {
    /// compact: each wing beside the notch is the notch height plus this
    static let wingExtra: CGFloat = 24
    static let compactInset: CGFloat = 4        // compact artwork: the notch height minus twice this
    static let peekWidth: CGFloat = 380
    static let peekLine: CGFloat = 34           // under the notch: one line …
    static let peekLines: CGFloat = 50          // … or two
    static let openWidth: CGFloat = 420
    static let side: CGFloat = 22               // left and right margin of the open island
    static let topGap: CGFloat = 6              // from the notch to the artwork row
    static let art: CGFloat = 60
    static let artToProgress: CGFloat = 12
    static let progress: CGFloat = 14
    static let progressToButtons: CGFloat = 8
    static let buttons: CGFloat = 44            // height of the button row
    static let bottom: CGFloat = 22             // black under the buttons
    static let buttonSmall: CGFloat = 23        // previous and next
    static let buttonBig: CGFloat = 32          // play and pause
    static let buttonSpacing: CGFloat = 30
    static let pageButton: CGFloat = 26         // the page switch: one button per page
    static let pageSpacing: CGFloat = 3
    static func switchWidth(pages n: Int) -> CGFloat { n < 2 ? 0 : CGFloat(n) * pageButton + CGFloat(n - 1) * pageSpacing }
    static var openBody: CGFloat { topGap + art + artToProgress + progress + progressToButtons + buttons + bottom }

    /// The rows of the open island, measured from its top edge (the top of the screen).
    struct Rows { var art: ClosedRange<CGFloat>; var progress: ClosedRange<CGFloat>; var buttons: ClosedRange<CGFloat> }
    static func rows(notch: CGSize) -> Rows {
        let a = notch.height + topGap
        let p = a + art + artToProgress
        let b = p + progress + progressToButtons
        return Rows(art: a...(a + art), progress: p...(p + progress), buttons: b...(b + buttons))
    }
}

/// Everything about the island's shape that moves, as one value: SwiftUI animates it with a spring in the engine,
/// and IslandScript samples the same spring for previews.
struct IslandPose: VectorArithmetic, Equatable {
    var width: Double
    var height: Double
    var radius: Double      // bottom corners
    var shoulder: Double    // the small concave corners where the island meets the top edge
    var top: Double         // top corners, rounded like a card (no shoulders then)
    var presence: Double    // 0 tucked into the notch (invisible on screens without one) … 1 out
    var compact: Double     // what's in the wings: the cover and the bars, or a timer
    var open: Double        // 0 small layout … 1 open layout
    var idle: Double        // the dot or the clock shown when nothing plays
    var badge: Double       // a peek's symbols in the wings
    var line: Double        // a peek's line under the notch

    init(width: Double = 0, height: Double = 0, radius: Double = 0, shoulder: Double = 0, top: Double = 0, presence: Double = 0,
         compact: Double = 0, open: Double = 0, idle: Double = 0, badge: Double = 0, line: Double = 0) {
        self.width = width; self.height = height; self.radius = radius; self.shoulder = shoulder; self.top = top; self.presence = presence
        self.compact = compact; self.open = open; self.idle = idle; self.badge = badge; self.line = line
    }

    static var zero: IslandPose { IslandPose() }
    static func + (a: IslandPose, b: IslandPose) -> IslandPose { a.combined(b, +) }
    static func - (a: IslandPose, b: IslandPose) -> IslandPose { a.combined(b, -) }
    mutating func scale(by s: Double) { self = combined(.zero) { x, _ in x * s } }
    var magnitudeSquared: Double {
        [width, height, radius, shoulder, top, presence, compact, open, idle, badge, line].reduce(0) { $0 + $1 * $1 }
    }

    private func combined(_ o: IslandPose, _ f: (Double, Double) -> Double) -> IslandPose {
        IslandPose(width: f(width, o.width), height: f(height, o.height), radius: f(radius, o.radius), shoulder: f(shoulder, o.shoulder),
                   top: f(top, o.top), presence: f(presence, o.presence), compact: f(compact, o.compact), open: f(open, o.open), idle: f(idle, o.idle),
                   badge: f(badge, o.badge), line: f(line, o.line))
    }
}

/// The springs and delays, for the chosen speed. Out of the notch it bounces, opening is lively, closing and going
/// back into the notch are calm. With Reduce Motion nothing bounces.
struct IslandMotion {
    var speed: IslandSettings.Speed = .normal
    var reduceMotion = false
    static let normal = IslandMotion()

    var factor: Double {
        switch speed {
        case .calm: return 1.4
        case .normal: return 1
        case .snappy: return 0.72
        }
    }
    private func s(_ response: Double, _ damping: Double) -> Spring {
        reduceMotion ? Spring(response: response * factor * 0.8, dampingRatio: 1) : Spring(response: response * factor, dampingRatio: damping)
    }

    func spring(from: IslandModel.Mode, to: IslandModel.Mode) -> Spring {
        switch (from, to) {
        case (.hidden, _), (.idle, .compact), (.idle, .peek): return s(0.36, 0.68)
        case (_, .expanded): return s(0.32, 0.76)
        case (_, .hidden): return s(0.28, 0.92)
        case (.expanded, _): return s(0.28, 0.86)
        case (_, .peek), (.peek, _): return s(0.34, 0.74)
        default: return s(0.3, 0.82)
        }
    }
    var playing: Spring { s(0.36, 0.86) }       // bars waking up or settling, play ↔ pause
    var swap: Spring { s(0.4, 0.9) }            // a new track crossfading in
    var page: Spring { s(0.34, 0.88) }          // from page to page in the open island
    var pulseOut: Spring { s(0.16, 0.55) }      // the bump on a new track …
    var pulseBack: Spring { s(0.36, 0.6) }      // … and back
    var bumps: Bool { !reduceMotion }
    var pulseHold: TimeInterval { 0.09 * factor }
    var hoverIn: TimeInterval { 0.04 * factor }     // pointer rests this long before the island opens
    var hoverOut: TimeInterval { 0.15 * factor }    // and is gone this long before it closes
    static let coverWait: TimeInterval = 0.5        // a new track waits this long for its cover, to swap in one go
}

enum IslandMath {
    /// 0 before `from`, 1 after `to`, smooth in between. Clamped, so a spring's overshoot never pushes an opacity
    /// past 1 or below 0.
    static func stage(_ x: Double, _ from: Double, _ to: Double) -> Double {
        let t = min(1, max(0, (x - from) / (to - from)))
        return t * t * (3 - 2 * t)
    }
    static func clamp(_ x: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double { min(hi, max(lo, x)) }
    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat { a + (b - a) * CGFloat(t) }
}

/// Where everything is for one pose, in the coordinates of whatever hosts the island (it hangs from the top centre).
struct IslandFrame {
    let model: IslandModel
    let pose: IslandPose
    let pulse: Double
    let canvas: CGSize
    /// The current page as an index into the model's pages; between two while the switch slides.
    var page: Double = 0

    var width: CGFloat { max(0, pose.width + 14 * pulse) }
    var height: CGFloat { max(0, pose.height + 2.5 * pulse) }
    var cx: CGFloat { canvas.width / 2 }
    var shoulder: CGFloat { max(0, pose.shoulder) }
    var radius: CGFloat { max(0, pose.radius) }
    var top: CGFloat { max(0, pose.top) }
    var shapeRect: CGRect { CGRect(x: cx - width / 2 - shoulder, y: 0, width: width + 2 * shoulder, height: height) }
    var shapeOpacity: Double { model.hasNotch ? 1 : IslandMath.stage(pose.presence, 0, 0.35) }

    /// How far into the open layout the moving parts are. Follows the spring, a little past the ends included.
    var morph: Double { IslandMath.clamp(pose.open, -0.15, 1.15) }
    var openT: Double { IslandMath.clamp(pose.open) }
    /// How much of a page shows: 1 when it is the current one, less as the switch slides away from it.
    func shown(_ p: IslandModel.Page) -> Double {
        guard let i = model.index(of: p) else { return 0 }
        return IslandMath.clamp(1 - abs(page - Double(i)))
    }
    /// -1 … 1: which side of the current page a page sits on, for the slide.
    func side(_ p: IslandModel.Page) -> Double {
        guard let i = model.index(of: p) else { return 0 }
        return IslandMath.clamp(Double(i) - page, -1, 1)
    }
    var musicAway: Double { 1 - shown(.music) }
    /// Cover and bars: on the way out of the notch they fade and grow in during the second half of the move.
    var appear: Double { IslandMath.stage(pose.compact + pose.open, 0.3, 1) }
    var wingsIn: Double { IslandMath.stage(pose.compact, 0.3, 1) }
    var badgeIn: Double { IslandMath.stage(pose.badge, 0.35, 1) }
    var lineIn: Double { IslandMath.stage(pose.line, 0.4, 1) }
    var textIn: Double { IslandMath.stage(pose.open, 0.4, 0.95) }
    var progressIn: Double { IslandMath.stage(pose.open, 0.48, 1) }
    var buttonsIn: Double { IslandMath.stage(pose.open, 0.52, 1) }
    var idleIn: Double { IslandMath.stage(pose.idle, 0.3, 1) }
    var shadow: Double { IslandMath.clamp(max(pose.open, pose.line * 0.6)) }

    private var rows: IslandLayout.Rows { IslandLayout.rows(notch: model.notch) }
    private var openWidth: CGFloat { model.size(for: .expanded).width }
    private var openLeft: CGFloat { cx - openWidth / 2 }
    private var compactArt: CGFloat { model.notch.height - 2 * IslandLayout.compactInset }

    /// The wings beside the notch, at the island's current width.
    var leftWing: CGRect { CGRect(x: cx - width / 2, y: 0, width: max(0, (width - model.notch.width) / 2), height: model.notch.height) }
    var rightWing: CGRect { CGRect(x: cx + model.notch.width / 2, y: 0, width: max(0, (width - model.notch.width) / 2), height: model.notch.height) }

    /// The artwork rides on the island's left edge and grows from the wing into the open layout.
    var artRect: CGRect {
        let s = IslandMath.lerp(compactArt, IslandLayout.art, morph)
        let x = cx - width / 2 + IslandMath.lerp(10, IslandLayout.side, morph)
        let y = IslandMath.lerp((model.notch.height - compactArt) / 2, rows.art.lowerBound, morph)
        return CGRect(x: x, y: y, width: s, height: s)
    }
    var artCorner: CGFloat { IslandMath.lerp(7, 13, morph) }

    /// The bars ride on the right edge: in the wing when small, beside the title when open.
    var barsRect: CGRect {
        let w = IslandMath.lerp(20, 24, morph), h = IslandMath.lerp(14, 18, morph)
        let x = cx + width / 2 - IslandMath.lerp(14, IslandLayout.side, morph) - w
        let y = IslandMath.lerp((model.notch.height - h) / 2, rows.art.lowerBound + (IslandLayout.art - h) / 2, morph)
        return CGRect(x: x, y: y, width: w, height: h)
    }
    /// A running timer in the compact island: its ring where the cover would be (when nothing plays) and the
    /// time left where the bars would be.
    var ringRect: CGRect { CGRect(x: cx - width / 2 + 12, y: (model.notch.height - 20) / 2, width: 20, height: 20) }
    var countdownRect: CGRect { CGRect(x: rightWing.minX, y: 0, width: max(0, rightWing.width - 8), height: model.notch.height) }

    /// A peek's line under the notch.
    var lineRect: CGRect {
        let w = max(model.compactWidth, IslandLayout.peekWidth) - 40
        return CGRect(x: cx - w / 2, y: model.notch.height + 1, width: w, height: IslandLayout.peekLines - 8)
    }

    /// The open layout is laid out at its final width (no reflow while the island grows) and revealed by the shape.
    var titleRect: CGRect {
        let x = openLeft + IslandLayout.side + IslandLayout.art + 14
        return CGRect(x: x, y: rows.art.lowerBound, width: openLeft + openWidth - IslandLayout.side - 22 - 12 - x, height: IslandLayout.art)
    }
    var progressRect: CGRect {
        CGRect(x: openLeft + IslandLayout.side, y: rows.progress.lowerBound, width: openWidth - 2 * IslandLayout.side, height: IslandLayout.progress)
    }
    var buttonsRect: CGRect {
        CGRect(x: openLeft + IslandLayout.side, y: rows.buttons.lowerBound, width: openWidth - 2 * IslandLayout.side, height: IslandLayout.buttons)
    }
    /// The open island's own wings beside the notch: the page switch on the left, the battery on the right.
    var switchRect: CGRect {
        CGRect(x: openLeft + IslandLayout.side - 6, y: 0, width: (openWidth - model.notch.width) / 2 - IslandLayout.side, height: model.notch.height)
    }
    var batteryRect: CGRect {
        let w = (openWidth - model.notch.width) / 2 - IslandLayout.side
        return CGRect(x: cx + model.notch.width / 2 + 6, y: 0, width: w, height: model.notch.height)
    }
    /// The timer page: a header in the artwork row, presets or controls below it.
    var timerHeaderRect: CGRect {
        CGRect(x: openLeft + IslandLayout.side, y: rows.art.lowerBound, width: openWidth - 2 * IslandLayout.side, height: IslandLayout.art)
    }
    /// A page that uses the whole open body, from the artwork row to the bottom of the buttons.
    var pageBodyRect: CGRect {
        CGRect(x: openLeft + IslandLayout.side, y: rows.art.lowerBound, width: openWidth - 2 * IslandLayout.side,
               height: rows.buttons.upperBound - rows.art.lowerBound)
    }
    var timerBodyRect: CGRect {
        CGRect(x: openLeft + IslandLayout.side, y: rows.progress.lowerBound, width: openWidth - 2 * IslandLayout.side,
               height: rows.buttons.upperBound - rows.progress.lowerBound)
    }
    var idleDot: CGRect { CGRect(x: cx + width / 2 - 14 - 5, y: (model.notch.height - 5) / 2, width: 5, height: 5) }
}

/// The island's outline: flush with the top edge, with small concave shoulders that melt into it (like the notch
/// itself) and round bottom corners. The shoulders reach `shoulder` points out on each side of the body.
struct IslandShape: Shape {
    var radius: CGFloat
    var shoulder: CGFloat = 0
    var top: CGFloat = 0
    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(radius, AnimatablePair(shoulder, top)) }
        set { radius = newValue.first; shoulder = newValue.second.first; top = newValue.second.second }
    }

    func path(in r: CGRect) -> Path {
        // no shoulders: a card with continuous ("squircle") corners, the top ones as round as `top`
        if shoulder <= 0.01 {
            let b = max(0, min(radius, r.width / 2, r.height / 2)), t = max(0, min(top, r.width / 2, r.height - b))
            return UnevenRoundedRectangle(topLeadingRadius: t, bottomLeadingRadius: b, bottomTrailingRadius: b,
                                          topTrailingRadius: t, style: .continuous).path(in: r)
        }
        let s = max(0, min(shoulder, r.height / 2, r.width / 4))
        let body = CGRect(x: r.minX + s, y: r.minY, width: max(0, r.width - 2 * s), height: r.height)
        let rr = max(0, min(radius, body.width / 2, body.height - s))
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: body.minX, y: r.minY + s), control: CGPoint(x: body.minX, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: body.minX, y: body.maxY), tangent2End: CGPoint(x: body.maxX, y: body.maxY), radius: rr)
        p.addArc(tangent1End: CGPoint(x: body.maxX, y: body.maxY), tangent2End: CGPoint(x: body.maxX, y: r.minY + s), radius: rr)
        p.addLine(to: CGPoint(x: body.maxX, y: r.minY + s))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: body.maxX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// Draws the island for one moment. Deterministic: the same inputs give the same picture, so the engine animates
/// the inputs (Animated) and previews can render any moment off screen.
struct IslandView: View {
    var model: IslandModel
    var pose: IslandPose
    var playing: Double          // bars and the play button: 0 paused … 1 playing
    var swap: Double             // 0 the track before … 1 the current one
    var pulse: Double            // the short bump on a new track
    var page: Double             // the open island's page, an index into model.pages
    var now: Date
    var onControl: (String) -> Void

    /// The bars' heights from the sound itself (AudioBands), or nil: then they move by themselves.
    var levels: [Double]?

    init(model: IslandModel, pose: IslandPose, playing: Double, swap: Double = 1, pulse: Double = 0, page: Double = 0, now: Date,
         levels: [Double]? = nil, onControl: @escaping (String) -> Void = { _ in }) {
        self.model = model; self.pose = pose; self.playing = playing; self.swap = swap; self.pulse = pulse; self.page = page
        self.now = now; self.levels = levels; self.onControl = onControl
    }

    /// The island settled in the model's mode (previews and screenshots).
    init(model: IslandModel, page: IslandModel.Page = .music, onControl: @escaping (String) -> Void = { _ in }) {
        self.init(model: model, pose: model.pose(for: model.mode), playing: model.nowPlaying?.playing == true ? 1 : 0,
                  page: Double(model.index(of: page) ?? 0), now: model.now, onControl: onControl)
    }

    var body: some View {
        GeometryReader { g in
            let f = IslandFrame(model: model, pose: pose, pulse: pulse, canvas: g.size, page: page)
            ZStack(alignment: .topLeading) {
                IslandShape(radius: f.radius, shoulder: f.shoulder, top: f.top)
                    .fill(Color.black)
                    .frame(width: f.shapeRect.width, height: f.shapeRect.height)
                    .contentShape(IslandShape(radius: f.radius, shoulder: f.shoulder, top: f.top))
                    .onTapGesture { onControl("island:open") }
                    .shadow(color: .black.opacity(0.45 * f.shadow), radius: 18 * f.shadow, y: 8 * f.shadow)
                    .offset(x: f.shapeRect.minX, y: f.shapeRect.minY)
                    .opacity(f.shapeOpacity)
                contents(f)
                    .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                    .mask(alignment: .topLeading) {
                        IslandShape(radius: f.radius, shoulder: f.shoulder, top: f.top)
                            .frame(width: f.shapeRect.width, height: f.shapeRect.height)
                            .offset(x: f.shapeRect.minX, y: f.shapeRect.minY)
                    }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        }
    }

    private var swapT: Double { IslandMath.clamp(swap) }
    private var playT: Double { IslandMath.clamp(playing) }
    private var shown: NowPlayingState? { model.nowPlaying ?? model.lingering }
    private var shownArtwork: CGImage? { model.artwork ?? (model.nowPlaying == nil ? model.lingeringArtwork : nil) }
    private var timer: IslandTimer? { model.timerEnabled ? model.timer : nil }
    /// The previous track's title only crossfades when it really was another track (not just its cover arriving).
    private var previousTitle: NowPlayingState? {
        guard let p = model.previous, let s = shown, !IslandModel.sameTrack(p, s) else { return nil }
        return p
    }

    private func contents(_ f: IslandFrame) -> some View {
        ZStack(alignment: .topLeading) {
            idle(f).allowsHitTesting(false)
            if shown != nil || f.openT > 0.01 { artwork(f) }
            if timer != nil { compactTimer(f).allowsHitTesting(false) }
            if timer == nil, model.activity != nil { compactActivity(f).allowsHitTesting(false) }
            if shown != nil { bars(f).allowsHitTesting(false) }
            badge(f).allowsHitTesting(false)
            line(f).allowsHitTesting(false)
            openWings(f)
            musicPage(f)
            if model.pages.contains(.calendar) { calendarPage(f) }
            if model.pages.contains(.shelf) { shelfPage(f) }
            if model.pages.contains(.timer) { timerPage(f) }
            if model.pages.contains(.mirror) { mirrorPage(f) }
        }
        .foregroundStyle(.white)
    }

    // MARK: small island

    private func idle(_ f: IslandFrame) -> some View {
        ZStack(alignment: .topLeading) {
            if model.idleStyle == .clock {
                Text(now.formatted(.dateTime.weekday(.abbreviated).day()))
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    .frame(width: f.leftWing.width, height: f.leftWing.height)
                    .offset(x: f.leftWing.minX, y: 0)
                Text(now.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute(.twoDigits)))
                    .font(.system(size: 12, weight: .semibold).monospacedDigit()).lineLimit(1)
                    .frame(width: f.rightWing.width, height: f.rightWing.height)
                    .offset(x: f.rightWing.minX, y: 0)
            } else {
                Circle().fill(.white.opacity(0.55))
                    .frame(width: f.idleDot.width, height: f.idleDot.height)
                    .offset(x: f.idleDot.minX, y: f.idleDot.minY)
            }
        }
        .opacity(f.idleIn)
    }

    private func artwork(_ f: IslandFrame) -> some View {
        let r = f.artRect, s = swapT
        return ZStack {
            cover(model.previousArtwork, r.size, f.artCorner).scaleEffect(1 + 0.12 * s).blur(radius: 5 * s).opacity(1 - s)
            cover(shownArtwork, r.size, f.artCorner).scaleEffect(0.82 + 0.18 * s).blur(radius: 5 * (1 - s)).opacity(s)
        }
        .frame(width: r.width, height: r.height)
        .contentShape(Rectangle())
        .onTapGesture { onControl(f.openT > 0.5 ? "open" : "island:open") }
        .scaleEffect(0.55 + 0.45 * f.appear)
        .opacity(f.appear * (1 - f.musicAway * f.openT) * (shown == nil ? f.openT : 1))     // nothing playing: a placeholder, open only
        .offset(x: r.minX, y: r.minY)
        .help(f.openT > 0.5 ? "Open \(shown?.source ?? "the player")" : "")
    }

    private func cover(_ image: CGImage?, _ size: CGSize, _ corner: CGFloat) -> some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: "music.note").font(.system(size: max(6, size.height * 0.42), weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }

    private func bars(_ f: IslandFrame) -> some View {
        let r = f.barsRect
        let colour = model.coverColours ? model.previousAccent.mix(model.accent, swapT).color : .white
        // with a timer running (or an activity with a percentage) the wing shows that instead, so the bars only come
        // in with the open layout
        let busyWing = timer != nil || activityInWing
        let visible = f.appear * (1 - f.musicAway * f.openT) * (busyWing ? f.openT : 1)
        return EqualizerBars(amplitude: playing, time: now, color: colour, levels: levels)
            .frame(width: r.width, height: r.height)
            .scaleEffect(0.6 + 0.4 * f.appear)
            .opacity(visible)
            .offset(x: r.minX, y: r.minY)
    }

    /// An activity takes the right wing when it has a percentage, or when no music is playing.
    private var activityInWing: Bool {
        guard timer == nil, let a = model.activity else { return false }
        return a.progress != nil || shown == nil
    }

    private func compactActivity(_ f: IslandFrame) -> some View {
        let a = model.activity!
        let visible = f.wingsIn * (1 - f.openT)
        return ZStack(alignment: .topLeading) {
            if shown == nil {      // nothing playing: the app's icon where the cover would be
                appIcon(size: f.ringRect.width + 4)
                    .offset(x: f.ringRect.minX - 2, y: f.ringRect.minY - 2)
            }
            if activityInWing {
                HStack(spacing: 5) {
                    if shown != nil { appIcon(size: 14) }
                    activityIndicator(a, size: 13)
                }
                .frame(width: f.countdownRect.width, height: f.countdownRect.height)
                .offset(x: f.countdownRect.minX, y: f.countdownRect.minY)
            }
        }
        .opacity(visible)
    }

    /// A percentage, a spinner while something starts, or a warning sign.
    @ViewBuilder private func activityIndicator(_ a: IslandActivity, size: CGFloat) -> some View {
        if let v = a.value {
            Text(v).font(.system(size: size - 0.5, weight: .semibold).monospacedDigit()).lineLimit(1)
        } else if a.kind == .error {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: size - 1, weight: .semibold))
        } else {
            Spinner(time: now).frame(width: size + 1, height: size + 1)
        }
    }

    private func appIcon(size: CGFloat) -> some View {
        Group {
            if let icon = model.activityIcon {
                Image(decorative: icon, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "app.fill").resizable().aspectRatio(contentMode: .fit).foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(width: size, height: size)
    }

    private func compactTimer(_ f: IslandFrame) -> some View {
        let t = timer ?? IslandTimer(length: 1)
        let visible = f.wingsIn * (1 - f.openT)
        return ZStack(alignment: .topLeading) {
            if shown == nil {
                TimerRing(progress: t.progress(at: now), paused: t.isPaused)
                    .frame(width: f.ringRect.width, height: f.ringRect.height)
                    .offset(x: f.ringRect.minX, y: f.ringRect.minY)
            }
            Text(IslandTimer.clock(t.remaining(at: now)))
                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(t.isPaused ? 0.55 : 1)).lineLimit(1)
                .frame(width: f.countdownRect.width, height: f.countdownRect.height)
                .offset(x: f.countdownRect.minX, y: f.countdownRect.minY)
        }
        .opacity(visible)
    }

    private func badge(_ f: IslandFrame) -> some View {
        let p = model.peek ?? IslandPeek()
        return ZStack(alignment: .topLeading) {
            if p.appIcon {
                appIcon(size: model.notch.height - 12)
                    .frame(width: f.leftWing.width, height: f.leftWing.height)
                    .offset(x: f.leftWing.minX, y: 0)
            } else if let symbol = p.symbol {
                Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
                    .frame(width: f.leftWing.width, height: f.leftWing.height)
                    .offset(x: f.leftWing.minX, y: 0)
            }
            if let label = p.label {
                PeekLabel(text: label, color: p.battery.map { $0.charging || $0.pluggedIn } == true ? BatteryGlyph.green : .white)
                    .id(label)
                    .frame(width: f.leftWing.width, height: f.leftWing.height)
                    .offset(x: f.leftWing.minX, y: 0)
            }
            if let b = p.battery {
                BatteryGlyph(battery: b, height: 13, entrance: true, wasCharging: p.wasCharging)
                    .id("\(b.charging || b.pluggedIn)")         // a new entrance when plugged in or out
                    .frame(width: f.rightWing.width, height: f.rightWing.height)
                    .offset(x: f.rightWing.minX, y: 0)
            } else if let value = p.value {
                Text(value).font(.system(size: 12.5, weight: .semibold).monospacedDigit()).lineLimit(1)
                    .frame(width: f.rightWing.width, height: f.rightWing.height)
                    .offset(x: f.rightWing.minX, y: 0)
            }
        }
        .scaleEffect(0.7 + 0.3 * f.badgeIn)
        .opacity(f.badgeIn)
    }

    private func line(_ f: IslandFrame) -> some View {
        let p = model.peek ?? IslandPeek()
        let r = f.lineRect
        return VStack(spacing: 2) {
            Text(p.title ?? "").font(.system(size: 13, weight: .semibold)).lineLimit(1)
            if let sub = p.subtitle {
                Text(sub).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
        }
        .frame(width: r.width, height: r.height, alignment: .center)
        .opacity(f.lineIn)
        .blur(radius: 4 * (1 - f.lineIn))
        .offset(x: r.minX, y: r.minY + 5 * (1 - f.lineIn))
    }

    // MARK: open island

    /// The open island's wings: the page switch on the left; on the right another app's activity, a running timer
    /// (unless its page is showing) or the battery.
    private func openWings(_ f: IslandFrame) -> some View {
        let current = Int(f.page.rounded())
        let timerShowing = model.index(of: .timer) == current
        return ZStack(alignment: .topLeading) {
            SwitchWing(pages: model.pages, current: current, timer: timer, now: now, shelfFilled: !model.shelf.isEmpty,
                       forceButtons: model.switchShown, onControl: onControl)
                .frame(width: f.switchRect.width, height: f.switchRect.height, alignment: .leading)
                .offset(x: f.switchRect.minX, y: f.switchRect.minY)
            if model.siri, model.activity == nil {
                Button { onControl("siri") } label: {
                    Image(systemName: "waveform").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ChipPressStyle())
                .help("Ask Siri")
                .frame(width: f.batteryRect.width, height: f.batteryRect.height, alignment: .leading)
                .offset(x: f.batteryRect.minX, y: f.batteryRect.minY)
            }
            if let a = model.activity {
                Button { onControl("activity:open") } label: {
                    HStack(spacing: 6) {
                        Text(a.value ?? (a.subtitle.isEmpty ? a.title : a.subtitle))
                            .font(.system(size: 13, weight: .semibold).monospacedDigit()).lineLimit(1)
                        appIcon(size: 19)
                    }
                    .foregroundStyle(.white.opacity(0.85))
                    .contentShape(Rectangle())
                }
                .buttonStyle(ChipPressStyle())
                .help(a.title)
                .frame(width: f.batteryRect.width, height: f.batteryRect.height, alignment: .trailing)
                .offset(x: f.batteryRect.minX, y: f.batteryRect.minY)
            } else if let t = timer, !timerShowing {
                Button { onControl("page:timer") } label: {
                    HStack(spacing: 5) {
                        Text(IslandTimer.clock(t.remaining(at: now))).font(.system(size: 13, weight: .semibold).monospacedDigit())
                        TimerRing(progress: t.progress(at: now), paused: t.isPaused).frame(width: 15, height: 15)
                    }
                    .foregroundStyle(.white.opacity(t.isPaused ? 0.55 : 0.85))
                    .contentShape(Rectangle())
                }
                .buttonStyle(ChipPressStyle())
                .frame(width: f.batteryRect.width, height: f.batteryRect.height, alignment: .trailing)
                .offset(x: f.batteryRect.minX, y: f.batteryRect.minY)
            } else if model.batteryInOpen, let b = model.battery {
                BatteryGlyph(battery: b, height: 15)
                    .opacity(0.9)
                .frame(width: f.batteryRect.width, height: f.batteryRect.height, alignment: .trailing)
                .offset(x: f.batteryRect.minX, y: f.batteryRect.minY)
                .allowsHitTesting(false)
            }
        }
        .opacity(f.textIn)
        .allowsHitTesting(f.buttonsIn > 0.5)
    }

    private func musicPage(_ f: IslandFrame) -> some View {
        let here = f.shown(.music)
        return ZStack(alignment: .topLeading) {
            titles(f).allowsHitTesting(false)
            progress(f)
            buttons(f)
        }
        .opacity(here)
        .offset(x: 16 * f.side(.music))
        .allowsHitTesting(here > 0.5)
    }

    private func titles(_ f: IslandFrame) -> some View {
        let r = f.titleRect
        let s = previousTitle == nil ? 1 : swapT
        return ZStack(alignment: .leading) {
            if let n = model.notice {
                VStack(alignment: .leading, spacing: 3) {
                    Label(n.title ?? "", systemImage: n.symbol ?? "info.circle").font(.system(size: 14, weight: .bold)).lineLimit(1)
                    Text(n.subtitle ?? "").font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                if let p = previousTitle {
                    titleBlock(p).opacity(1 - s).offset(y: -10 * s).blur(radius: 3 * s)
                }
                titleBlock(shown).opacity(s).offset(y: 10 * (1 - s)).blur(radius: 3 * (1 - s))
            }
        }
        .frame(width: r.width, height: r.height, alignment: .leading)
        .opacity(f.textIn)
        .blur(radius: 6 * (1 - f.textIn))
        .offset(x: r.minX, y: r.minY + 6 * (1 - f.textIn))
    }

    private func titleBlock(_ np: NowPlayingState?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(np?.title ?? "Nothing playing").font(.system(size: 16, weight: .semibold)).lineLimit(1)
            Text(np.map { IslandModel.subtitle($0) } ?? "Play something in Spotify or Music")
                .font(.system(size: 14)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func progress(_ f: IslandFrame) -> some View {
        let r = f.progressRect
        return Group {
            if let np = shown, np.duration > 0 {
                ProgressLine(position: np.position(at: now), duration: np.duration,
                             onSeek: model.nowPlaying == nil ? nil : { onControl("seek:\(Int($0))") })
            }
        }
        .frame(width: r.width, height: r.height)
        .opacity(f.progressIn)
        .offset(x: r.minX, y: r.minY + 4 * (1 - f.progressIn))
    }

    private func buttons(_ f: IslandFrame) -> some View {
        let r = f.buttonsRect, p = playT
        return HStack(spacing: IslandLayout.buttonSpacing) {
            IslandButton(diameter: 42, action: { onControl("previous") }) {
                Image(systemName: "backward.fill").font(.system(size: IslandLayout.buttonSmall, weight: .semibold))
            }
            IslandButton(diameter: 50, action: { onControl("playpause") }) {
                PlayPauseSymbol(playing: p, size: IslandLayout.buttonBig)
            }
            IslandButton(diameter: 42, action: { onControl("next") }) {
                Image(systemName: "forward.fill").font(.system(size: IslandLayout.buttonSmall, weight: .semibold))
            }
        }
        .frame(width: r.width, height: r.height)
        .scaleEffect(0.82 + 0.18 * f.buttonsIn)
        .opacity(f.buttonsIn)
        .offset(x: r.minX, y: r.minY + 6 * (1 - f.buttonsIn))
        .allowsHitTesting(f.buttonsIn > 0.5)
    }

    private func timerPage(_ f: IslandFrame) -> some View {
        let here = f.shown(.timer)
        let header = f.timerHeaderRect, lower = f.timerBodyRect
        return ZStack(alignment: .topLeading) {
            Group {
                if let t = timer {
                    HStack(spacing: 14) {
                        TimerRing(progress: t.progress(at: now), paused: t.isPaused).frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(IslandTimer.clock(t.remaining(at: now))).font(.system(size: 30, weight: .bold).monospacedDigit())
                            Text(t.isPaused ? "Paused · \(IslandTimer.lengthText(t.length))" : "of \(IslandTimer.lengthText(t.length))")
                                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                        }
                        Spacer(minLength: 0)
                    }
                } else {
                    HStack(spacing: 14) {
                        Image(systemName: "timer").font(.system(size: 26, weight: .medium)).frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Timer").font(.system(size: 15, weight: .bold))
                            Text("Pick a length; it counts down by the notch.").font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .frame(width: header.width, height: header.height)
            .opacity(f.textIn)
            .offset(x: header.minX, y: header.minY + 6 * (1 - f.textIn))
            .allowsHitTesting(false)
            Group {
                if let t = timer {
                    HStack(spacing: IslandLayout.buttonSpacing) {
                        IslandChip(title: "+1 min") { onControl("timer:add:60") }
                        IslandButton(diameter: 50, action: { onControl("timer:toggle") }) {
                            PlayPauseSymbol(playing: t.isPaused ? 0 : 1, size: IslandLayout.buttonBig - 2)
                        }
                        IslandButton(diameter: 42, action: { onControl("timer:stop") }) {
                            Image(systemName: "stop.fill").font(.system(size: IslandLayout.buttonSmall - 1, weight: .semibold))
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .bottom)
                } else {
                    let presets = IslandTimer.presets
                    VStack(spacing: 8) {
                        ForEach(0..<2, id: \.self) { row in
                            HStack(spacing: 8) {
                                ForEach(presets[(row * 4)..<(row * 4 + 4)], id: \.self) { s in
                                    IslandChip(title: IslandTimer.lengthText(s), wide: true) { onControl("timer:start:\(Int(s))") }
                                }
                            }
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .center)
                }
            }
            .frame(width: lower.width, height: lower.height)
            .scaleEffect(0.9 + 0.1 * f.buttonsIn)
            .opacity(f.buttonsIn)
            .offset(x: lower.minX, y: lower.minY + 6 * (1 - f.buttonsIn))
            .allowsHitTesting(f.buttonsIn > 0.5 && here > 0.5)
        }
        .opacity(here)
        .offset(x: 16 * f.side(.timer))
    }

    // MARK: calendar

    private func calendarPage(_ f: IslandFrame) -> some View {
        let here = f.shown(.calendar), r = f.pageBodyRect
        let c = model.calendar
        return HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text(now.formatted(.dateTime.weekday(.wide)).uppercased()).font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.55))
                Text(now.formatted(.dateTime.day())).font(.system(size: 40, weight: .bold).monospacedDigit())
                Text(now.formatted(.dateTime.month(.wide))).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.6))
            }
            .frame(width: 78, alignment: .leading)
            .lineLimit(1).minimumScaleFactor(0.7)
            Group {
                switch c.access {
                case .allowed:
                    let list = IslandCalendar.upcoming(c.events, now: now)
                    if list.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Nothing else today").font(.system(size: 15, weight: .bold))
                            Text("Your calendars are clear until tomorrow.").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                        }
                        .frame(maxHeight: .infinity)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { _, e in
                                EventRow(event: e, now: now, first: e.id == list.first?.id,
                                         onOpen: { onControl("calendar:open") },
                                         onJoin: e.link == nil ? nil : { onControl("calendar:join:\(e.id)") })
                            }
                        }
                    }
                case .notAsked:
                    calendarAsk(title: "Your next events, right here", line: "Velvane reads the calendars on this Mac. Nothing leaves it.",
                                button: "Allow Calendar Access", action: "calendar:allow")
                case .denied:
                    calendarAsk(title: "Calendar access is off", line: "Turn on Velvane in Privacy & Security › Calendars.",
                                button: "Open Privacy Settings", action: "calendar:settings")
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(width: r.width, height: r.height, alignment: .topLeading)
        .scaleEffect(0.94 + 0.06 * f.buttonsIn)
        .opacity(f.buttonsIn * here)
        .offset(x: r.minX + 16 * f.side(.calendar), y: r.minY + 6 * (1 - f.buttonsIn))
        .allowsHitTesting(f.buttonsIn > 0.5 && here > 0.5)
    }

    private func calendarAsk(title: String, line: String, button: String, action: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .bold)).lineLimit(1)
                Text(line).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).lineLimit(2)
            }
            IslandChip(title: button) { onControl(action) }
        }
        .padding(.top, 6)
    }

    // MARK: mirror

    private func mirrorPage(_ f: IslandFrame) -> some View {
        let here = f.shown(.mirror), r = f.pageBodyRect
        return Group {
            if model.mirror.on, let preview = model.mirror.preview {
                // the camera's whole 16:9 frame, as a call shows it, not cropped to the page's wide strip
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.08))
                    CameraPreview(layer: preview)
                    if !model.mirror.running {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small).environment(\.colorScheme, .dark)
                            Text("Starting camera…").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                        }
                        .transition(.opacity)
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(alignment: .topTrailing) { IslandChip(title: "Turn Off") { onControl("mirror:stop") }.padding(8) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 16) {
                    Image(systemName: "person.crop.square").font(.system(size: 30, weight: .light)).frame(width: 44, height: 44)
                    if model.mirror.access == .denied {
                        calendarAsk(title: "Camera access is off", line: "Turn on Velvane in Privacy & Security › Camera.",
                                    button: "Open Privacy Settings", action: "mirror:settings")
                    } else {
                        calendarAsk(title: "Mirror", line: "A quick look before a call. The camera is on only while this page shows.",
                                    button: "Turn On Camera", action: "mirror:start")
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(width: r.width, height: r.height, alignment: .topLeading)
        .opacity(f.buttonsIn * here)
        .offset(x: r.minX + 16 * f.side(.mirror), y: r.minY + 6 * (1 - f.buttonsIn))
        .allowsHitTesting(f.buttonsIn > 0.5 && here > 0.5)
    }

    // MARK: shelf

    private func shelfPage(_ f: IslandFrame) -> some View {
        let here = f.shown(.shelf), r = f.pageBodyRect
        let actions: CGFloat = 80
        let cols = IslandShelf.columns(width: r.width - actions - 12)
        return Group {
            if model.shelf.isEmpty || model.dropTargeted {
                ShelfDropZone(targeted: model.dropTargeted, count: model.shelf.count)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    shelfGrid(columns: cols)
                    VStack(spacing: 8) {
                        IslandChip(title: "AirDrop", wide: true) { onControl("shelf:airdrop") }
                        IslandChip(title: "Clear", wide: true) { onControl("shelf:clear") }
                    }
                    .frame(width: actions)
                }
            }
        }
        .frame(width: r.width, height: r.height, alignment: .topLeading)
        .scaleEffect(0.94 + 0.06 * f.buttonsIn)
        .opacity(f.buttonsIn * here)
        .offset(x: r.minX + 16 * f.side(.shelf), y: r.minY + 6 * (1 - f.buttonsIn))
        .allowsHitTesting(f.buttonsIn > 0.5 && here > 0.5)
    }

    /// Two rows of files, newest first; what doesn't fit is counted on the last tile.
    private func shelfGrid(columns: Int) -> some View {
        let files = Array(model.shelf.enumerated().reversed())
        let room = columns * 2
        let shown = files.count > room ? Array(files.prefix(room - 1)) : files
        let more = files.count - shown.count
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(Array(shown.dropFirst(row * columns).prefix(columns)), id: \.element.id) { i, file in
                        ShelfTile(file: file, onOpen: { onControl("shelf:open:\(i)") }, onRemove: { onControl("shelf:remove:\(i)") })
                    }
                    if row == 1 && more > 0 {
                        Text("+\(more)").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                            .frame(width: 64, height: 62)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func clock(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
}

/// One event in the calendar page: the calendar's colour, the title, when, and a Join button for video calls.
struct EventRow: View {
    var event: IslandEvent
    var now: Date
    var first: Bool
    var onOpen: () -> Void
    var onJoin: (() -> Void)?
    @State private var hover = false

    var body: some View {
        HStack(spacing: 9) {
            Capsule().fill(Color(red: event.colour[safe: 0] ?? 1, green: event.colour[safe: 1] ?? 1, blue: event.colour[safe: 2] ?? 1))
                .frame(width: 3.5, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(first ? "\(IslandCalendar.span(event, now: now)) · \(IslandCalendar.relative(event, now: now))" : IslandCalendar.span(event, now: now))
                    .font(.system(size: 11).monospacedDigit()).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let onJoin { IslandChip(title: "Join", action: onJoin) }
        }
        .padding(.horizontal, 6).frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(hover ? 0.08 : 0)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(perform: onOpen)
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// One file on the shelf: drag it out to put it somewhere, click it to open it, the cross takes it off the shelf.
struct ShelfTile: View {
    var file: IslandShelfFile
    var onOpen: () -> Void
    var onRemove: () -> Void
    @State private var hover = false

    var body: some View {
        VStack(spacing: 4) {
            Group {
                if let icon = file.icon {
                    Image(decorative: icon, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "doc").font(.system(size: 26))
                }
            }
            .frame(width: 40, height: 40)
            Text(file.name).font(.system(size: 9.5, weight: .medium)).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(.white.opacity(0.8))
        }
        .frame(width: 64, height: 62)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(hover ? 0.1 : 0)))
        .overlay(alignment: .topTrailing) {
            if hover {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 13)).symbolRenderingMode(.palette)
                        .foregroundStyle(.black, .white.opacity(0.85))
                }
                .buttonStyle(.plain).offset(x: 3, y: -3)
                .help("Take off the shelf")
            }
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(perform: onOpen)
        .onDrag { NSItemProvider(contentsOf: file.url) ?? NSItemProvider() }
        .help(file.name)
    }
}

/// The empty shelf, and the whole shelf while files are dragged over the island.
struct ShelfDropZone: View {
    var targeted: Bool
    var count: Int
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: targeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down").font(.system(size: 26, weight: .medium))
            VStack(alignment: .leading, spacing: 3) {
                Text(targeted ? "Let go to keep them here" : "Drop files on the notch").font(.system(size: 15, weight: .bold))
                Text(targeted ? (count > 0 ? "They join the \(count) already on the shelf." : "Drag them out again wherever you need them.")
                              : "They wait here until you drag them out or send them with AirDrop.")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(.white.opacity(targeted ? 0.75 : 0.25), style: StrokeStyle(lineWidth: targeted ? 2 : 1.5, dash: [6, 5])))
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(targeted ? 0.08 : 0)))
    }
}

/// Play and pause trading places with a spring: one shrinks away, then the other grows in.
struct PlayPauseSymbol: View {
    var playing: Double
    var size: CGFloat
    var body: some View {
        let p = IslandMath.clamp(playing)
        let toPause = IslandMath.stage(p, 0.5, 1), toPlay = IslandMath.stage(1 - p, 0.5, 1)
        ZStack {
            Image(systemName: "play.fill").font(.system(size: size, weight: .semibold)).scaleEffect(0.4 + 0.6 * toPlay).opacity(toPlay)
            Image(systemName: "pause.fill").font(.system(size: size, weight: .semibold)).scaleEffect(0.4 + 0.6 * toPause).opacity(toPause)
        }
    }
}

/// A small arc going round (something is starting). Turns with `time`, so renders are reproducible.
struct Spinner: View {
    var time: Date
    var body: some View {
        let angle = time.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360
        GeometryReader { g in
            Circle().trim(from: 0.08, to: 0.72)
                .stroke(.white, style: StrokeStyle(lineWidth: max(1.5, g.size.width * 0.14), lineCap: .round))
                .rotationEffect(.degrees(angle))
        }
    }
}

/// A timer's ring: fills as time passes, dimmer while paused.
struct TimerRing: View {
    var progress: Double
    var paused: Bool
    var body: some View {
        GeometryReader { g in
            let w = max(2, g.size.width * 0.13)
            ZStack {
                Circle().stroke(.white.opacity(0.22), lineWidth: w)
                Circle().trim(from: 0, to: max(0.001, 1 - progress)).stroke(.white.opacity(paused ? 0.5 : 1), style: StrokeStyle(lineWidth: w, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .padding(w / 2)
        }
    }
}

/// A round control: a soft highlight under the pointer, a dip when pressed.
struct IslandButton<Label: View>: View {
    var diameter: CGFloat
    var action: () -> Void
    @ViewBuilder var label: () -> Label
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            label().frame(width: diameter + 8, height: IslandLayout.buttons).contentShape(Rectangle())
        }
        .buttonStyle(IslandPressStyle(hover: hover, diameter: diameter))
        .onHover { hover = $0 }
    }
}

struct IslandPressStyle: ButtonStyle {
    var hover: Bool
    var diameter: CGFloat
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Circle().fill(.white.opacity(configuration.isPressed ? 0.22 : hover ? 0.12 : 0)).frame(width: diameter, height: diameter))
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.15), value: hover)
    }
}

/// A capsule button (timer lengths, "+1 min").
struct IslandChip: View {
    var title: String
    var wide = false
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                .frame(maxWidth: wide ? .infinity : nil)
                .padding(.horizontal, wide ? 0 : 14).frame(height: 29)
                .background(Capsule().fill(.white.opacity(hover ? 0.2 : 0.11)))
                .contentShape(Capsule())
        }
        .buttonStyle(ChipPressStyle())
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
    }
}

struct ChipPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// A small switch in the open island's wing: a symbol or a short text, bright when selected.
struct WingButton: View {
    var symbol: String? = nil
    var text: String? = nil
    var selected: Bool
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Group {
                if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)) }
                else { Text(text ?? "").font(.system(size: 11, weight: .semibold).monospacedDigit()).lineLimit(1) }
            }
            .padding(.horizontal, 7).frame(minWidth: 26, minHeight: 22)
            .background(Capsule().fill(.white.opacity(selected ? 0.18 : hover ? 0.1 : 0)))
            .foregroundStyle(.white.opacity(selected || hover ? 1 : 0.5))
            .contentShape(Capsule())
        }
        .buttonStyle(ChipPressStyle())
        .onHover { hover = $0 }
    }
}

/// Whether the island is the live one in the engine (animations play) or a still for previews and sheets.
private struct IslandLiveKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var islandLive: Bool {
        get { self[IslandLiveKey.self] }
        set { self[IslandLiveKey.self] = newValue }
    }
}

/// A peek's word in the left wing: slides and fades in a moment after the wings open.
struct PeekLabel: View {
    var text: String
    var color: Color
    @Environment(\.islandLive) private var live
    @State private var shown = false
    var body: some View {
        let on = shown || !live
        Text(text).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(color)
            .opacity(on ? 1 : 0)
            .offset(x: on ? 0 : -8)
            .blur(radius: on ? 0 : 3)
            .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.85).delay(0.12)) { shown = true } }
    }
}

/// The battery as the macOS 26 menu bar draws it: a solid battery the level fills, the number knocked out inside in
/// the system font (dark over the fill, light over the rest), green with a bolt before the number while charging,
/// yellow in Low Power Mode, red at 20 % and below.
struct BatteryGlyph: View {
    var battery: IslandBattery
    var height: CGFloat = 15
    /// Plays its entrance when it appears (a peek): plugged in, the green fills up from empty, the bolt pops in and
    /// the battery glows for a moment; unplugged, the green drains into the battery's own colour.
    var entrance = false
    var wasCharging = false
    static let green = Color(red: 0.2, green: 0.84, blue: 0.4)

    @Environment(\.islandLive) private var live
    @State private var filled: CGFloat?        // the level shown during the entrance
    @State private var greenLeft: Double = 0   // unplugged: how much of the old green is still there
    @State private var glow: Double = 0
    @State private var boltIn = true

    private var fill: Color {
        if battery.charging || battery.pluggedIn { return Self.green }
        if battery.lowPower { return Color(red: 1, green: 0.8, blue: 0.04) }
        if battery.percent <= 20 { return Color(red: 1, green: 0.27, blue: 0.23) }
        return .white
    }

    var body: some View {
        let charging = battery.charging || battery.pluggedIn
        let h = (height * 0.93).rounded()
        let w = (h * 2.15).rounded() + (charging ? 4 : 0)      // room for the bolt beside the number
        let target = CGFloat(min(100, max(0, battery.percent))) / 100
        let level = filled ?? target
        let number = HStack(spacing: 1.5) {
            if charging {
                Image(systemName: "bolt.fill").font(.system(size: h * 0.56, weight: .black))
                    .scaleEffect(boltIn ? 1 : 0.2).opacity(boltIn ? 1 : 0)
            }
            Text("\(battery.percent)").font(.system(size: h * 0.75, weight: .semibold)).monospacedDigit()
        }
        HStack(spacing: 1.2) {
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.28))
                Rectangle().fill(fill).frame(width: w * level)
                Rectangle().fill(Self.green).frame(width: w * level).opacity(greenLeft)
                number.foregroundStyle(.white).frame(width: w, height: h)
                number.foregroundStyle(.black).frame(width: w, height: h)
                    .mask(alignment: .leading) { Rectangle().frame(width: w * level) }
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: h * 0.32, style: .continuous))
            .shadow(color: Self.green.opacity(0.75 * glow), radius: 6 * glow)
            UnevenRoundedRectangle(bottomTrailingRadius: 1.3, topTrailingRadius: 1.3)
                .fill(level >= 0.995 ? fill : Color.white.opacity(0.35))
                .frame(width: 1.8, height: h * 0.36)
        }
        .fixedSize()
        // in the open island, a change (plugged in, a new level) glides instead of jumping
        .animation(entrance ? nil : .spring(response: 0.55, dampingFraction: 0.85), value: battery)
        .onAppear {
            guard entrance, live else { return }
            if charging {
                filled = 0; boltIn = false
                withAnimation(.spring(response: 1.1, dampingFraction: 0.9).delay(0.2)) { filled = target }
                withAnimation(.spring(response: 0.4, dampingFraction: 0.55).delay(0.55)) { boltIn = true }
                withAnimation(.easeOut(duration: 0.35).delay(0.5)) { glow = 1 }
                withAnimation(.easeInOut(duration: 1.2).delay(1.1)) { glow = 0 }
            } else if wasCharging {
                greenLeft = 1
                withAnimation(.easeInOut(duration: 0.9).delay(0.25)) { greenLeft = 0 }
            }
        }
        .help(charging ? "\(battery.percent)%, charging" : "\(battery.percent)%")
    }
}

/// The open island's top-left corner: the time; with the pointer over it, the page buttons come in one after the
/// other with a little spring, and the time steps aside.
struct SwitchWing: View {
    var pages: [IslandModel.Page]
    var current: Int
    var timer: IslandTimer?
    var now: Date
    var shelfFilled: Bool
    var forceButtons = false
    var onControl: (String) -> Void
    @State private var hover = false
    @State private var leave: DispatchWorkItem?

    private var buttons: Bool { (hover || forceButtons) && pages.count > 1 }

    var body: some View {
        ZStack(alignment: .leading) {
            Text(now.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                .foregroundStyle(.white.opacity(0.9))
                .padding(.leading, 6)
                .opacity(buttons ? 0 : 1)
                .scaleEffect(buttons ? 0.85 : 1, anchor: .leading)
                .blur(radius: buttons ? 4 : 0)
                .offset(x: buttons ? -8 : 0)
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: buttons)
            HStack(spacing: IslandLayout.pageSpacing) {
                ForEach(Array(pages.enumerated()), id: \.element) { i, p in
                    PageButton(page: p, selected: i == current, timer: p == .timer ? timer : nil, now: now,
                               action: { onControl("page:\(p.rawValue)") }, filled: p == .shelf && shelfFilled)
                        .opacity(buttons ? 1 : 0)
                        .scaleEffect(buttons ? 1 : 0.5)
                        .offset(x: buttons ? 0 : -10)
                        .animation(.spring(response: 0.38, dampingFraction: 0.7)
                            .delay(buttons ? 0.035 * Double(i) : 0.02 * Double(pages.count - 1 - i)), value: buttons)
                }
            }
            .allowsHitTesting(buttons)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { inside in
            // leaving waits a moment, so moving between the buttons never makes them blink
            leave?.cancel(); leave = nil
            if inside { hover = true; return }
            let w = DispatchWorkItem { hover = false }
            leave = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
        }
    }
}

/// One page in the open island's switch: the page's symbol, or a running timer's ring.
struct PageButton: View {
    var page: IslandModel.Page
    var selected: Bool
    var timer: IslandTimer?
    var now: Date
    var action: () -> Void
    @State private var hover = false

    var filled = false              // the shelf with files on it

    static func symbol(_ p: IslandModel.Page, filled: Bool = false) -> String {
        switch p {
        case .music: return "music.note"
        case .calendar: return "calendar"
        case .shelf: return filled ? "tray.full" : "tray"
        case .timer: return "timer"
        case .mirror: return "person.crop.square"
        }
    }
    static func name(_ p: IslandModel.Page) -> String {
        switch p {
        case .music: return "Music"
        case .calendar: return "Calendar"
        case .shelf: return "Shelf"
        case .timer: return "Timer"
        case .mirror: return "Mirror"
        }
    }

    var body: some View {
        Button(action: action) {
            Group {
                if let t = timer {
                    TimerRing(progress: t.progress(at: now), paused: t.isPaused).frame(width: 15, height: 15)
                } else {
                    Image(systemName: Self.symbol(page, filled: filled)).font(.system(size: 14, weight: .semibold))
                }
            }
            .frame(width: IslandLayout.pageButton, height: IslandLayout.pageButton)
            .background(Circle().fill(.white.opacity(selected ? 0.14 : hover ? 0.1 : 0)))
            .foregroundStyle(.white.opacity(selected || hover ? 0.9 : 0.35))
            .contentShape(Circle())
        }
        .buttonStyle(ChipPressStyle())
        .onHover { hover = $0 }
        .help(Self.name(page))
    }
}

/// The track's progress; drag or click along it to jump.
struct ProgressLine: View {
    var position: Double
    var duration: Double
    var onSeek: ((Double) -> Void)? = nil
    @State private var scrub: Double?
    @State private var hover = false

    var body: some View {
        let f = scrub ?? (duration > 0 ? position / duration : 0)
        HStack(spacing: 8) {
            Text(IslandView.clock(f * duration)).font(.system(size: 11, weight: .medium)).monospacedDigit().opacity(0.55)
                .frame(minWidth: 30, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22))
                    Capsule().fill(.white).frame(width: max(4, g.size.width * min(1, max(0, f))))
                }
                .frame(height: (hover || scrub != nil) && onSeek != nil ? 8 : 5)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in scrub = min(1, max(0, v.location.x / max(1, g.size.width))) }
                    .onEnded { v in
                        let x = min(1, max(0, v.location.x / max(1, g.size.width)))
                        scrub = nil
                        onSeek?(x * duration)
                    }, including: onSeek == nil ? .none : .all)
                .onHover { hover = $0 }
                .animation(.easeOut(duration: 0.15), value: hover)
            }
            Text("−" + IslandView.clock(max(0, duration - f * duration))).font(.system(size: 11, weight: .medium)).monospacedDigit().opacity(0.55)
                .frame(minWidth: 34, alignment: .trailing)
        }
    }
}

/// Four bars that sway while music plays and settle into dots when it pauses. Deterministic in `time`, so
/// renders are reproducible; `amplitude` is animated by the engine.
struct EqualizerBars: View {
    var amplitude: Double
    var time: Date
    var color: Color = .white
    /// Heights from the music (0…1 per bar); nil moves them by themselves.
    var levels: [Double]? = nil

    var body: some View {
        Canvas { ctx, size in
            let n = 4
            let gap = size.width * 0.14
            let w = (size.width - gap * CGFloat(n - 1)) / CGFloat(n)
            let t = time.timeIntervalSinceReferenceDate
            let a = IslandMath.clamp(amplitude, 0, 1.2)
            for i in 0..<n {
                let level = levels.map { $0[safe: i] ?? 0 } ?? Self.level(i, t)
                let h = max(w, size.height * CGFloat(0.22 + 0.78 * level * a))
                let r = CGRect(x: CGFloat(i) * (w + gap), y: (size.height - h) / 2, width: w, height: min(size.height, h))
                ctx.fill(Path(roundedRect: r, cornerRadius: w / 2), with: .color(color))
            }
        }
    }

    /// Smooth motion per bar that never looks like a loop: two sines at unrelated speeds, 0…1.
    static func level(_ i: Int, _ t: Double) -> Double {
        let d = Double(i)
        let a = sin(t * (5.1 + 1.3 * d) + d * 1.7)
        let b = sin(t * (8.3 + 0.9 * d) + d * 0.6)
        return 0.5 + 0.5 * (0.62 * a + 0.38 * b)
    }
}

/// The bars' colour: the cover's most colourful part, made light enough to read on black. Grey covers give white.
struct IslandAccent: Equatable {
    var r: Double, g: Double, b: Double
    static let white = IslandAccent(r: 1, g: 1, b: 1)
    var color: Color { Color(red: r, green: g, blue: b) }
    func mix(_ o: IslandAccent, _ t: Double) -> IslandAccent {
        IslandAccent(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t)
    }

    static func from(_ image: CGImage?) -> IslandAccent {
        guard let image else { return .white }
        let n = 12
        var px = [UInt8](repeating: 0, count: n * n * 4)
        let drawn: Bool = px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drawn else { return .white }
        var sr = 0.0, sg = 0.0, sb = 0.0, sw = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            let r = Double(px[i]) / 255, g = Double(px[i + 1]) / 255, b = Double(px[i + 2]) / 255
            let mx = max(r, g, b), mn = min(r, g, b)
            let sat = mx > 0 ? (mx - mn) / mx : 0
            let w = sat * sat * (0.2 + mx)
            sr += r * w; sg += g * w; sb += b * w; sw += w
        }
        guard sw / Double(n * n) > 0.01 else { return .white }
        let (h, s0, v0) = hsv(sr / sw, sg / sw, sb / sw)
        guard s0 > 0.18 else { return .white }
        let (r, g, b) = rgb(h, min(0.72, max(0.38, s0)), max(0.93, v0))
        return IslandAccent(r: r, g: g, b: b)
    }

    private static func hsv(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h /= 6; if h < 0 { h += 1 }
        }
        return (h, mx > 0 ? d / mx : 0, mx)
    }

    private static func rgb(_ h: Double, _ s: Double, _ v: Double) -> (Double, Double, Double) {
        let i = Int(h * 6) % 6, f = h * 6 - Double(Int(h * 6))
        let p = v * (1 - s), q = v * (1 - f * s), t = v * (1 - (1 - f) * s)
        switch i {
        case 0: return (v, t, p)
        case 1: return (q, v, p)
        case 2: return (p, v, t)
        case 3: return (p, q, v)
        case 4: return (t, p, v)
        default: return (v, p, q)
        }
    }
}

/// Hands `content` a value that SwiftUI animates on its own, so a chain of these can run a different spring for
/// each value (the island's shape, its bars, a track swap, the bump, the page).
struct Animated<Value: VectorArithmetic, Content: View>: View, Animatable {
    var value: Value
    var content: (Value) -> Content
    init(_ value: Value, @ViewBuilder content: @escaping (Value) -> Content) { self.value = value; self.content = content }
    var animatableData: Value { get { value } set { value = newValue } }
    var body: some View { content(value) }
}
