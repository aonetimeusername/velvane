import Foundation

/// A short message the island shows for a moment: symbols in the wings beside the notch and/or a line under it.
struct IslandPeek: Equatable {
    var symbol: String? = nil       // left wing, instead of the cover
    var appIcon = false             // left wing: the icon of the app whose activity this is
    var value: String? = nil        // right wing, instead of the bars
    var title: String? = nil        // a line under the notch …
    var subtitle: String? = nil     // … and a quieter one under it
    var duration: TimeInterval = 2.6
    var label: String? = nil        // left wing: a word instead of a symbol ("Charging")
    var battery: IslandBattery? = nil   // right wing: the battery itself instead of the value
    var wasCharging = false         // the battery was green a moment ago (unplugged): the green drains away

    var hasWings: Bool { symbol != nil || value != nil || appIcon || label != nil || battery != nil }
    var hasLine: Bool { title != nil }

    static func track(_ s: NowPlayingState) -> IslandPeek {
        IslandPeek(title: s.title, subtitle: IslandModel.subtitle(s), duration: 2.6)
    }
    static func charging(_ percent: Int) -> IslandPeek {
        IslandPeek(value: "\(percent)%", duration: 3, label: "Charging", battery: IslandBattery(percent: percent, pluggedIn: true, charging: true))
    }
    /// Unplugged: a short word that the battery runs on its own again, the green draining from it.
    static func unplugged(_ b: IslandBattery) -> IslandPeek {
        IslandPeek(value: "\(b.percent)%", duration: 2.2, label: "On Battery",
                   battery: IslandBattery(percent: b.percent, pluggedIn: false, charging: false, lowPower: b.lowPower), wasCharging: true)
    }
    static func lowBattery(_ percent: Int) -> IslandPeek {
        IslandPeek(value: "\(percent)%", title: "Low battery", duration: 4, label: "Battery",
                   battery: IslandBattery(percent: percent, pluggedIn: false, charging: false))
    }
    static func activity(_ a: IslandActivity) -> IslandPeek {
        a.kind == .error
            ? IslandPeek(symbol: "exclamationmark.triangle.fill", title: a.title, subtitle: a.subtitle.isEmpty ? nil : a.subtitle, duration: 4)
            : IslandPeek(appIcon: true, value: a.value, title: a.title, subtitle: a.subtitle.isEmpty ? nil : a.subtitle, duration: 3)
    }
    static func needsPermission(_ app: String) -> IslandPeek {
        IslandPeek(symbol: "hand.raised.fill", title: "Allow Velvane to control \(app)",
                   subtitle: "System Settings › Privacy & Security › Automation", duration: 6)
    }
    static func timerDone(_ length: TimeInterval) -> IslandPeek {
        IslandPeek(symbol: "bell.fill", value: "0:00", title: "Time's up", subtitle: IslandTimer.lengthText(length) + " timer", duration: 5)
    }
}

/// A countdown. A plain value: the engine keeps one, the island draws it.
struct IslandTimer: Equatable {
    var length: TimeInterval                 // what it was set to (plus any added minutes), for the ring
    var endsAt: Date?                        // while running
    var pausedWith: TimeInterval? = nil      // time left while paused

    static func start(_ seconds: TimeInterval, at now: Date) -> IslandTimer {
        IslandTimer(length: seconds, endsAt: now.addingTimeInterval(seconds))
    }
    var isPaused: Bool { pausedWith != nil }
    func remaining(at now: Date) -> TimeInterval {
        if let p = pausedWith { return p }
        return max(0, (endsAt ?? now).timeIntervalSince(now))
    }
    /// 0 just started … 1 done
    func progress(at now: Date) -> Double { length > 0 ? min(1, max(0, 1 - remaining(at: now) / length)) : 1 }
    func isDone(at now: Date) -> Bool { !isPaused && remaining(at: now) <= 0 }
    func paused(at now: Date) -> IslandTimer {
        isPaused ? self : IslandTimer(length: length, endsAt: nil, pausedWith: remaining(at: now))
    }
    func resumed(at now: Date) -> IslandTimer {
        guard let p = pausedWith else { return self }
        return IslandTimer(length: length, endsAt: now.addingTimeInterval(p))
    }
    func adding(_ seconds: TimeInterval, at now: Date) -> IslandTimer {
        if let p = pausedWith { return IslandTimer(length: length + seconds, endsAt: nil, pausedWith: p + seconds) }
        return IslandTimer(length: length + seconds, endsAt: now.addingTimeInterval(remaining(at: now) + seconds))
    }

    /// "4:05", "1:02:03"; rounds up, so a timer never shows 0:00 before it is done.
    static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
    /// "25 min", "1 h", "1 h 30 min"
    static func lengthText(_ seconds: TimeInterval) -> String {
        let m = Int((seconds / 60).rounded())
        if m < 60 { return "\(max(1, m)) min" }
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
    }
    static let presets: [TimeInterval] = [1, 3, 5, 10, 15, 25, 45, 60].map { $0 * 60 }
}

