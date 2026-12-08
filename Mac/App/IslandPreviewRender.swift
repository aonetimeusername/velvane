import UniformTypeIdentifiers
import AVFoundation
import AppKit
import SwiftUI

/// Off-screen pictures of the island, nothing appears on screen:
/// - `Velvane --island-preview <video.mp4> [sheet.png]`: the scripted run (IslandScript) at 60 fps over a slice of a
///   wallpaper, with a pointer showing what sets off each move, plus a contact sheet of its key moments;
/// - `Velvane --island-states <sheet.png>`: every state side by side (music, peeks, timer, battery, idle, pages).
@MainActor
enum IslandPreviewRender {
    static let size = CGSize(width: 640, height: 260)
    static let notch = CGSize(width: 200, height: 34)
    static let fps = 60
    /// moments worth looking at, for the contact sheet
    static let keyMoments: [Double] = [0.3, 0.62, 0.8, 1.2, 1.84, 2.1, 2.8, 3.42, 3.6, 4.4, 5.08, 5.2,
                                       5.4, 6.0, 6.75, 7.2, 7.5, 7.7, 8.5, 10.1, 10.4, 10.9, 11.1, 11.5]

    static func run(video: URL, sheet: URL?) -> Bool {
        NSApplication.shared.setActivationPolicy(.prohibited)      // no Dock icon while it renders
        let script = IslandScript.demo(notch: notch)
        let backdrop = Self.backdrop()
        if let sheet {
            let frames = keyMoments.map { (String(format: "%.2f s", $0), script.frame(at: $0)) }
            guard writeSheet(frames, backdrop, to: sheet) else { print("contact sheet failed"); return false }
        }
        let ok = writeVideo(script, backdrop, to: video)
        print(ok ? "island preview: \(video.path)" + (sheet.map { ", sheet: \($0.path)" } ?? "") : "island preview failed")
        return ok
    }

    static func runStates(sheet: URL) -> Bool {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let ok = writeSheet(states(), backdrop(), to: sheet)
        print(ok ? "island states: \(sheet.path)" : "island states failed")
        return ok
    }

    static func backdrop() -> CGImage? { Catalog.file("aurora.jpg").flatMap { ImageLoader.cgImage($0, maxPixel: 1600) } }

