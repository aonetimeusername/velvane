import AppKit
import Foundation
import OSLog

/// What happened reading and changing the widget layout: `log show --predicate 'subsystem == "velvane.desk"'`.
let deskLog = Logger(subsystem: "velvane.desk", category: "widgets")

/// The macOS desktop widgets, as Notification Center keeps them: a private format since macOS 14, read and written
/// through `defaults` (so the preferences daemon stays in sync), then Notification Center restarts and shows the
/// change. Velvane reads every widget so the Desk can show them where they are, changes only its own, and saves a
/// copy of the whole layout before every change (Backups/ in its folder).
enum DesktopWidgets {
    struct Placed: Identifiable, Equatable {
        var id: String              // the instance's uuid
        var extensionID: String
        var kind: String
        var family: Int             // 1 small, 2 medium, 3 large
        var frame: CGRect           // the widget itself, in desktop points from the top-left of the screen

        var isOurs: Bool { extensionID == DesktopWidgets.extensionID }
    }

    static let domain = NSHomeDirectory() + "/Library/Containers/com.apple.notificationcenterui/Data/Library/Preferences/com.apple.notificationcenterui"
    static var appID: String { AppGroup.bundlePrefix }
    static var extensionID: String { AppGroup.bundlePrefix + ".widgets" }
    /// macOS lays desktop widgets on a 180 pt grid: a small widget is 164 pt plus 8 pt around it.
    static let pitch: CGFloat = 180, inset: CGFloat = 8

    static func size(family: Int) -> CGSize {
        switch family {
        case 2: return CGSize(width: 344, height: 164)
        case 3: return CGSize(width: 344, height: 344)
        case 4: return CGSize(width: 704, height: 344)
        default: return CGSize(width: 164, height: 164)
        }
    }
    private static let sizeKey = [1: "Small", 2: "Medium", 3: "Large", 4: "ExtraLarge"]

    // MARK: reading

