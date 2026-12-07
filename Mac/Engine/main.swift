import AppKit

// VelvaneEngine: the background part of Velvane (no Dock icon). It draws the live wallpaper and the live tiles
// under the desktop widgets, runs the island in the notch and watches what plays in Spotify and Music.
let app = NSApplication.shared
let delegate = EngineApp()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
