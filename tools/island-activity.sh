#!/bin/bash
# island-activity.sh — sends a live activity to the island (format: docs/ISLAND-ACTIVITIES.md).
#
#   tools/island-activity.sh demo          a 12-second download: start, progress to 100 %, end with an alert
#   tools/island-activity.sh '<json>'      one message, as is
#   tools/island-activity.sh listen        print every message on the channel as it comes (Ctrl-C to stop);
#                                          what the island made of it: /usr/bin/log stream --predicate 'subsystem == "velvane.island"'
#
# The demo uses Finder's bundle id for the icon.
set -u
[ $# -ge 1 ] || { sed -n '2,7p' "$0"; exit 2; }
swift - "$1" <<'EOF'
import Foundation
let channel = Notification.Name("studio.nazaroff.velvane.activity")
func send(_ o: [String: Any]) {
    let json = String(data: try! JSONSerialization.data(withJSONObject: o), encoding: .utf8)!
    DistributedNotificationCenter.default().postNotificationName(channel, object: json, userInfo: nil, deliverImmediately: true)
    print(json)
}
let arg = CommandLine.arguments[1]
if arg == "listen" {
    let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"
    DistributedNotificationCenter.default().addObserver(forName: channel, object: nil, queue: .main) { n in
        print(f.string(from: Date()), n.object as? String ?? "(no JSON in object)")
        fflush(stdout)
    }
    print("listening on \(channel.rawValue)…"); fflush(stdout)
    RunLoop.main.run()
}
if arg != "demo" {
    guard let data = arg.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        print("not JSON: \(arg)"); exit(2)
    }
    send(o); RunLoop.main.run(until: Date().addingTimeInterval(0.3)); exit(0)
}
let base: [String: Any] = ["v": 1, "id": "demo.download.\(Int(Date().timeIntervalSince1970))", "app": "com.apple.finder",
                           "kind": "download", "title": "Starfall"]
func step(_ extra: [String: Any]) { send(base.merging(extra) { $1 }); RunLoop.main.run(until: Date().addingTimeInterval(1)) }
step(["state": "start", "subtitle": "Starting the download", "progress": 0.0, "alert": true])
for i in 1...10 { step(["state": "update", "subtitle": "Downloading", "progress": Double(i) / 10]) }
step(["state": "end", "subtitle": "Downloaded", "progress": 1.0, "alert": true])
EOF