    /// The whole layout. Read by Velvane itself first: macOS then asks the person once ("access data from other
    /// apps") for Velvane. The `defaults` tool can't ask, and macOS quietly records a refusal for it.
    static func exportPrefs() -> [String: Any]? {
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: domain + ".plist"))
            if let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] { return plist }
        } catch {
            let e = error as NSError
            deskLog.notice("widgets: reading the layout file failed: \(e.domain, privacy: .public) \(e.code, privacy: .public)")
        }
        // when macOS refuses, defaults hands back an empty layout instead of failing: that's no layout at all
        guard let data = run("/usr/bin/defaults", ["export", domain, "-"]),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              plist["widgets"] != nil else {
            deskLog.notice("widgets: defaults export got nothing either")
            return nil
        }
        return plist
    }

    /// Every widget on the main display, with its frame. `menuBar` is the menu bar's height (the stored origins
    /// start under it).
    static func placed(menuBar: CGFloat, visibleSize: CGSize) -> [Placed] {
        guard let prefs = exportPrefs() else { return [] }
        return placed(in: prefs, menuBar: menuBar, visibleSize: visibleSize)
    }

    static func placed(in prefs: [String: Any], menuBar: CGFloat, visibleSize: CGSize) -> [Placed] {
        guard let widgets = prefs["widgets"] as? [String: Any] else { return [] }
        let kinds = decodeInstances(widgets)
        guard let res = resolution(in: widgets, visibleSize: visibleSize) else { return [] }
        var out: [Placed] = []
        for group in (res["Groups"] as? [[String: Any]]) ?? [] {
            let origin = (group["Origin"] as? [Double]) ?? [0, 0]
            for item in (group["Items"] as? [[String: Any]]) ?? [] {
                guard let id = item["Identifier"] as? String, let info = kinds[id] else { continue }
                let col = (item["Column"] as? Int) ?? 0, row = (item["Row"] as? Int) ?? 0
                let s = size(family: info.family)
                let x = CGFloat(origin[0]) + CGFloat(col) * pitch + inset
                let y = menuBar + CGFloat(origin.count > 1 ? origin[1] : 0) + CGFloat(row) * pitch + inset
                out.append(Placed(id: id, extensionID: info.ext, kind: info.kind, family: info.family, frame: CGRect(origin: CGPoint(x: x, y: y), size: s)))
            }
        }
        return out
    }

    private struct Info { var ext: String; var kind: String; var family: Int }

    private static func decodeInstances(_ widgets: [String: Any]) -> [String: Info] {
        var out: [String: Info] = [:]
        for blob in (widgets["instances"] as? [Data]) ?? [] {
            guard let inst = try? PropertyListSerialization.propertyList(from: blob, format: nil) as? [String: Any],
                  let id = inst["uuid"] as? String, let archive = inst["widget"] as? Data,
                  let u = try? NSKeyedUnarchiver(forReadingFrom: archive) else { continue }
            u.requiresSecureCoding = false
            u.setClass(WidgetRecord.self, forClassName: "CHSWidget")
            u.setClass(ExtensionRecord.self, forClassName: "CHSExtensionIdentity")
            guard let w = u.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? WidgetRecord else { continue }
            out[id] = Info(ext: w.identity?.extensionBundleIdentifier ?? "", kind: w.kind, family: w.family)
        }
        return out
    }

    /// The stored layout for this desktop size (macOS keeps one per resolution); the first one if none matches.
    private static func resolution(in widgets: [String: Any], visibleSize: CGSize) -> [String: Any]? {
        guard let data = widgets["DesktopWidgetPlacementStorage"] as? Data,
              let st = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let displays = st["NumberedDisplays"] as? [[String: Any]], let first = displays.first,
              let resolutions = first["Resolutions"] as? [[String: Any]], !resolutions.isEmpty else { return nil }
        return resolutions.first { r in
            guard let s = r["Size"] as? [Double], s.count == 2 else { return false }
            return abs(s[0] - visibleSize.width) < 2 && abs(s[1] - visibleSize.height) < 2
        } ?? resolutions[0]
    }

    // MARK: changing (Velvane's own widgets only)

    enum Change {
        case add(kind: String, family: Int, at: CGPoint)        // top-left of the widget, desktop points
        case move(id: String, to: CGPoint)
        case resize(id: String, family: Int)
        case remove(id: String)
    }

    /// Applies the change, keeps a copy of the layout first, and restarts Notification Center. Returns an error text.
    @discardableResult
    static func apply(_ change: Change, menuBar: CGFloat, visibleSize: CGSize) -> String? {
        guard let prefs = exportPrefs() else { return "Couldn't read the widget layout." }
        backup(prefs)
        let (new, error) = changed(prefs, change, menuBar: menuBar, visibleSize: visibleSize)
        guard let new else { return error }
        guard importPrefs(new) else { return "Couldn't save the widget layout." }
        _ = run("/usr/bin/killall", ["NotificationCenter"])
        return nil
    }

    /// The preferences with the change made (pure, tested): only Velvane's widgets move, change size or go;
    /// everything else stays exactly as it was.
    static func changed(_ prefsIn: [String: Any], _ change: Change, menuBar: CGFloat, visibleSize: CGSize) -> ([String: Any]?, String?) {
        var prefs = prefsIn
        var widgets = (prefs["widgets"] as? [String: Any]) ?? ["vers": 1]
        var instances = (widgets["instances"] as? [Data]) ?? []
        let kinds = decodeInstances(widgets)
        var storage = storageDict(widgets)
        var displays = (storage["NumberedDisplays"] as? [[String: Any]]) ?? []
        if displays.isEmpty { displays = [["Number": 0, "Resolutions": []]] }
        var resolutions = (displays[0]["Resolutions"] as? [[String: Any]]) ?? []
        let size = [Double(visibleSize.width), Double(visibleSize.height)]
        var ri = resolutions.firstIndex { r in
            guard let s = r["Size"] as? [Double], s.count == 2 else { return false }
            return abs(s[0] - size[0]) < 2 && abs(s[1] - size[1]) < 2
        }
        if ri == nil { resolutions.append(["Size": size, "Groups": []]); ri = resolutions.count - 1 }
        var groups = (resolutions[ri!]["Groups"] as? [[String: Any]]) ?? []

        func dropItem(_ id: String) -> [String: Any]? {
            var found: [String: Any]?
            groups = groups.compactMap { g in
                var g = g
                var items = (g["Items"] as? [[String: Any]]) ?? []
                if let i = items.firstIndex(where: { ($0["Identifier"] as? String) == id }) { found = items.remove(at: i) }
                g["Items"] = items
                return items.isEmpty ? nil : g
            }
            return found
        }
        func origin(for topLeft: CGPoint) -> [Double] {
            [Double(max(0, topLeft.x - inset)).rounded(), Double(max(0, topLeft.y - menuBar - inset)).rounded()]
        }
        let z = groups.reduce(0) { max($0, (($1["Items"] as? [[String: Any]]) ?? []).map { ($0["ZOrder"] as? Int) ?? 0 }.max() ?? 0) } + 1

        switch change {
        case let .add(kind, family, at):
            let id = UUID().uuidString
            guard let archive = archiveWidget(kind: kind, family: family),
                  let blob = try? PropertyListSerialization.data(fromPropertyList: ["uuid": id, "widget": archive], format: .binary, options: 0)
            else { return (nil, "Couldn't make the widget.") }
            instances.append(blob)
            groups.append(["Origin": origin(for: at), "Items": [["Column": 0, "Row": 0, "Identifier": id, "Size": [sizeKey[family] ?? "Small": [String: Any]()], "ZOrder": z]]])
        case let .move(id, to):
            guard kinds[id]?.ext == extensionID, var item = dropItem(id) else { return (nil, "That widget isn't Velvane's.") }
            item["Column"] = 0; item["Row"] = 0; item["ZOrder"] = z
            groups.append(["Origin": origin(for: to), "Items": [item]])
        case let .resize(id, family):
            guard let info = kinds[id], info.ext == extensionID, var item = dropItem(id),
                  let archive = archiveWidget(kind: info.kind, family: family),
                  let blob = try? PropertyListSerialization.data(fromPropertyList: ["uuid": id, "widget": archive], format: .binary, options: 0)
            else { return (nil, "That widget isn't Velvane's.") }
            instances = instances.map { old in
                ((try? PropertyListSerialization.propertyList(from: old, format: nil) as? [String: Any])?["uuid"] as? String) == id ? blob : old
            }
            item["Size"] = [sizeKey[family] ?? "Small": [String: Any]()]
            let placed = placed(in: prefsIn, menuBar: menuBar, visibleSize: visibleSize).first { $0.id == id }
            item["Column"] = 0; item["Row"] = 0
            groups.append(["Origin": origin(for: placed?.frame.origin ?? CGPoint(x: 16, y: menuBar + 16)), "Items": [item]])
        case let .remove(id):
            guard kinds[id]?.ext == extensionID else { return (nil, "That widget isn't Velvane's.") }
            _ = dropItem(id)
            instances.removeAll { blob in
                ((try? PropertyListSerialization.propertyList(from: blob, format: nil) as? [String: Any])?["uuid"] as? String) == id
            }
        }

        resolutions[ri!]["Groups"] = groups
        displays[0]["Resolutions"] = resolutions
        storage["NumberedDisplays"] = displays
        storage["CompatibilityVersion"] = storage["CompatibilityVersion"] ?? 1
        guard let storageData = try? PropertyListSerialization.data(fromPropertyList: storage, format: .binary, options: 0) else { return (nil, "Couldn't write the layout.") }
        widgets["instances"] = instances
        widgets["DesktopWidgetPlacementStorage"] = storageData
        widgets["vers"] = widgets["vers"] ?? 1
        prefs["widgets"] = widgets
        return (prefs, nil)
    }

    /// The first free spot on the 180 pt grid, scanning columns from the left, top to bottom.
    static func freeSpot(family: Int, taken: [CGRect], menuBar: CGFloat, screen: CGSize) -> CGPoint {
        let s = size(family: family)
        let cols = Int((screen.width - 2 * inset) / pitch), rows = Int((screen.height - menuBar - 2 * inset) / pitch)
        for c in 0..<max(1, cols) {
            for r in 0..<max(1, rows) {
                let p = CGPoint(x: 2 * inset + CGFloat(c) * pitch, y: menuBar + 2 * inset + CGFloat(r) * pitch)
                let f = CGRect(origin: p, size: s)
                if f.maxX <= screen.width, f.maxY <= screen.height, !taken.contains(where: { $0.insetBy(dx: -4, dy: -4).intersects(f) }) { return p }
            }
        }
        return CGPoint(x: 2 * inset, y: menuBar + 2 * inset)
    }

    // MARK: plumbing

    private static func storageDict(_ widgets: [String: Any]) -> [String: Any] {
        guard let data = widgets["DesktopWidgetPlacementStorage"] as? Data,
              let st = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return [:] }
        return st
    }

    static func archiveWidget(kind: String, family: Int, appID: String = appID, extensionID: String = extensionID) -> Data? {
        let a = NSKeyedArchiver(requiringSecureCoding: false)
        a.setClassName("CHSWidget", for: WidgetRecord.self)
        a.setClassName("CHSExtensionIdentity", for: ExtensionRecord.self)
        let id = ExtensionRecord()
        id.containerBundleIdentifier = appID; id.extensionBundleIdentifier = extensionID
        let w = WidgetRecord(); w.kind = kind; w.family = family; w.identity = id
        a.encode(w, forKey: NSKeyedArchiveRootObjectKey)
        a.finishEncoding()
        // the system's own records list their classes ("$classes"); the archiver leaves that out for renamed classes
        guard var plist = try? PropertyListSerialization.propertyList(from: a.encodedData, format: nil) as? [String: Any],
              let objects = plist["$objects"] as? [Any] else { return a.encodedData }
        plist["$objects"] = objects.map { o -> Any in
            guard var d = o as? [String: Any], let name = d["$classname"] as? String else { return o }
            d["$classes"] = [name, "NSObject"]
            return d
        }
        return try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
    }

    private static func importPrefs(_ prefs: [String: Any]) -> Bool {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("velvane-widgets-\(UUID().uuidString).plist")
        guard let data = try? PropertyListSerialization.data(fromPropertyList: prefs, format: .binary, options: 0),
              (try? data.write(to: tmp)) != nil else { return false }
        defer { try? FileManager.default.removeItem(at: tmp) }
        let ok = run("/usr/bin/defaults", ["import", domain, tmp.path]) != nil
        deskLog.notice("widgets: saving the layout \(ok ? "worked" : "failed", privacy: .public)")
        return ok
    }

    private static func backup(_ prefs: [String: Any]) {
        let dir = AppGroup.container.appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HHmmss"
        if let data = try? PropertyListSerialization.data(fromPropertyList: prefs, format: .binary, options: 0) {
            try? data.write(to: dir.appendingPathComponent("widgets-\(f.string(from: Date())).plist"))
        }
        // keep the last 20
        let old = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("widgets-") }.sorted { $0.lastPathComponent > $1.lastPathComponent }
        for u in old.dropFirst(20) { try? FileManager.default.removeItem(at: u) }
    }

    @discardableResult
    private static func run(_ tool: String, _ args: [String]) -> Data? {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
        let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? data : nil
    }
}

