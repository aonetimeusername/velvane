import AppIntents
import SwiftUI
import WidgetKit

/// Widgets are drawn into pictures and shown with fullColor: macOS turns live text grey in the tinted and clear
/// widget styles, a picture keeps its black and white.
@MainActor
func bake<V: View>(_ view: V, size: CGSize) -> CGImage? {
    let r = ImageRenderer(content: view.frame(width: size.width, height: size.height))
    r.scale = 2
    r.isOpaque = true
    return r.cgImage
}

struct BakedEntry: TimelineEntry {
    let date: Date
    let image: CGImage?
}

struct BakedView: View {
    let entry: BakedEntry
    var body: some View {
        Group {
            if let img = entry.image {
                Image(decorative: img, scale: 2).resizable().widgetAccentedRenderingMode(.fullColor)
            } else {
                Color.black
            }
        }
        .containerBackground(for: .widget) { Color.black }
    }
}

private func onMain<T>(_ work: @escaping @MainActor () -> T, _ done: @escaping (T) -> Void) {
    Task { @MainActor in done(work()) }
}

// MARK: - Label calendar

struct LabelProvider: TimelineProvider {
    @MainActor private func entry(_ date: Date, _ size: CGSize) -> BakedEntry {
        let cfg = VelvaneConfig.load()
        return BakedEntry(date: date, image: bake(LabelCalendarView(date: date, wordmark: cfg.labelText, line: cfg.labelLine), size: size))
    }
    func placeholder(in context: Context) -> BakedEntry { BakedEntry(date: .now, image: nil) }
    func getSnapshot(in context: Context, completion: @escaping (BakedEntry) -> Void) { onMain({ entry(.now, context.displaySize) }, completion) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BakedEntry>) -> Void) {
        onMain({
            let midnight = Calendar.current.nextDate(after: .now, matching: DateComponents(hour: 0, minute: 0, second: 5), matchingPolicy: .nextTime) ?? .now.addingTimeInterval(3600)
            return Timeline(entries: [entry(.now, context.displaySize), entry(midnight, context.displaySize)], policy: .atEnd)
        }, completion)
    }
}

struct LabelCalendarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "vitrina.label", provider: LabelProvider()) { BakedView(entry: $0) }
            .configurationDisplayName("Label calendar")
            .description("This month in a woven-label style, today circled.")
            .supportedFamilies([.systemMedium])
            .contentMarginsDisabled()
    }
}

// MARK: - Label clock

struct ClockEntry: TimelineEntry {
    let date: Date
    let wordmark: String
    let label: CGImage?
}

/// The baked label changes once a day (the weekday); the digits on top are live and need no timeline.
struct ClockProvider: TimelineProvider {
    @MainActor private func entry(_ date: Date, _ size: CGSize) -> ClockEntry {
        let word = VelvaneConfig.load().labelText
        return ClockEntry(date: date, wordmark: word, label: bake(LabelClockView(date: date, wordmark: word, parts: .label), size: size))
    }
    func placeholder(in context: Context) -> ClockEntry { ClockEntry(date: .now, wordmark: "", label: nil) }
    func getSnapshot(in context: Context, completion: @escaping (ClockEntry) -> Void) { onMain({ entry(.now, context.displaySize) }, completion) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ClockEntry>) -> Void) {
        onMain({
            let midnight = Calendar.current.nextDate(after: .now, matching: DateComponents(hour: 0, minute: 0, second: 5), matchingPolicy: .nextTime) ?? .now.addingTimeInterval(3600)
            return Timeline(entries: [entry(.now, context.displaySize), entry(midnight, context.displaySize)], policy: .atEnd)
        }, completion)
    }
}

struct ClockView: View {
    let entry: ClockEntry
    var body: some View {
        ZStack {
            if let img = entry.label {
                Image(decorative: img, scale: 2).resizable().widgetAccentedRenderingMode(.fullColor)
            } else {
                Color.black
            }
            LabelClockView(date: entry.date, wordmark: entry.wordmark, parts: .time, live: true)
        }
        .containerBackground(for: .widget) { Color.black }
    }
}

struct LabelClockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "vitrina.clock", provider: ClockProvider()) { ClockView(entry: $0) }
            .configurationDisplayName("Label clock")
            .description("The time in big digits on a black label, with the weekday.")
            .supportedFamilies([.systemSmall])
            .contentMarginsDisabled()
    }
}

// MARK: - Photo

struct PhotoSlotIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Photo"
    static let description = IntentDescription("Shows one of the photos you added in Velvane.")
    @Parameter(title: "Slot", default: 1, inclusiveRange: (1, 9)) var slot: Int
}

struct PhotoProvider: AppIntentTimelineProvider {
    @MainActor private func entry(_ slot: Int, _ size: CGSize) -> BakedEntry {
        let photos = VelvaneConfig.load().photos
        let url = photos.indices.contains(slot - 1) ? AppGroup.mediaFolder.appendingPathComponent(photos[slot - 1]) : nil
        let img = ImageLoader.cgImage(url, maxPixel: Int(max(size.width, size.height) * 2))
        return BakedEntry(date: .now, image: bake(PhotoFill(image: img), size: size))
    }
    func placeholder(in context: Context) -> BakedEntry { BakedEntry(date: .now, image: nil) }
    func snapshot(for configuration: PhotoSlotIntent, in context: Context) async -> BakedEntry { await entry(configuration.slot, context.displaySize) }
    func timeline(for configuration: PhotoSlotIntent, in context: Context) async -> Timeline<BakedEntry> {
        Timeline(entries: [await entry(configuration.slot, context.displaySize)], policy: .never)
    }
}

