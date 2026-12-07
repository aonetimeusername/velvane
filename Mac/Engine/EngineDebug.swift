import AppKit

/// `VelvaneEngine --hidden-check`: every engine window goes to the lowest window level, under the system's desktop
/// picture. Nobody sees them, but the window server still draws them, so `tools/engine-check.sh` can capture the
/// real wallpaper, tiles and island by window number.
enum EngineDebug {
    static let hidden = CommandLine.arguments.contains("--hidden-check")
    static var hiddenLevel: NSWindow.Level { .init(rawValue: Int(CGWindowLevelForKey(.minimumWindow))) }

    /// Prints this process's windows as `<stage> window <number> <title> <width>x<height>` lines.
    static func reportWindows(_ stage: String) {
        let me = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in list where (w[kCGWindowOwnerPID as String] as? Int32) == me {
            guard let n = w[kCGWindowNumber as String] as? Int, let b = w[kCGWindowBounds as String] as? [String: Any],
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary), r.width > 1 else { continue }
            let title = (w[kCGWindowName as String] as? String ?? "").replacingOccurrences(of: " ", with: "_")
            print("\(stage) window \(n) \(title.isEmpty ? "untitled" : title) \(Int(r.width))x\(Int(r.height)) at \(Int(r.minX)),\(Int(r.minY))")
        }
        fflush(stdout)
    }
}