/// Stand-ins for the system's widget records, with the same keys, to read and write them.
final class WidgetRecord: NSObject, NSCoding {
    var kind = ""
    var family = 1
    var identity: ExtensionRecord?
    override init() { super.init() }
    init?(coder: NSCoder) {
        kind = (coder.decodeObject(forKey: "kind") as? String) ?? ""
        family = coder.decodeInteger(forKey: "family")
        identity = coder.decodeObject(forKey: "extensionIdentity") as? ExtensionRecord
    }
    func encode(with coder: NSCoder) {
        coder.encode(nil as Any?, forKey: "activityIdentifier")
        coder.encode(identity, forKey: "extensionIdentity")
        coder.encode(family, forKey: "family")
        coder.encode(nil as Any?, forKey: "intent2")
        coder.encode(kind as NSString, forKey: "kind")
        coder.encode(nil as Any?, forKey: "personaIdentifier")
    }
}

final class ExtensionRecord: NSObject, NSCoding {
    var containerBundleIdentifier = ""
    var extensionBundleIdentifier = ""
    override init() { super.init() }
    init?(coder: NSCoder) {
        containerBundleIdentifier = (coder.decodeObject(forKey: "containerBundleIdentifier") as? String) ?? ""
        extensionBundleIdentifier = (coder.decodeObject(forKey: "extensionBundleIdentifier") as? String) ?? ""
    }
    func encode(with coder: NSCoder) {
        coder.encode(containerBundleIdentifier as NSString, forKey: "containerBundleIdentifier")
        coder.encode(nil as Any?, forKey: "deviceIdentifier")
        coder.encode(extensionBundleIdentifier as NSString, forKey: "extensionBundleIdentifier")
    }
}