    /// Every state, settled, with the demo's tracks.
    static func states() -> [(String, IslandScript.Frame)] {
        let script = IslandScript.demo(notch: notch)
        let now = IslandScript.base.addingTimeInterval(30)
        var base = IslandModel(notch: notch)
        base.now = now
        base.battery = IslandBattery(percent: 82, pluggedIn: false, charging: false)

        var music = base
        var np = script.tracks[1].state; np.position = 74; np.updated = now
        music.nowPlaying = np; music.artwork = script.tracks[1].artwork; music.accent = script.tracks[1].accent
        music.previousAccent = music.accent
        let timer = IslandTimer.start(25 * 60, at: now.addingTimeInterval(-7 * 60 - 12))
        func frame(_ m: IslandModel, _ mode: IslandModel.Mode, page: IslandModel.Page = .music, playing: Double = 1) -> IslandScript.Frame {
            var m = m; m.mode = mode
            return IslandScript.Frame(model: m, pose: m.pose(for: mode), playing: playing, swap: 1, pulse: 0, page: Double(m.index(of: page) ?? 0),
                                      now: m.now, pointer: nil, click: 0)
        }
        var peekTrack = music; peekTrack.peek = .track(np)
        var withTimer = music; withTimer.timer = timer
        var timerOnly = base; timerOnly.timer = timer
        var charging = music; charging.peek = .charging(64); charging.battery = IslandBattery(percent: 64, pluggedIn: true, charging: true)
        var low = base; low.peek = .lowBattery(19); low.battery = IslandBattery(percent: 19, pluggedIn: false, charging: false)
        var lowPowerOpen = music; lowPowerOpen.battery = IslandBattery(percent: 46, pluggedIn: false, charging: false, lowPower: true)
        var chargingOpen = music; chargingOpen.battery = IslandBattery(percent: 64, pluggedIn: true, charging: true)
        var done = base; done.peek = .timerDone(25 * 60)
        var dot = base; dot.idleStyle = .dot
        var clock = base; clock.idleStyle = .clock
        var paused = music; paused.nowPlaying?.playing = false
        var running = withTimer; running.timer = timer
        var nothing = base
        nothing.nowPlaying = nil
        let appIcon: CGImage? = {      // any app's icon will do for the picture; Finder is on every Mac
            var r = CGRect(x: 0, y: 0, width: 64, height: 64)
            return NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app").cgImage(forProposedRect: &r, context: nil, hints: nil)
        }()
        func activity(_ kind: IslandActivity.Kind, _ title: String, _ subtitle: String, _ progress: Double?) -> IslandActivity {
            IslandActivity(id: "demo", app: "demo.app", kind: kind, title: title, subtitle: subtitle, progress: progress, quiet: false, updated: now)
        }
        var download = base; download.activity = activity(.download, "Starfall", "Downloading", 0.42); download.activityIcon = appIcon
        var musicDownload = music; musicDownload.activity = download.activity; musicDownload.activityIcon = appIcon
        var launching = base; launching.activity = activity(.launch, "Starfall", "Starting", nil); launching.activityIcon = appIcon
        var launchPeek = launching; launchPeek.peek = .activity(activity(.launch, "Starfall", "Running", nil))
        var errorPeek = base; errorPeek.peek = .activity(activity(.error, "Starfall closed unexpectedly", "A report was sent", nil))
        var openDownload = music; openDownload.activity = download.activity; openDownload.activityIcon = appIcon
        // made-up files with the icons macOS gives such files; nothing from this Mac's shelf
        func typeIcon(_ t: UTType) -> CGImage? {
            var r = CGRect(x: 0, y: 0, width: 96, height: 96)
            return NSWorkspace.shared.icon(for: t).cgImage(forProposedRect: &r, context: nil, hints: nil)
        }
        let samples: [IslandShelfFile] = [
            IslandShelfFile(url: URL(fileURLWithPath: "/Sample/Brief.pdf"), icon: typeIcon(.pdf)),
            IslandShelfFile(url: URL(fileURLWithPath: "/Sample/Moodboard.png"), icon: script.tracks[0].artwork),
            IslandShelfFile(url: URL(fileURLWithPath: "/Sample/Trip photos.zip"), icon: typeIcon(.zip)),
            IslandShelfFile(url: URL(fileURLWithPath: "/Sample/Cover final.jpg"), icon: script.tracks[2].artwork),
            IslandShelfFile(url: URL(fileURLWithPath: "/Sample/Notes.txt"), icon: typeIcon(.plainText)),
            IslandShelfFile(url: URL(fileURLWithPath: "/Sample/Invoice March.pdf"), icon: typeIcon(.pdf)),
        ]
        var shelfPages = music; shelfPages.pages = [.music, .shelf, .timer]
        var shelfFull = shelfPages; shelfFull.shelf = samples
        var hoverSwitch = shelfFull; hoverSwitch.switchShown = true
        var shelfDrop = shelfFull; shelfDrop.dropTargeted = true
        // made-up events around the sample time
        var day = base; day.pages = [.music, .calendar, .shelf, .timer]
        day.calendar = IslandCalendar(access: .allowed, events: [
            IslandEvent(id: "a", title: "Design review", start: now.addingTimeInterval(12 * 60), end: now.addingTimeInterval(42 * 60),
                        colour: [0.35, 0.6, 1], link: URL(string: "https://meet.google.com/abc-defg-hij")),
            IslandEvent(id: "b", title: "Weekly sync", start: now.addingTimeInterval(2 * 3600), end: now.addingTimeInterval(2.5 * 3600), colour: [1, 0.6, 0.2]),
            IslandEvent(id: "c", title: "Gym", start: now.addingTimeInterval(5 * 3600), end: now.addingTimeInterval(6 * 3600), colour: [0.4, 0.85, 0.45]),
        ])
        var dayAsk = day; dayAsk.calendar = IslandCalendar()
        var mirrorPage = base; mirrorPage.pages = [.music, .calendar, .shelf, .timer, .mirror]
        var meetingPeek = music; meetingPeek.peek = .meeting(day.calendar.events[0], now: now.addingTimeInterval(7 * 60))
        return [("Playing", frame(music, .compact)), ("New track", frame(peekTrack, .peek)),
                ("Music and a timer", frame(withTimer, .compact)), ("Timer", frame(timerOnly, .compact)),
                ("Plugged in", frame(charging, .peek)), ("Low battery", frame(low, .peek)),
                ("Time's up", frame(done, .peek)), ("Idle: dot", frame(dot, .idle)),
                ("Idle: date and time", frame(clock, .idle)), ("Open: music", frame(music, .expanded)),
                ("Open: paused", frame(paused, .expanded, playing: 0)), ("Open: timer", frame(nothing, .expanded, page: .timer)),
                ("Open: timer running", frame(running, .expanded, page: .timer)), ("Open: nothing playing", frame(nothing, .expanded, playing: 0)),
                ("Activity: download", frame(download, .compact)), ("Activity with music", frame(musicDownload, .compact)),
                ("Activity: starting", frame(launching, .compact)), ("Activity alert", frame(launchPeek, .peek)),
                ("Activity error", frame(errorPeek, .peek)), ("Open: activity at top right", frame(openDownload, .expanded)),
                ("Open: shelf", frame(shelfFull, .expanded, page: .shelf)), ("Open: empty shelf", frame(shelfPages, .expanded, page: .shelf)),
                ("Files over the island", frame(shelfDrop, .expanded, page: .shelf)),
                ("Open: calendar", frame(day, .expanded, page: .calendar)), ("Open: calendar, not allowed yet", frame(dayAsk, .expanded, page: .calendar)),
                ("Event in 5 min", frame(meetingPeek, .peek)), ("Open: Low Power Mode", frame(lowPowerOpen, .expanded)),
                ("Open: charging", frame(chargingOpen, .expanded)), ("Open: pointer on the time", frame(hoverSwitch, .expanded)), ("Open: mirror, five pages", frame(mirrorPage, .expanded, page: .mirror))]
    }

