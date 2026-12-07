#!/bin/bash
# install-local.sh — builds Velvane (Release) with your Config/Local.xcconfig and installs it as the one copy in
# /Applications: quits the running engine, replaces /Applications/Velvane.app, keeps only that copy registered
# with macOS (build folders unregistered, so the widget gallery and Login Items show one Velvane), starts the
# engine at login from it, and starts it now in the background.
#
#   tools/install-local.sh            build, then install
#   tools/install-local.sh --no-build install the last Release build
set -u
cd "$(git rev-parse --show-toplevel)" || exit 2
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
SRC=build/release/Build/Products/Release/Velvane.app
DST=/Applications/Velvane.app
if [ "${1:-}" != "--no-build" ]; then
  mkdir -p build
  if ! xcodebuild -project Velvane.xcodeproj -scheme Velvane -configuration Release -derivedDataPath build/release build > build/install-local.log 2>&1; then
    echo "build failed, see build/install-local.log"; exit 1
  fi
  echo "built"
fi
[ -d "$SRC" ] || { echo "no Release build at $SRC"; exit 1; }
new_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$SRC/Contents/Info.plist")
if [ -d "$DST" ]; then
  old_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$DST/Contents/Info.plist" 2>/dev/null)
  if [ "$old_id" != "$new_id" ]; then
    echo "$DST is another app ($old_id), not this build ($new_id): move it away first"; exit 1
  fi
fi
prefix=$(/usr/libexec/PlistBuddy -c 'Print :VelvaneBundlePrefix' "$SRC/Contents/Library/LoginItems/VelvaneEngine.app/Contents/Info.plist")
# quit the running engine (the app's own signal) and the app, wait for both
swift - "$prefix" <<'SW'
import AppKit
let prefix = CommandLine.arguments[1]
let ids = [prefix, prefix + ".engine"]
let running = NSWorkspace.shared.runningApplications.filter { ids.contains($0.bundleIdentifier ?? "") }
DistributedNotificationCenter.default().postNotificationName(.init(prefix + ".quit"), object: nil, deliverImmediately: true)
running.filter { $0.bundleIdentifier == prefix }.forEach { $0.terminate() }
let deadline = Date().addingTimeInterval(8)
while Date() < deadline, running.contains(where: { !$0.isTerminated }) { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
print(running.allSatisfy { $0.isTerminated } ? "stopped the running copy" : "something is still running")
SW
# the same app under its old name (before it was called Velvane): to the Trash, unregistered, so one copy is left
OLD=/Applications/Vitrina.app
if [ -d "$OLD" ] && [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$OLD/Contents/Info.plist" 2>/dev/null)" = "$new_id" ]; then
  pluginkit -r "$OLD/Contents/PlugIns/VitrinaWidgets.appex" 2>/dev/null
  for b in "$OLD/Contents/PlugIns/VitrinaWidgets.appex" "$OLD/Contents/Library/LoginItems/VitrinaEngine.app" "$OLD"; do "$LSREG" -u "$b" 2>/dev/null; done
  swift -e 'import Foundation; do { try FileManager.default.trashItem(at: URL(fileURLWithPath: "/Applications/Vitrina.app"), resultingItemURL: nil); print("moved the old Vitrina.app to the Trash") } catch { print("couldn'"'"'t move the old Vitrina.app to the Trash: \(error.localizedDescription)") }'
fi
ditto "$SRC" "$DST.new" && rm -rf "$DST" && mv "$DST.new" "$DST" || { echo "copy to $DST failed"; exit 1; }
echo "installed $DST"
# one registration: unregister the build folders, register the installed copy and its widgets
for app in build/*/Build/Products/*/Velvane.app build/*/*/Build/Products/*/Velvane.app; do
  [ -d "$app" ] || continue
  pluginkit -r "$app/Contents/PlugIns/VelvaneWidgets.appex" 2>/dev/null
  for b in "$app/Contents/PlugIns/VelvaneWidgets.appex" "$app/Contents/Library/LoginItems/VelvaneEngine.app" "$app"; do
    "$LSREG" -u "$b" 2>/dev/null
  done
done
for engine in build/*/Build/Products/*/VelvaneEngine.app build/*/*/Build/Products/*/VelvaneEngine.app; do [ -d "$engine" ] && "$LSREG" -u "$engine" 2>/dev/null; done
"$LSREG" -f "$DST"
pluginkit -a "$DST/Contents/PlugIns/VelvaneWidgets.appex" 2>/dev/null
"$DST/Contents/MacOS/Velvane" --login-item on
open -g "$DST/Contents/Library/LoginItems/VelvaneEngine.app" && echo "engine started"
