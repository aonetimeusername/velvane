import Foundation

/// What is on the desktop: a bundled wallpaper, or the user's own video or picture.
struct WallpaperChoice: Codable, Equatable {
    enum Kind: String, Codable { case bundled, video, image }
    var kind: Kind = .bundled
    /// Bundled wallpaper id, or a file name in the media folder.
    var value: String = "vortex"
    /// Still pictures drift slowly (a gentle zoom and pan) so they feel alive.
    var motion: Bool = true
}

/// A live tile: pictures that change in turn with a short flash, drawn by the engine under the widgets.
struct TileCard: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var name: String = "Tile"
    /// Top-left corner in desktop points (from the top-left of the main screen) and side length.
    var x: Double = 16
    var y: Double = 595
    var size: Double = 164
    /// File names in the media folder, or `set:<name>` for a bundled set.
    var pictures: [String] = ["set:opart"]
    var interval: Double = 0.25
    var flash: Double = 0.75
    var flashLength: Double = 0.07
    var flashColor: String = "black"
    var punch: Double = 0.035
    var corner: Double = 22
}

struct IslandSettings: Codable, Equatable {
    var enabled: Bool = true
    /// Keep a small island when nothing plays (otherwise it hides in the notch).
    var showWhenIdle: Bool = false
    /// Open on hover; otherwise a click opens it (a click always does).
    var expandOnHover: Bool = true
    /// What the small island shows when nothing plays: a dot, or the date and the time.
    var idleStyle: IdleStyle = .clock
    /// Show the title under the notch for a moment when a track starts.
    var peekNewTrack: Bool = true
    /// Go back into the notch after the music has been paused this many seconds (0: stay out).
    var hideWhenPausedAfter: Double = 60
    var spotify: Bool = true
    var appleMusic: Bool = true
    /// The bars move with the sound itself (macOS asks once to let Velvane hear the player); otherwise they move
    /// by themselves.
    var liveBars: Bool = false
    /// The bars take a colour from the cover (white for grey covers).
    var coverColours: Bool = true
    var speed: Speed = .normal
    /// A tap on a Force Touch trackpad when the island opens.
    var haptics: Bool = true
    /// Show the charge when the Mac is plugged in, and warn at 20 % and 10 % on battery.
    var charging: Bool = true
    /// A countdown timer in the open island (the timer icon at its top left).
    var timer: Bool = true
    /// Today's next events in the open island (reads the Mac's calendars once the person allows it).
    var calendar: Bool = true
    /// Announce an event this many minutes before it starts (0: never).
    var meetingAlert: Double = 5
    /// A mirror page in the open island (the camera, on only while you look and only after a click).
    var mirror: Bool = false
    /// A shelf in the open island: files dragged onto the notch wait there until they're dragged out again.
    var shelf: Bool = true
    /// A Siri button beside the notch in the open island (off unless asked for: the row stays quiet).
    var siri: Bool = false
    /// Battery level in the top right corner of the open island.
    var batteryInOpen: Bool = true
    /// Fade the island out while a full-screen app is in front.
    var hideInFullScreen: Bool = false

    enum IdleStyle: String, Codable, CaseIterable { case dot, clock }
    enum Speed: String, Codable, CaseIterable { case calm, normal, snappy }
}

struct VelvaneConfig: Codable, Equatable {
    var wallpaperEnabled = true
    var wallpaper = WallpaperChoice()
    var pauseWhenCovered = true
    var pauseOnBattery = false
    var pauseInLowPower = true
    var island = IslandSettings()
    var tiles: [TileCard] = []
    /// Things Velvane draws on the desktop itself: clocks, words, pictures, stickers, videos (DeskItem).
    var items: [DeskItem] = []
    /// The label widgets' wordmark, and the line under it on the calendar (empty: the month's name).
    var labelText = ""
    var labelLine = ""
    /// Widget photo slots: file names in the media folder.
    var photos: [String] = []
    var onboarded = false