    static func writeVideo(_ script: IslandScript, _ backdrop: CGImage?, to url: URL) -> Bool {
        let scale: CGFloat = 2
        let w = Int(size.width * scale), h = Int(size.height * scale)
        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return false }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000,
                                              AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
        ])
        writer.add(input)
        guard writer.startWriting() else { return false }
        writer.startSession(atSourceTime: .zero)
        let renderer = ImageRenderer(content: IslandPreviewScene(frame: script.frame(at: 0), backdrop: backdrop, size: size))
        renderer.scale = scale
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let frames = Int(script.duration * Double(fps))
        var failed = false
        for i in 0..<frames where !failed {
            autoreleasepool {
                renderer.content = IslandPreviewScene(frame: script.frame(at: Double(i) / Double(fps)), backdrop: backdrop, size: size)
                guard let image = renderer.cgImage, let pool = adaptor.pixelBufferPool else { failed = true; return }
                while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
                var buffer: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
                guard let pb = buffer else { failed = true; return }
                CVPixelBufferLockBaseAddress(pb, [])
                let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: w, height: h, bitsPerComponent: 8,
                                    bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: space,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
                ctx?.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                CVPixelBufferUnlockBaseAddress(pb, [])
                if !adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(fps))) { failed = true }
            }
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        return !failed && writer.status == .completed
    }

    static func writeSheet(_ frames: [(String, IslandScript.Frame)], _ backdrop: CGImage?, to url: URL) -> Bool {
        let cols = 3
        let rows = (frames.count + cols - 1) / cols
        let sheet = VStack(spacing: 6) {
            ForEach(0..<rows, id: \.self) { r in
                HStack(spacing: 6) {
                    ForEach(0..<cols, id: \.self) { c in
                        let i = r * cols + c
                        if i < frames.count {
                            ZStack(alignment: .bottomLeading) {
                                IslandPreviewScene(frame: frames[i].1, backdrop: backdrop, size: size)
                                Text(frames[i].0).font(.system(size: 13, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 3)
                                    .background(Color.black.opacity(0.7)).padding(6)
                            }
                        } else {
                            Color.clear.frame(width: size.width, height: size.height)
                        }
                    }
                }
            }
        }
        .padding(6)
        .background(Color.black)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 1
        guard let image = renderer.cgImage,
              let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest)
    }
}

