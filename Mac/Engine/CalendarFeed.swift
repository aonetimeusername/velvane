import AppKit
import EventKit

/// Today's and tomorrow's events from the Mac's calendars, for the island. Reads only after the person allowed it
/// (asked from the island's own button), re-reads when a calendar changes and twice a minute for the reminders.
final class CalendarFeed {
    private let store = EKEventStore()
    private var observer: NSObjectProtocol?
    private var timer: Timer?
    var onChange: ((IslandCalendar) -> Void)?

    static var access: IslandCalendar.Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return .allowed
        case .notDetermined: return .notAsked
        default: return .denied            // denied, restricted, or only allowed to add events
        }
    }

    var running: Bool { timer != nil }

    func start() {
        guard timer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.reload()
        }
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.reload() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        reload()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    /// macOS shows its own question; the island only ever calls this from the person's click.
    func requestAccess() {
        store.requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async { self?.reload() }
        }
    }

    func reload() {
        var c = IslandCalendar(access: Self.access)
        if c.access == .allowed {
            let cal = Calendar.current
            let from = cal.startOfDay(for: Date())
            let to = cal.date(byAdding: .day, value: 2, to: from) ?? from.addingTimeInterval(2 * 86400)
            let found = store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: nil))
            c.events = found
                .filter { $0.status != .canceled && $0.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined }
                .map(Self.event)
                .sorted { $0.start < $1.start }
        }
        onChange?(c)
    }

    private static func event(_ e: EKEvent) -> IslandEvent {
        var colour: [Double] = [1, 1, 1]
        if let cg = e.calendar?.cgColor, let c = NSColor(cgColor: cg)?.usingColorSpace(.sRGB) {
            colour = [Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent)]
        }
        let id = "\(e.calendarItemIdentifier)@\(Int(e.startDate.timeIntervalSince1970))"
        return IslandEvent(id: id, title: e.title?.isEmpty == false ? e.title! : "Untitled event", start: e.startDate, end: e.endDate,
                           allDay: e.isAllDay, colour: colour,
                           link: IslandCalendar.meetingLink(in: [e.url?.absoluteString, e.location, e.notes]))
    }
}
