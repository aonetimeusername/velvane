import AppKit
import IOKit.ps

enum PowerSource {
    static var onBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return false }
        return type == kIOPSBatteryPowerValue
    }
}

enum DesktopCoverage {
    /// Share of the visible desktop (below the menu bar) hidden by ordinary windows of other apps.
    static func coveredFraction(of screen: NSScreen) -> Double {
        guard let main = NSScreen.screens.first else { return 0 }
        let vf = screen.visibleFrame
        let area = CGRect(x: vf.minX, y: main.frame.maxY - vf.maxY, width: vf.width, height: vf.height)
        let cols = 64, rows = 40
        var covered = [Bool](repeating: false, count: cols * rows)
        let me = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0, (w[kCGWindowOwnerPID as String] as? Int32) != me,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.5,
                  let b = w[kCGWindowBounds as String] as? [String: Any], let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { continue }
            let hit = r.intersection(area)
            if hit.isNull || hit.width < 40 || hit.height < 40 { continue }
            let c0 = max(0, Int((hit.minX - area.minX) / area.width * Double(cols)))
            let c1 = min(cols - 1, Int(ceil((hit.maxX - area.minX) / area.width * Double(cols))) - 1)
            let r0 = max(0, Int((hit.minY - area.minY) / area.height * Double(rows)))
            let r1 = min(rows - 1, Int(ceil((hit.maxY - area.minY) / area.height * Double(rows))) - 1)
            if c0 > c1 || r0 > r1 { continue }
            for rr in r0...r1 { for cc in c0...c1 { covered[rr * cols + cc] = true } }
        }
        return Double(covered.filter { $0 }.count) / Double(cols * rows)
    }
}
