# Contributing

Bug reports with steps and the macOS version help most. For the island, say which player you use and paste what `log stream --predicate 'process == "VelvaneEngine"'` prints when it goes wrong.

## Setup

```bash
brew install xcodegen
cp Config/Local.example.xcconfig Config/Local.xcconfig   # your team and bundle prefix
xcodegen
```

`Config/Local.xcconfig` is ignored by git; please don't commit team IDs or bundle IDs.

## Before a pull request

`tools/verify.sh` runs the same steps as CI and prints one line per step (full logs in `build/verify/`):

- `kit`: `swift test` in `Packages/LivePhotoKit`
- `mac`: the Mac app and its tests, unsigned
- `ios`: the iPhone app for the simulator, unsigned
- `public`: `tools/check-public.sh` (brands, personal strings, files over 20 MB)

`tools/install-local.sh` builds Velvane with your `Config/Local.xcconfig` and installs it as the one copy in /Applications (the build folders are unregistered, so the widget gallery and Login Items show a single Velvane), with the engine starting at login. `tools/restart-engine.sh` instead restarts the engine from the Debug build, for quick changes without installing.

`tools/release.sh` makes the build people download (universal, notarized, in a disk image); it needs a Developer ID and a notarytool profile.

`tools/verify.sh mac` runs one step. If you changed a screen, refresh its screenshot with `Velvane --render-screens docs/screenshots`; it draws every screen off screen and doesn't touch your settings. If you changed the island, `Velvane --island-preview island.mp4 sheet.png` renders its whole run (music starts, hover, pause, next track, music stops) at 60 fps with the engine's springs, plus a contact sheet of the key moments; `Velvane --island-states states.png` draws every state side by side (music, peeks, timer, battery, idle, the open pages).

## Artwork

Only original or properly licensed artwork, with a credit line in `Content/Wallpapers/manifest.json`; the catalog test fails without one. No brand logos, celebrities or characters.
