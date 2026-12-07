import Foundation

/// One event from the Mac's calendars, as the island shows it.
struct IslandEvent: Equatable, Identifiable {
    /// The event and its start, so each occurrence of a repeating event is its own.
    var id: String
    var title: String
    var start: Date
    var end: Date
    var allDay = false
    /// The calendar's colour, as red, green and blue from 0 to 1.
    var colour: [Double] = [1, 1, 1]
    /// A video call to join (Zoom, Meet, Teams, Webex, FaceTime), found in the event's link, place or notes.
    var link: URL?
}

/// What the island knows about today's and tomorrow's events. Reading them needs the person's permission,
/// which the island asks for only when they click its button.
struct IslandCalendar: Equatable {
    typealias Access = IslandAccess
    var access: Access = .notAsked
    /// From the start of today to the end of tomorrow, by start time.
    var events: [IslandEvent] = []

    /// What's still ahead (or under way): timed events first, by start, then today's all-day ones.
    static func upcoming(_ events: [IslandEvent], now: Date, limit: Int = 3, calendar: Calendar = .current) -> [IslandEvent] {
        let timed = events.filter { !$0.allDay && $0.end > now }.sorted { $0.start < $1.start }
        let allDay = events.filter { $0.allDay && calendar.isDate($0.start, inSameDayAs: now) }
        return Array((timed + allDay).prefix(limit))
    }

    /// The timed event to announce now: it starts within `lead` seconds (or started less than a minute ago) and
    /// hasn't been announced yet.
    static func dueAlert(_ events: [IslandEvent], now: Date, lead: TimeInterval, announced: Set<String>) -> IslandEvent? {
        guard lead > 0 else { return nil }
        return events
            .filter { !$0.allDay && !announced.contains($0.id) }
            .sorted { $0.start < $1.start }
            .first { $0.start.timeIntervalSince(now) <= lead && now.timeIntervalSince($0.start) < 60 }
    }

    private static let callHosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "facetime.apple.com"]
    private static let linkPattern = try! NSRegularExpression(pattern: #"https?://[^\s<>"')]+"#, options: [.caseInsensitive])

    /// The first video-call link in these texts (the event's own link first, then its place, then its notes).
    static func meetingLink(in texts: [String?]) -> URL? {
        for text in texts.compactMap({ $0 }) where !text.isEmpty {
            let range = NSRange(text.startIndex..., in: text)
            for m in linkPattern.matches(in: text, range: range) {
                guard let r = Range(m.range, in: text), let url = URL(string: String(text[r])), let host = url.host?.lowercased() else { continue }
                if callHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return url }
            }
        }
        return nil
    }

    /// "now", "in 5 min", "in 1 h 20 min", or the start time when it's further off.
    static func relative(_ e: IslandEvent, now: Date) -> String {
        if e.allDay { return "All day" }
        if e.start <= now { return e.end > now ? "now" : "ended" }
        let minutes = Int((e.start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes < 60 { return "in \(minutes) min" }
        if minutes < 180 { return minutes % 60 == 0 ? "in \(minutes / 60) h" : "in \(minutes / 60) h \(minutes % 60) min" }
        return Calendar.current.isDate(e.start, inSameDayAs: now) ? "at \(time(e.start))" : "tomorrow \(time(e.start))"
    }

    /// The time the way this Mac shows times (12- or 24-hour, as set in System Settings).
    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
    static func span(_ e: IslandEvent, now: Date? = nil) -> String {
        let text = e.allDay ? "All day" : "\(time(e.start)) – \(time(e.end))"
        guard let now, !Calendar.current.isDate(e.start, inSameDayAs: now), e.start > now else { return text }
        return "Tomorrow, " + text
    }
}

extension IslandPeek {
    /// A few minutes before an event: its title under the notch, how soon in the right wing.
    static func meeting(_ e: IslandEvent, now: Date) -> IslandPeek {
        let minutes = max(0, Int((e.start.timeIntervalSince(now) / 60).rounded(.up)))
        return IslandPeek(symbol: "calendar", value: minutes == 0 ? "now" : "\(minutes) min", title: e.title,
                          subtitle: IslandCalendar.span(e) + (e.link != nil ? " · open the island to join" : ""), duration: 6)
    }
}
