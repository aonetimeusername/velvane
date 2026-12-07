import SwiftUI

/// A woven-label calendar: the month's days in a tight grid of bold numbers, today circled, a serif wordmark
/// and a spaced line underneath. With no wordmark typed, the month's name is the wordmark and the year the line;
/// with one, the line is the month's name unless the user typed their own. Text is drawn by SwiftUI here and baked into a picture by the widgets
/// (macOS greys out live text in tinted widget styles).
struct LabelCalendarView: View {
    var day: Int
    var daysInMonth: Int
    var wordmark: String = ""
    /// The spaced line under the wordmark; empty shows `month` (or `year` when the month is the wordmark).
    var line: String = ""
    var month: String = ""
    var year: String = ""

    var shownMark: String { wordmark.isEmpty ? month : wordmark }
    var shownLine: String { !line.isEmpty ? line : wordmark.isEmpty ? year : month }

    /// 1–10 on the first row, then rows of seven: the rhythm of a woven label.
    static func rows(days: Int) -> [[Int]] {
        var rows: [[Int]] = [Array(1...min(10, days))]
        var n = 11
        while n <= days { rows.append(Array(n...min(n + 6, days))); n += 7 }
        return rows
    }

    var body: some View {
        GeometryReader { g in
            let k = g.size.height / 164
            ZStack {
                Color.black
                VStack(spacing: 2 * k) {
                    ForEach(Array(Self.rows(days: daysInMonth).enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 10 * k) {
                            ForEach(row, id: \.self) { n in
                                Text("\(n)")
                                    .font(.system(size: 18 * k, weight: .heavy, design: .default))
                                    .monospacedDigit()
                                    .overlay {
                                        if n == day { Circle().stroke(Color.white, lineWidth: 1.1 * k).frame(width: 26 * k, height: 26 * k) }
                                    }
                            }
                        }
                    }
                    Text(shownMark).font(.custom("Didot", size: 21 * k)).tracking(1.5 * k).lineLimit(1).minimumScaleFactor(0.6).padding(.top, 2 * k)
                    Text(shownLine).font(.custom("Didot", size: 7 * k)).tracking(3 * k)
                }
                .foregroundStyle(.white)
            }
        }
    }

    static func today(_ date: Date = .now) -> (day: Int, days: Int) {
        let cal = Calendar.current
        return (cal.component(.day, from: date), cal.range(of: .day, in: .month, for: date)?.count ?? 31)
    }
}

extension LabelCalendarView {
    /// The label for a given day: that day circled, as many days as its month has, the month's name underneath.
    init(date: Date, wordmark: String = "", line: String = "") {
        let t = Self.today(date)
        self.init(day: t.day, daysInMonth: t.days, wordmark: wordmark, line: line, month: Self.monthName(date),
                  year: String(Calendar.current.component(.year, from: date)))
    }

    /// "DECEMBER", in the language of the device.
    static func monthName(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "LLLL"
        return f.string(from: date).uppercased()
    }
}