/// One frame of the preview: a slice of a wallpaper under the menu bar, the island, and the pointer.
struct IslandPreviewScene: View {
    var frame: IslandScript.Frame
    var backdrop: CGImage?
    var size: CGSize

    var body: some View {
        ZStack(alignment: .top) {
            Group {
                if let backdrop {
                    Image(decorative: backdrop, scale: 1).resizable().aspectRatio(contentMode: .fill)
                } else {
                    LinearGradient(colors: [Color(white: 0.25), Color(white: 0.1)], startPoint: .top, endPoint: .bottom)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipped()
            Rectangle().fill(Color.black.opacity(0.22)).frame(height: frame.model.notch.height)   // the menu bar's tint
            IslandView(model: frame.model, pose: frame.pose, playing: frame.playing, swap: frame.swap, pulse: frame.pulse,
                       page: frame.page, now: frame.now)
                .frame(width: size.width, height: size.height)
            Canvas { ctx, s in
                guard let p = frame.pointer else { return }
                let tip = CGPoint(x: s.width / 2 + p.x, y: p.y)
                if frame.click > 0 {
                    let r = 5 + 17 * frame.click
                    ctx.stroke(Path(ellipseIn: CGRect(x: tip.x - r, y: tip.y - r, width: 2 * r, height: 2 * r)),
                               with: .color(.white.opacity(0.7 * (1 - frame.click))), lineWidth: 2)
                }
                let pts: [CGPoint] = [(0, 0), (0, 17), (4.2, 13.2), (7, 19.5), (9.6, 18.4), (6.9, 12.2), (12.4, 12.2)]
                    .map { CGPoint(x: tip.x + $0.0, y: tip.y + $0.1) }
                var arrow = Path(); arrow.addLines(pts); arrow.closeSubpath()
                var shadowed = ctx
                shadowed.addFilter(.shadow(color: .black.opacity(0.45), radius: 2, x: 0, y: 1))
                shadowed.fill(arrow, with: .color(.white))
                ctx.stroke(arrow, with: .color(.black), lineWidth: 1)
            }
            .frame(width: size.width, height: size.height)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .environment(\.colorScheme, .dark)
    }
}

/// The scripted island run, looping (the Island page's preview), at the chosen speed; frozen on one moment in
/// screenshots.
struct IslandDemoView: View {
    var frozenAt: Double? = nil
    var speed: IslandSettings.Speed = .normal
    var peeks = true
    /// In the app (not in screenshots): this Mac's own time and charge, and no battery on a Mac without one, so the
    /// sample never contradicts the menu bar above it.
    var live = false
    private static let base = IslandScript.demo(notch: CGSize(width: 180, height: 32))

    var body: some View {
        var script = Self.base
        script.motion = IslandMotion(speed: speed)
        script.peeks = peeks
        let s = script
        let charge = live ? Charge.percent() : nil
        return TimelineView(.animation(minimumInterval: 1.0 / 60, paused: frozenAt != nil)) { clock in
            let t = frozenAt ?? clock.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: s.duration)
            let f = live ? Self.onThisMac(s.frame(at: t), at: clock.date, charge: charge) : s.frame(at: t)
            IslandView(model: f.model, pose: f.pose, playing: f.playing, swap: f.swap, pulse: f.pulse, page: f.page, now: f.now)
        }
    }

    /// The same frame moved to the real clock (tracks keep their place) with the real charge or none.
    private static func onThisMac(_ frame: IslandScript.Frame, at date: Date, charge: Int?) -> IslandScript.Frame {
        var f = frame
        let shift = date.timeIntervalSince(f.now)
        f.now = date
        f.model.now = date
        f.model.nowPlaying?.updated.addTimeInterval(shift)
        f.model.previous?.updated.addTimeInterval(shift)
        f.model.lingering?.updated.addTimeInterval(shift)
        f.model.battery = charge.map { IslandBattery(percent: $0, pluggedIn: false, charging: false) }
        return f
    }
}
