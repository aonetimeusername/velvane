import LivePhotoKit
import Photos
import UIKit

/// Simulator check: `-selftest` saves the first bundled wallpaper, `-selftest -maketest` also makes one from a
/// bundled loop through the video path, and both report whether Photos sees a Live Photo (Documents/selftest.txt).
enum SelfTest {
    @MainActor
    static func run(make: Bool) async {
        var lines: [String] = []
        func newest() -> String {
            let o = PHFetchOptions(); o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]; o.fetchLimit = 1
            guard let a = PHAsset.fetchAssets(with: .image, options: o).firstObject else { return "none" }
            return "\(a.pixelWidth)x\(a.pixelHeight), live: \(a.mediaSubtypes.contains(.photoLive))"
        }
        if let w = PhoneCatalog.all.first, let p = w.photoURL, let m = w.movieURL {
            do { try await Saver.saveLivePhoto(photo: p, movie: m); lines.append("bundled \(w.id): saved, newest \(newest())") }
            catch { lines.append("bundled: \(error.localizedDescription)") }
        }
        if make, let src = PhoneCatalog.all.first?.previewURL {
            do {
                let base = FileManager.default.temporaryDirectory.appendingPathComponent("selftest-\(UUID().uuidString)")
                let lp = try await LivePhotoMaker.fromVideo(src, start: 0, aspect: 1320.0 / 2868.0, stillLongSide: 1434, to: base)
                let r = await LivePhotoChecker.check(photo: lp.photoURL, movie: lp.movieURL)
                try await Saver.saveLivePhoto(photo: lp.photoURL, movie: lp.movieURL)
                lines.append("from video: check \(r.ok ? "OK" : r.problems.joined(separator: "; ")), newest \(newest())")
            } catch { lines.append("from video: \(error.localizedDescription)") }
        }
        let out = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("selftest.txt")
        try? lines.joined(separator: "\n").write(to: out, atomically: true, encoding: .utf8)
        print(lines.joined(separator: "\n"))
    }
}