struct PhotoWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "vitrina.photo", intent: PhotoSlotIntent.self, provider: PhotoProvider()) { BakedView(entry: $0) }
            .configurationDisplayName("Photo")
            .description("One of your photos, edge to edge.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}

// MARK: - Pictures

/// "Picture 1" … "Picture 9": each shows one of your pictures with nothing to set up, so the widget gallery shows
/// your own pictures ready to drag, and Velvane can put them on the desktop for you.
struct PictureProvider: TimelineProvider {
    let number: Int
    @MainActor private func entry(_ size: CGSize) -> BakedEntry {
        let photos = VelvaneConfig.load().photos
        let url = photos.indices.contains(number - 1) ? AppGroup.mediaFolder.appendingPathComponent(photos[number - 1]) : nil
        let img = ImageLoader.cgImage(url, maxPixel: Int(max(size.width, size.height) * 2))
        return BakedEntry(date: .now, image: bake(img == nil ? AnyView(PictureMissing(number: number)) : AnyView(PhotoFill(image: img)), size: size))
    }
    func placeholder(in context: Context) -> BakedEntry { BakedEntry(date: .now, image: nil) }
    func getSnapshot(in context: Context, completion: @escaping (BakedEntry) -> Void) { onMain({ entry(context.displaySize) }, completion) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BakedEntry>) -> Void) {
        onMain({ Timeline(entries: [entry(context.displaySize)], policy: .never) }, completion)
    }
}

/// Shown until a picture is added for this number.
struct PictureMissing: View {
    var number: Int
    var body: some View {
        ZStack {
            Color.black
            VStack(spacing: 6) {
                Image(systemName: "photo.badge.plus").font(.system(size: 22, weight: .light))
                Text("Picture \(number)").font(.system(size: 12, weight: .semibold))
                Text("Add it in Velvane").font(.system(size: 10)).opacity(0.6)
            }
            .foregroundStyle(.white)
        }
    }
}

/// Widgets are made with init(), so each number is a type.
protocol PictureNumber { static var number: Int { get } }
enum Picture1: PictureNumber { static let number = 1 }
enum Picture2: PictureNumber { static let number = 2 }
enum Picture3: PictureNumber { static let number = 3 }
enum Picture4: PictureNumber { static let number = 4 }
enum Picture5: PictureNumber { static let number = 5 }
enum Picture6: PictureNumber { static let number = 6 }
enum Picture7: PictureNumber { static let number = 7 }
enum Picture8: PictureNumber { static let number = 8 }
enum Picture9: PictureNumber { static let number = 9 }

struct PictureWidget<N: PictureNumber>: Widget {
    private var number: Int { N.number }
    // plain strings: WidgetKit stops the extension on a localized name with an interpolated number
    private var name: String { "Picture \(number)" }
    private var about: String { "Your picture \(number) from Velvane, edge to edge." }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "vitrina.picture.\(number)", provider: PictureProvider(number: number)) { BakedView(entry: $0) }
            .configurationDisplayName(name)
            .description(about)
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}

struct PicturesBundle: WidgetBundle {
    var body: some Widget {
        PictureWidget<Picture1>()
        PictureWidget<Picture2>()
        PictureWidget<Picture3>()
        PictureWidget<Picture4>()
        PictureWidget<Picture5>()
        PictureWidget<Picture6>()
        PictureWidget<Picture7>()
        PictureWidget<Picture8>()
        PictureWidget<Picture9>()
    }
}

// MARK: - Now playing

struct NowPlayingProvider: TimelineProvider {
    @MainActor private func entry(_ size: CGSize, wide: Bool) -> BakedEntry {
        let state = NowPlayingState.load()
        let art = state == nil ? nil : ImageLoader.cgImage(AppGroup.nowPlayingArtworkURL, maxPixel: 600)
        return BakedEntry(date: .now, image: bake(NowPlayingTileView(state: state, artwork: art, wide: wide), size: size))
    }
    func placeholder(in context: Context) -> BakedEntry { BakedEntry(date: .now, image: nil) }
    func getSnapshot(in context: Context, completion: @escaping (BakedEntry) -> Void) {
        onMain({ entry(context.displaySize, wide: context.family != .systemSmall) }, completion)
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BakedEntry>) -> Void) {
        onMain({ Timeline(entries: [entry(context.displaySize, wide: context.family != .systemSmall)], policy: .after(.now.addingTimeInterval(120))) }, completion)
    }
}

struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "vitrina.nowplaying", provider: NowPlayingProvider()) { BakedView(entry: $0) }
            .configurationDisplayName("Now playing")
            .description("The track playing in Spotify or Music, with its cover.")
            .supportedFamilies([.systemSmall, .systemMedium])
            .contentMarginsDisabled()
    }
}

@main
struct VelvaneWidgetBundle: WidgetBundle {
    var body: some Widget {
        LabelCalendarWidget()
        LabelClockWidget()
        PhotoWidget()
        NowPlayingWidget()
        PicturesBundle().body
    }
}
