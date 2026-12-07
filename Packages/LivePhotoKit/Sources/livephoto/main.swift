// livephoto — Live Photos that also move as an iPhone Lock Screen wallpaper.
//
//   livephoto loop  still.png loop.mp4 out/Name   [--key 1.5] [--duration 3]   rendered seamless loop, still = frame 0
//   livephoto video clip.mov out/Name             [--start 0] [--aspect 1320x2868] [--focus 0.5] [--key 1.5] [--duration 3]
//   livephoto check Name.heic Name.mov
import Foundation
import LivePhotoKit

let usage = """
usage: livephoto loop  still.png loop.mp4 out/Name [--key 1.5] [--duration 3]
       livephoto video clip.mov out/Name [--start 0] [--aspect 1320x2868] [--focus 0.5] [--key 1.5] [--duration 3]
       livephoto check Name.heic Name.mov
"""

var args = Array(CommandLine.arguments.dropFirst())
func value(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]; args.removeSubrange(i...i + 1); return v
}

func report(_ r: LivePhotoReport) -> Int32 {
    r.lines.forEach { print($0) }
    if r.ok { print("OK: the Lock Screen layout is right") } else { print("PROBLEMS:\n- " + r.problems.joined(separator: "\n- ")) }
    return r.ok ? 0 : 2
}

let done = DispatchSemaphore(value: 0)
var status: Int32 = 0
Task {
    defer { done.signal() }
    guard let cmd = args.first else { print(usage); status = 1; return }
    args.removeFirst()
    var o = LivePhotoOptions()
    if let k = value("--key").flatMap(Double.init) { o.keyTime = k }
    if let d = value("--duration").flatMap(Double.init) { o.duration = d }
    do {
        switch cmd {
        case "check":
            guard args.count == 2 else { print(usage); status = 1; return }
            status = report(await LivePhotoChecker.check(photo: URL(fileURLWithPath: args[0]), movie: URL(fileURLWithPath: args[1])))
        case "loop":
            guard args.count == 3 else { print(usage); status = 1; return }
            let lp = try await LivePhotoMaker.fromLoop(still: URL(fileURLWithPath: args[0]), loop: URL(fileURLWithPath: args[1]),
                                                       to: URL(fileURLWithPath: args[2]), options: o)
            print("wrote \(lp.photoURL.path) + \(lp.movieURL.lastPathComponent)")
            status = report(await LivePhotoChecker.check(photo: lp.photoURL, movie: lp.movieURL))
        case "video":
            let start = value("--start").flatMap(Double.init) ?? 0
            let focus = value("--focus").flatMap(Double.init) ?? 0.5
            var aspect = 1320.0 / 2868.0
            if let a = value("--aspect") {
                let p = a.split(separator: "x").compactMap { Double($0) }
                guard p.count == 2, p[1] > 0 else { print("--aspect needs WxH, e.g. 1320x2868"); status = 1; return }
                aspect = p[0] / p[1]
            }
            guard args.count == 2 else { print(usage); status = 1; return }
            let lp = try await LivePhotoMaker.fromVideo(URL(fileURLWithPath: args[0]), start: start, aspect: aspect, focusX: focus,
                                                        to: URL(fileURLWithPath: args[1]), options: o)
            print("wrote \(lp.photoURL.path) + \(lp.movieURL.lastPathComponent)")
            status = report(await LivePhotoChecker.check(photo: lp.photoURL, movie: lp.movieURL))
        default:
            print(usage); status = 1
        }
    } catch {
        print("livephoto: \(error.localizedDescription)"); status = 1
    }
}
done.wait()
exit(status)
