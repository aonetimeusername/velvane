# Privacy

Velvane has no accounts, no analytics and no crash reporting. Everything below happens on your Mac, and only for the parts you switch on.

**Updates.** Once a day Velvane asks GitHub whether a newer release exists (`https://api.github.com/repos/aonetimeusername/velvane/releases/latest`). That request is all it sends; installing a new version is up to you. Switch it off in Settings.

**Music.** While the engine runs it listens to the playback notifications Spotify and Music broadcast to every app on your Mac (track name, artist, album, position). To show a cover it makes one request per track:

- Spotify tracks: `https://open.spotify.com/oembed?url=https://open.spotify.com/track/<id>`, which sends Spotify the track ID.
- Music tracks: `https://itunes.apple.com/search?term=<artist> <album>&entity=album`, which sends Apple the artist and album name.

Play, pause, skip and jump send an Apple Event to Spotify or Music only when you press the button; macOS asks you once per player.

**Bars that follow the sound** (off unless you switch it on). Velvane listens to the sound of Spotify or Music through a Core Audio tap, which macOS asks you to allow. Each short block of sound becomes four bar heights and is dropped at once. Nothing is recorded, stored or sent.

**Calendar** (off unless you switch it on). After you allow it, Velvane reads today's and tomorrow's events from the calendars on your Mac to show them in the island and remind you before they start. It reads nothing else and sends nothing.

**Mirror** (off unless you switch it on). The island's mirror turns on the Mac's camera only when you press its button and turns it off as soon as you leave the page. The picture is shown and never saved.

**Shelf.** Files you drop on the notch stay where they are; the shelf keeps a list of their paths in Velvane's folder. AirDrop is macOS's own.

**Desktop widgets.** To show where your macOS widgets sit and to move Velvane's widgets, the Desk reads (and, when you move one of Velvane's widgets, rewrites) the widget layout macOS keeps for Notification Center. A copy of the layout is saved before every change. macOS only lets an app read that layout with Full Disk Access; without it the Desk simply doesn't show the widgets.

**Changes to macOS.** "Hide desktop icons" and "Analog clock in the menu bar" change those two macOS settings when you switch them on and put back exactly what was there before when you switch them off.

**Your pictures.** Wallpapers, photos, cut-out photos and videos you add are copied into Velvane's folder on your Mac. Cut-outs are made on the device. Nothing is uploaded.

**Other apps' live activities.** Apps can send the island a short status (a game starting, a download) as a local notification on your Mac; see [docs/ISLAND-ACTIVITIES.md](docs/ISLAND-ACTIVITIES.md). Nothing leaves the Mac.

**On the iPhone** the companion app asks to add to your photo library (it never reads it) and saves the Live Photos you choose. Videos you pick are processed on the device.
