# Velvane

Velvane dresses your Mac. A live wallpaper under your windows, a black island in the MacBook notch that plays your music and holds your files, and things of your own on the desk: a clock in Didot, a line of words in a frame, a cut-out photo, a looping video. You arrange it all in a window that is your desktop in miniature.

**[Download Velvane](https://github.com/aonetimeusername/velvane/releases/latest/download/Velvane.dmg)** · macOS 15 or later · free, MIT · [Читать по-русски](README.ru.md)

<p align="center"><img src="docs/screenshots/app-desk.jpg" alt="Velvane: the desk in miniature, with its own menu bar" width="100%"></p>

## The window is your desk

Velvane's window shows your desktop at a smaller scale, with your wallpaper, your widgets and everything Velvane draws, in the same places. Click a thing and its settings open on a tag beside it; drag it to move it, drag its corner to resize it; drop a picture on it to replace it. The bar along the top is the miniature's menu bar: **Wallpaper**, **Island** and **Add** open from it, and **Settings** sits where your clock is.

<p align="center"><img src="docs/screenshots/app-tag.jpg" alt="Words on the desk with their tag open" width="100%"></p>

## What you can put on the desk

| | |
|---|---|
| **Clock** | Any of eleven fonts that come with macOS, 12- or 24-hour, with or without seconds and the date. |
| **Words** | Your own line, in any of the same fonts, in white, black, polished silver or any colour, with letter spacing, capitals, a soft glow, and a frame: a line, a double line, rounded, a pill, corner marks, or a sewn-in label. |
| **Picture, cut-out photo, video** | Your own files. A cut-out photo is a photo with the subject cut out, on your Mac. Pictures and videos can have a white border, an instant-photo frame or a shadow, and can be black and white. |
| **Calendar, Now playing** | The month with today circled, and what Spotify or Music is playing. |
| **Slideshow** | A square that flicks through a set of pictures with a short black or white flash. |
| **macOS widgets** | Velvane's own (calendar, clock, picture, now playing) placed for you in Notification Center's widget layer. |

Everything goes anywhere, at any size, as many times as you like.

<p align="center"><img src="docs/screenshots/app-add.jpg" alt="The Add panel" width="100%"></p>

## Live wallpaper

Twelve loops ship with the app (Vortex, Nebula, Aurora, Ink, Eclipse, Night Clouds, Liquid Chrome, Silk, Dunes, Moonlit Sea, Mountain Mist, Night Rain), or use your own video or picture; pictures can drift slowly so they don't feel frozen. Point at one in the Wallpaper panel and the miniature shows it before you choose. The wallpaper plays on every display and Space, and stops when windows cover the desktop, in Low Power Mode, and on battery if you want.

<p align="center"><img src="docs/live-wallpaper.gif" alt="Moonlit Sea, one of the live wallpapers" width="70%"></p>

## The island

A black island grows out of the notch when Spotify or Apple Music plays: the cover on the left, bars on the right that can follow the actual sound. Point at it and it opens like the one on iPhone: title, artist, a scrubber with the time left, and the controls.

<p align="center"><img src="docs/island.gif" alt="The island: music starts, it opens on hover, pause, next track, music stops" width="70%"></p>

In the top corner it keeps the time; point there and the pages come in:

- **Shelf.** Drag files onto the notch and they wait in the island. Drag them out wherever you need them, open them, or send them all with AirDrop.
- **Calendar.** Today's next events, a **Join** button for Zoom, Meet, Teams and FaceTime calls, and a word under the notch a few minutes before each event.
- **Timer.** Counts down beside the notch and chimes.
- **Mirror.** The Mac's camera, on only while the page shows.

Swipe sideways with two fingers to turn the pages, down on the small island to open it, up to close it. It also shows the charge when you plug in and warns on low battery. Other apps can show their own live activities in it, a game starting or a download, through an [open format](docs/ISLAND-ACTIVITIES.md); [Uncork](https://uncorkmac.com/en/?src=velvane-readme-island) already does. Macs without a notch get a pill at the top of the screen.

<p align="center"><img src="docs/screenshots/app-island.jpg" alt="The island in close-up with its settings" width="100%"></p>

## Small changes to macOS

In **Settings**, Velvane can hide the icons on your desktop and put an analog clock in the menu bar. Each is changed only when you switch it on, and switching it off puts back what was there before. For the battery in the menu bar, Velvane opens macOS's own Menu Bar settings, since the island already shows the charge.

## Install

1. [Download Velvane.dmg](https://github.com/aonetimeusername/velvane/releases/latest/download/Velvane.dmg), open it and drag Velvane into Applications.
2. Open Velvane. The first time, a welcome screen opens over the wallpaper. **Begin** starts the wallpaper and the island, sets out a clock and two slideshows you can move or remove, and, if you leave those two ticked, hides the desktop icons and puts an analog clock in the menu bar.

The app is signed with a Developer ID and notarized by Apple. Nothing needs a permission to start with; macOS asks only when you switch on the part that needs it:

| Permission | For |
|---|---|
| Automation (Spotify, Music) | Play, pause and skip from the island. Asked the first time you press a button. |
| System Audio Recording | Bars that follow the sound. The sound becomes four bar heights in memory and is dropped. |
| Calendars | The calendar page and reminders. |
| Camera | The mirror, while you look at it. |
| Full Disk Access | Showing and moving your macOS widgets in the window. macOS keeps their layout private otherwise; everything else works without it. |

Velvane makes no network requests except the cover art for the playing track and one check a day for a newer release, which you can switch off. Details in [PRIVACY.md](PRIVACY.md).

## Tested on

A 14-inch MacBook Pro with M3 Pro on macOS 27.0.1. The download is a universal app, but we haven't tried it on an Intel Mac. If something doesn't work, please open an issue.

## What it can't do

- The island only knows Spotify and Apple Music; browsers and other players don't tell other apps what they play.
- Answering calls and accepting AirDrop from the island, as on the new MacBook Pro, aren't open to apps other than Apple's.
- Showing the desktop (the gesture or the shortcut) reveals hidden desktop icons. That's macOS.
- macOS widgets can't animate. Velvane's own things on the desk can, because Velvane draws them.

## Build it yourself

Xcode 27 or later. Copy `Config/Local.example.xcconfig` to `Config/Local.xcconfig` and put your team in it (without a team the app runs, but widgets and the shared folder need one), then:

```
xcodegen generate
xcodebuild -scheme Velvane -configuration Release
```

`tools/verify.sh` builds and tests everything the way CI does. The `iOS/` folder has a small iPhone companion with live wallpapers for the Lock Screen; it builds from source and isn't in the release.

## Also by the author

- [Uncork](https://uncorkmac.com/en/?src=velvane-readme-footer): Windows games on your Mac.
- [Thrum](https://github.com/aonetimeusername/thrum): haptic feedback for your MacBook's trackpad.

MIT License. Made by [NAZAROFF.STUDIO](https://nazaroff.studio).
