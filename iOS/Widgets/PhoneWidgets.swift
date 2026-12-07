import SwiftUI
import WidgetKit

/// Drawn into a picture and shown fullColor: the tinted and clear Home Screen styles strip the colours of live
/// text and shapes (the label turned into a grey slab before this).
@MainActor
func bake<V: View>(_ v: V, size: CGSize) -> CGImage? {
    let r = ImageRenderer(content: v.frame(width: size.width, height: size.height))
    r.scale = 3; r.isOpaque = true
    return r.cgImage
}

struct DayEntry: TimelineEntry { let date: Date }

struct DayProvider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry { DayEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) { completion(DayEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        let midnight = Calendar.current.nextDate(after: .now, matching: DateComponents(hour: 0, minute: 0, second: 5), matchingPolicy: .nextTime) ?? .now.addingTimeInterval(3600)
        completion(Timeline(entries: [DayEntry(date: .now), DayEntry(date: midnight)], policy: .atEnd))
    }
}

struct LabelWidgetView: View {
    let entry: DayEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if family == .accessoryRectangular {
            LabelCalendarView(date: entry.date).containerBackground(for: .widget) { Color.clear }
        } else {
            GeometryReader { g in
                if let img = bake(LabelCalendarView(date: entry.date), size: g.size) {
                    Image(decorative: img, scale: 3).resizable().widgetAccentedRenderingMode(.fullColor)
                }
            }
            .containerBackground(for: .widget) { Color.black }
        }
    }
}

struct LabelWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "vitrina.phone.label", provider: DayProvider()) { LabelWidgetView(entry: $0) }
            .configurationDisplayName("Label calendar")
            .description("This month in a woven-label style, today circled.")
            .supportedFamilies([.systemMedium, .accessoryRectangular])
            .contentMarginsDisabled()
    }
}

/// A different picture from the bundled sets every day.
struct PictureWidgetView: View {
    let entry: DayEntry
    var body: some View {
        let names = ["opart/sphere", "cosmos/eclipse", "opart/torus", "cosmos/moon", "opart/spiral", "cosmos/saturn", "opart/hyper", "cosmos/nebula"]
        let day = Calendar.current.ordinality(of: .day, in: .era, for: entry.date) ?? 0
        let name = names[day % names.count]
        let url = Bundle.main.url(forResource: (name as NSString).lastPathComponent, withExtension: "jpg", subdirectory: "sets/" + (name as NSString).deletingLastPathComponent)
        GeometryReader { g in
            if let url, let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) {
                Image(decorative: img, scale: 1).resizable().widgetAccentedRenderingMode(.fullColor)
                    .aspectRatio(contentMode: .fill).frame(width: g.size.width, height: g.size.height).clipped()
            }
        }
        .containerBackground(for: .widget) { Color.black }
    }
}

struct PictureWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "vitrina.phone.picture", provider: DayProvider()) { PictureWidgetView(entry: $0) }
            .configurationDisplayName("Picture of the day")
            .description("Op-art and cosmos, a new one every day.")
            .supportedFamilies([.systemSmall, .systemLarge])
            .contentMarginsDisabled()
    }
}

@main
struct VelvanePhoneWidgets: WidgetBundle {
    var body: some Widget {
        LabelWidget()
        PictureWidget()
    }
}
