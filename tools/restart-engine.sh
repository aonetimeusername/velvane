#!/bin/bash
# restart-engine.sh — rebuilds the Debug app and restarts the engine from it, so a running island picks up new
# code. The running engine gets the app's own quit signal; the new one opens in the background (no window, no
# focus change), with a few retries while macOS lets go of the old one. Prints the island window at the end.
#
#   tools/restart-engine.sh              build, then restart
#   tools/restart-engine.sh --no-build   restart only
set -u
cd "$(git rev-parse --show-toplevel)" || exit 2
APP=build/mac/Build/Products/Debug/Velvane.app
ENG="$APP/Contents/Library/LoginItems/VelvaneEngine.app"
if [ "${1:-}" != "--no-build" ]; then
  mkdir -p build
  if ! xcodebuild -project Velvane.xcodeproj -scheme Velvane -configuration Debug -derivedDataPath build/mac build > build/restart-engine.log 2>&1; then
    echo "build failed, see build/restart-engine.log"; exit 1
  fi
  echo "built"
fi
[ -d "$ENG" ] || { echo "no engine at $ENG (build first)"; exit 1; }
prefix=$(/usr/libexec/PlistBuddy -c 'Print :VelvaneBundlePrefix' "$ENG/Contents/Info.plist") || exit 1
swift - "$prefix" "$PWD/$ENG" <<'EOF'
import AppKit
let prefix = CommandLine.arguments[1], engineURL = URL(fileURLWithPath: CommandLine.arguments[2])
let id = prefix + ".engine"
func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

let old = NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == id }
if old.isEmpty { print("engine was not running") } else {
    DistributedNotificationCenter.default().postNotificationName(.init(prefix + ".quit"), object: nil, deliverImmediately: true)
    let deadline = Date().addingTimeInterval(6)
    while Date() < deadline, old.contains(where: { !$0.isTerminated }) { spin(0.1) }
    print(old.allSatisfy { $0.isTerminated } ? "old engine quit" : "old engine still running after 6 s")
}
var started: NSRunningApplication?
for attempt in 1...6 where started == nil {
    let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = false
    var done = false
    NSWorkspace.shared.openApplication(at: engineURL, configuration: cfg) { app, err in
        started = app
        if err != nil && attempt == 6 { print("could not start the engine: \(err!.localizedDescription)") }
        done = true
    }
    while !done { spin(0.05) }
    if started == nil { spin(0.7) }
}
guard let app = started else { exit(1) }
spin(1.5)
let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
let island = list.first { ($0[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier && ($0[kCGWindowName as String] as? String) == "Velvane Island" }
    ?? list.first { ($0[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier && ($0[kCGWindowLayer as String] as? Int) == 25 }
if let w = island, let b = w[kCGWindowBounds as String] as? [String: CGFloat] {
    print("engine \(app.processIdentifier) started; island \(Int(b["Width"] ?? 0))x\(Int(b["Height"] ?? 0)) at \(Int(b["X"] ?? 0)),\(Int(b["Y"] ?? 0)), on screen: \((w[kCGWindowIsOnscreen as String] as? Bool) == true)")
} else {
    print("engine \(app.processIdentifier) started; no island window (island off in settings?)")
}
EOF
