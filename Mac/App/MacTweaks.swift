import AppKit

/// Small changes to macOS itself that make the desk look its best. Each is made only when the person switches it
/// on, and switching it off puts back exactly what was there before (kept in Velvane's own preferences).
enum MacTweak: String, CaseIterable, Identifiable {
    case hideDesktopIcons, analogClock

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hideDesktopIcons: return "Hide desktop icons"
        case .analogClock: return "Analog clock in the menu bar"
        }
    }
    var detail: String {
        switch self {
        case .hideDesktopIcons: return "Your files stay in Finder. Showing the desktop still reveals them; that's macOS."
        case .analogClock: return "A small round clock instead of the date and time."
        }
    }

    private struct Pref { let domain: String; let key: String; let on: Bool }
    private var prefs: [Pref] {
        switch self {
        case .hideDesktopIcons:
            return [Pref(domain: "com.apple.WindowManager", key: "StandardHideDesktopIcons", on: true),
                    Pref(domain: "com.apple.WindowManager", key: "EnableStandardClickToShowDesktop", on: false)]
        case .analogClock:
            return [Pref(domain: "com.apple.menuextra.clock", key: "IsAnalog", on: true)]
        }
    }
    /// The process that has to start again to show the change (macOS starts it again by itself).
    private var restarts: String {
        switch self {
        case .hideDesktopIcons: return "WindowManager"
        case .analogClock: return "ControlCenter"
        }
    }

    var isOn: Bool {
        guard let p = prefs.first else { return false }
        return (CFPreferencesCopyAppValue(p.key as CFString, p.domain as CFString) as? Bool) == p.on
    }

    private static let absent = "(absent)"

    func set(_ on: Bool) {
        let mine = UserDefaults.standard
        for p in prefs {
            let saved = "tweak.\(rawValue).\(p.domain).\(p.key)"
            if on {
                if mine.object(forKey: saved) == nil {
                    let before = CFPreferencesCopyAppValue(p.key as CFString, p.domain as CFString)
                    mine.set(before ?? Self.absent as CFPropertyList, forKey: saved)
                }
                CFPreferencesSetAppValue(p.key as CFString, p.on as CFPropertyList, p.domain as CFString)
            } else {
                let before = mine.object(forKey: saved)
                let restore: CFPropertyList? = (before as? String) == Self.absent ? nil : (before as CFPropertyList?) ?? (!p.on as CFPropertyList)
                CFPreferencesSetAppValue(p.key as CFString, restore, p.domain as CFString)
                mine.removeObject(forKey: saved)
            }
            CFPreferencesAppSynchronize(p.domain as CFString)
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        task.arguments = [restarts]
        try? task.run()
    }

    /// The menu bar's own settings, where macOS lets you hide the battery (and any other item).
    static func openMenuBarSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") { NSWorkspace.shared.open(url) }
    }
}