    init() {}

    enum CodingKeys: String, CodingKey {
        case wallpaperEnabled, wallpaper, pauseWhenCovered, pauseOnBattery, pauseInLowPower, island, tiles, items, labelText, labelLine, photos, onboarded
    }

    /// Tolerant: missing or unreadable keys keep their defaults, so old config files always load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = VelvaneConfig()
        func v<T: Decodable>(_ k: CodingKeys, _ def: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? def }
        wallpaperEnabled = v(.wallpaperEnabled, d.wallpaperEnabled)
        wallpaper = v(.wallpaper, d.wallpaper)
        pauseWhenCovered = v(.pauseWhenCovered, d.pauseWhenCovered)
        pauseOnBattery = v(.pauseOnBattery, d.pauseOnBattery)
        pauseInLowPower = v(.pauseInLowPower, d.pauseInLowPower)
        island = v(.island, d.island)
        tiles = v(.tiles, d.tiles)
        items = v(.items, d.items)
        labelText = v(.labelText, d.labelText)
        labelLine = v(.labelLine, d.labelLine)
        photos = v(.photos, d.photos)
        onboarded = v(.onboarded, d.onboarded)
    }

    static func load(from url: URL = AppGroup.configURL) -> VelvaneConfig {
        guard let data = try? Data(contentsOf: url), let cfg = try? JSONDecoder().decode(VelvaneConfig.self, from: data) else { return VelvaneConfig() }
        return cfg
    }

    func save(to url: URL = AppGroup.configURL) throws {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(self).write(to: url, options: .atomic)
    }
}

// MARK: - Tolerant decoding of the nested settings
//
// A missing or unreadable key keeps its default instead of throwing away the whole object: a config written by
// an older or newer version, or edited by hand, must not turn the island back on or reset a tile.

extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T { ((try? decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback }
}

extension WallpaperChoice {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self), d = WallpaperChoice()
        kind = c.value(.kind, d.kind); value = c.value(.value, d.value); motion = c.value(.motion, d.motion)
    }
}

extension TileCard {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self), d = TileCard()
        id = c.value(.id, d.id); name = c.value(.name, d.name)
        x = c.value(.x, d.x); y = c.value(.y, d.y); size = c.value(.size, d.size)
        pictures = c.value(.pictures, d.pictures); interval = c.value(.interval, d.interval)
        flash = c.value(.flash, d.flash); flashLength = c.value(.flashLength, d.flashLength); flashColor = c.value(.flashColor, d.flashColor)
        punch = c.value(.punch, d.punch); corner = c.value(.corner, d.corner)
    }
}

extension IslandSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self), d = IslandSettings()
        enabled = c.value(.enabled, d.enabled); showWhenIdle = c.value(.showWhenIdle, d.showWhenIdle); expandOnHover = c.value(.expandOnHover, d.expandOnHover)
        idleStyle = c.value(.idleStyle, d.idleStyle); peekNewTrack = c.value(.peekNewTrack, d.peekNewTrack)
        hideWhenPausedAfter = c.value(.hideWhenPausedAfter, d.hideWhenPausedAfter)
        spotify = c.value(.spotify, d.spotify); appleMusic = c.value(.appleMusic, d.appleMusic); coverColours = c.value(.coverColours, d.coverColours)
        liveBars = c.value(.liveBars, d.liveBars)
        speed = c.value(.speed, d.speed); haptics = c.value(.haptics, d.haptics); charging = c.value(.charging, d.charging)
        timer = c.value(.timer, d.timer); shelf = c.value(.shelf, d.shelf); mirror = c.value(.mirror, d.mirror);
        calendar = c.value(.calendar, d.calendar); meetingAlert = c.value(.meetingAlert, d.meetingAlert); batteryInOpen = c.value(.batteryInOpen, d.batteryInOpen); siri = c.value(.siri, d.siri); hideInFullScreen = c.value(.hideInFullScreen, d.hideInFullScreen)
    }
}
