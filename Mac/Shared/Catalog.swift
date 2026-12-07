import Foundation

/// A wallpaper that ships with the app (Resources/Wallpapers/manifest.json).
struct WallpaperItem: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var still: String
    var loop: String?
    var credit: String?
}

/// A bundled picture set for live tiles (Resources/Wallpapers/sets/<name>/).
struct PictureSet: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var pictures: [String]
}

struct Manifest: Codable {
    var wallpapers: [WallpaperItem]
    var sets: [PictureSet]
}

enum Catalog {
    /// The Velvane.app bundle, also from inside the engine (Contents/Library/LoginItems) and the widgets (Contents/PlugIns).
    static var hostBundle: Bundle {
        let p = Bundle.main.bundlePath
        if let r = p.range(of: ".app/Contents/"), let b = Bundle(path: String(p[..<r.lowerBound]) + ".app") { return b }
        return Bundle.main
    }

    static var folder: URL? { hostBundle.resourceURL?.appendingPathComponent("Wallpapers", isDirectory: true) }

    static func manifest() -> Manifest {
        guard let url = folder?.appendingPathComponent("manifest.json"), let data = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode(Manifest.self, from: data) else { return Manifest(wallpapers: [], sets: []) }
        return m
    }

    static func file(_ name: String) -> URL? {
        guard let u = folder?.appendingPathComponent(name), FileManager.default.fileExists(atPath: u.path) else { return nil }
        return u
    }

    /// Picture files for a tile: `set:<name>` expands to the bundled set, other names are media files.
    static func tilePictures(_ names: [String]) -> [URL] {
        let sets = manifest().sets
        return names.flatMap { n -> [URL] in
            if n.hasPrefix("set:"), let s = sets.first(where: { $0.id == String(n.dropFirst(4)) }) {
                return s.pictures.compactMap { file("sets/\(s.id)/\($0)") }
            }
            let u = AppGroup.mediaFolder.appendingPathComponent(n)
            return FileManager.default.fileExists(atPath: u.path) ? [u] : []
        }
    }
}