/// The battery, for the open island and the charging peek. nil on Macs without one.
struct IslandBattery: Equatable {
    var percent: Int
    var pluggedIn: Bool
    var charging: Bool
    /// Low Power Mode is on (the battery turns yellow, as on iPhone).
    var lowPower = false

    var symbol: String { Self.symbol(percent: percent, charging: charging || pluggedIn) }
    static func symbol(percent: Int, charging: Bool) -> String {
        if charging { return "battery.100percent.bolt" }
        switch percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    /// What's worth a peek: plugging in shows the charge; dropping to 20 % or 10 % on battery warns once each.
    /// Nothing when the engine starts (no previous reading).
    static func peek(old: IslandBattery?, new: IslandBattery?) -> IslandPeek? {
        guard let old, let new else { return nil }
        if new.pluggedIn && !old.pluggedIn { return .charging(new.percent) }
        if !new.pluggedIn && old.pluggedIn { return .unplugged(new) }
        if !new.pluggedIn {
            for threshold in [20, 10] where old.percent > threshold && new.percent <= threshold { return .lowBattery(new.percent) }
        }
        return nil
    }
}

/// Another app's live activity in the island: a game starting, a download, an error report. Apps send it as a
/// distributed notification (docs/ISLAND-ACTIVITIES.md); the island draws the most relevant one.
struct IslandActivity: Equatable {
    enum Kind: String { case launch, download, background, error, generic }
    var id: String
    var app: String                 // the sender's bundle id: its icon, and a click opens it
    var kind: Kind
    var title: String
    var subtitle: String
    var progress: Double?           // 0…1
    var quiet: Bool                 // while it lives, the island hides completely (a game in front)
    var updated: Date

    static let channel = Notification.Name("studio.nazaroff.velvane.activity")
    /// The name the format had before the app was called Velvane; still heard, so senders built for it keep working.
    static let legacyChannel = Notification.Name("io.github.vitrina-app.activity")
    /// How long an activity lasts without word from its sender. While the sending app runs: a quiet one until it
    /// ends (a game can go on for hours with nothing to say), any other for 10 minutes (a stage can take a while).
    /// When the app isn't running (a script, or an app that crashed and can't say "end"): a minute. An app that
    /// quits takes its activities with it at once (IslandController watches for that).
    static let staleWhileRunning: TimeInterval = 600
    static let staleAfter: TimeInterval = 60

    struct Message { var activity: IslandActivity; var state: String; var alert: Bool }

    /// One notification's JSON. nil for anything malformed or from a future version of the format.
    static func parse(_ json: String, now: Date) -> Message? {
        guard json.utf8.count < 8192, let data = json.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = o["id"] as? String, !id.isEmpty, let app = o["app"] as? String, !app.isEmpty,
              ((o["v"] as? Int) ?? 1) == 1 else { return nil }
        let state = (o["state"] as? String) ?? "update"
        guard ["start", "update", "end"].contains(state) else { return nil }
        let kindText = (o["kind"] as? String) ?? ""
        let kind: Kind = kindText == "steam-update" ? .background : Kind(rawValue: kindText) ?? .generic
        func text(_ key: String) -> String { String(((o[key] as? String) ?? "").prefix(80)) }
        let progress = (o["progress"] as? NSNumber).map { min(1, max(0, $0.doubleValue)) }
        let a = IslandActivity(id: String(id.prefix(200)), app: String(app.prefix(200)), kind: kind, title: text("title"),
                               subtitle: text("subtitle"), progress: progress, quiet: (o["quiet"] as? Bool) ?? false, updated: now)
        return Message(activity: a, state: state, alert: (o["alert"] as? Bool) ?? false)
    }

    func isStale(at now: Date, appRunning: Bool = false) -> Bool { expiry(appRunning: appRunning).map { now > $0 } ?? false }

    /// When it goes stale if nothing more comes; nil: not while its app runs.
    func expiry(appRunning: Bool) -> Date? {
        if appRunning { return quiet ? nil : updated.addingTimeInterval(Self.staleWhileRunning) }
        return updated.addingTimeInterval(Self.staleAfter)
    }

    /// The right wing: a percentage when there is one.
    var value: String? { progress.map { "\(Int(($0 * 100).rounded()))%" } }

    /// The one to draw: a launch before a download before an error, the newest first; quiet background updates
    /// only when nothing else is going on.
    static func primary(_ all: [IslandActivity]) -> IslandActivity? {
        let rank: [Kind: Int] = [.launch: 0, .download: 1, .error: 2, .generic: 3, .background: 4]
        return all.min { a, b in
            let ra = rank[a.kind] ?? 9, rb = rank[b.kind] ?? 9
            return ra != rb ? ra < rb : a.updated > b.updated
        }
    }
}
