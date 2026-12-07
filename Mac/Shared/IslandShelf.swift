import AppKit
import UniformTypeIdentifiers

/// A file waiting on the island's shelf: dropped on the notch, then dragged out wherever it's needed or sent with
/// AirDrop. The shelf keeps a reference to the file, never a copy.
struct IslandShelfFile: Identifiable {
    var url: URL
    var icon: CGImage?
    var id: String { url.path }
    var name: String { url.lastPathComponent }
}

enum IslandShelf {
    static let limit = 12
    static var storeURL: URL { AppGroup.container.appendingPathComponent("shelf.json") }

    /// New files go to the end; a file that is already there moves to the end; past the limit the oldest leave.
    static func adding(_ new: [URL], to list: [URL], limit: Int = limit) -> [URL] {
        var out = list
        for u in new.map(\.standardizedFileURL) {
            out.removeAll { $0.standardizedFileURL == u }
            out.append(u)
        }
        return Array(out.suffix(limit))
    }

    /// The shelf as it was left, without files that have since been deleted or moved away.
    static func load(from url: URL = storeURL) -> [URL] {
        guard let data = try? Data(contentsOf: url), let paths = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func save(_ urls: [URL], to url: URL = storeURL) {
        guard let data = try? JSONEncoder().encode(urls.map(\.path)) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// A picture shows itself; anything else shows the icon Finder shows for it.
    static func icon(for url: URL, size: Int = 96) -> CGImage? {
        if let t = UTType(filenameExtension: url.pathExtension), t.conforms(to: .image),
           let img = ImageLoader.cgImage(url, maxPixel: size) { return img }
        var r = CGRect(x: 0, y: 0, width: size, height: size)
        return NSWorkspace.shared.icon(forFile: url.path).cgImage(forProposedRect: &r, context: nil, hints: nil)
    }

    /// How many file tiles fit in a row of this width (tiles are 64 wide with 8 between them).
    static func columns(width: CGFloat) -> Int { max(1, Int((width + 8) / 72)) }
}
