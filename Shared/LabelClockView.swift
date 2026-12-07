import SwiftUI

/// The clock in the same label style as the calendar: big bold digits, the weekday spaced out underneath and the
/// serif wordmark at the bottom (the day and month when no wordmark is typed).
///
/// Widgets draw it in two layers: `.label` (everything except the time) is baked into a picture so it keeps its
/// black in tinted widget styles, and `.time` puts live digits on top that tick by themselves. Both layers share
/// this layout, so the digits land exactly in the gap the baked label leaves for them.
struct LabelClockView: View {
    enum Parts { case all, label, time }
    var date: Date = .now
    var wordmark: String = ""
    var parts: Parts = .all
    /// true: the digits follow the clock (widgets); false: they show `date` (previews, screenshots).
    var live = false

    /// "21:34" or "9:34", following the device's 12/24-hour setting, without AM/PM.
    static let timeFormat = Date.FormatStyle(date: .omitted, time: .omitted)
        .hour(.defaultDigits(amPM: .omitted)).minute(.twoDigits)

    var body: some View {
        GeometryReader { g in
            let k = g.size.height / 164
            ZStack {
                if parts != .time { Color.black }
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    digits
                        .font(.system(size: 46 * k, weight: .heavy))
                        .monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .opacity(parts == .label ? 0 : 1)
                    Text(Self.weekday(date)).font(.custom("Didot", size: 8 * k)).tracking(3 * k).padding(.top, 4 * k)
                        .opacity(parts == .time ? 0 : 1)
                    Spacer(minLength: 0)
                    Text(wordmark.isEmpty ? Self.dayMonth(date) : wordmark).font(.custom("Didot", size: 15 * k)).tracking(1.2 * k).lineLimit(1).padding(.bottom, 16 * k)
                        .opacity(parts == .time ? 0 : 1)
                }
                .padding(.horizontal, 12 * k)
                .frame(width: g.size.width, height: g.size.height)
                .foregroundStyle(.white)
            }
        }
    }

    @ViewBuilder private var digits: some View {
        if live { Text(.currentDate, format: Self.timeFormat) } else { Text(date, format: Self.timeFormat) }
    }

    /// "7 DECEMBER", in the language and order of the device.
    static func dayMonth(_ date: Date) -> String {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("dMMMM")
        return f.string(from: date).uppercased()
    }

    /// "THURSDAY", in the language of the device.
    static func weekday(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEEE"
        return f.string(from: date).uppercased()
    }
}
