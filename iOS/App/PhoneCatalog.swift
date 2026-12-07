import Foundation

/// A ready-made live wallpaper: a Lock Screen–ready Live Photo pair and a seamless loop for the preview.
struct PhoneWallpaper: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var photo: String
    var movie: String
    var preview: String

    var photoURL: URL? { PhoneCatalog.url(photo) }
    var movieURL: URL? { PhoneCatalog.url(movie) }
    var previewURL: URL? { PhoneCatalog.url(preview) }
}

enum PhoneCatalog {
    static func url(_ name: String) -> URL? {
        Bundle.main.url(forResource: (name as NSString).deletingPathExtension, withExtension: (name as NSString).pathExtension, subdirectory: "Wallpapers")
    }

    static let all: [PhoneWallpaper] = {
        guard let u = url("manifest.json"), let d = try? Data(contentsOf: u) else { return [] }
        return (try? JSONDecoder().decode([PhoneWallpaper].self, from: d)) ?? []
    }()
}
