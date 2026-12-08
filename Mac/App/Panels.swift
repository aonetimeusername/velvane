import SwiftUI
import UniformTypeIdentifiers

// The panels that drop from the miniature's menu bar, and the island's close-up.

struct WallpaperPanel: View {
    @EnvironmentObject var model: AppModel
    @Binding var preview: URL?
    @State private var hovered: String?
    private static let thumb = CGSize(width: 148, height: 96)
    private let columns = Array(repeating: GridItem(.fixed(thumb.width), spacing: 12), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Heading(hovered ?? currentName)                 // the name of the one under the pointer, else the chosen one
                    .animation(nil, value: hovered)
                Spacer()
                WordButton("Choose from this Mac…") {
                    for u in model.chooseFiles(types: [.movie, .image], multiple: true) { if let n = model.importFile(u) { model.useMedia(n) } }
                }
            }
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                    ForEach(model.manifest.wallpapers) { w in
                        thumb(still: Catalog.file(w.still), name: w.title,
                              current: model.config.wallpaper.kind == .bundled && model.config.wallpaper.value == w.id) {
                            model.config.wallpaper = WallpaperChoice(kind: .bundled, value: w.id, motion: model.config.wallpaper.motion)
                            model.config.wallpaperEnabled = true
                        }
                    }
                    ForEach(model.ownWallpapers, id: \.self) { name in
                        thumb(still: AppGroup.mediaFolder.appendingPathComponent(name), name: (name as NSString).deletingPathExtension,
                              current: model.config.wallpaper.kind != .bundled && model.config.wallpaper.value == name) { model.useMedia(name) }
                            .contextMenu { Button("Delete", role: .destructive) { model.deleteMedia(name) } }
                    }
                }
            }
            .frame(maxHeight: Self.thumb.height * 4 + 12 * 3)   // whole rows: the twelve that come with it, no scrolling
            HStack(spacing: 24) {
                Toggle("Live wallpaper", isOn: $model.config.wallpaperEnabled)
                Toggle("Gentle motion", isOn: $model.config.wallpaper.motion)
            }
            if #available(macOS 15.2, *) {
                PlaygroundButton(onImage: { url in if let n = model.importFile(url) { model.useMedia(n) } }, alwaysShow: model.isPreview)
                    .padding(.horizontal, 8)
            }
        }
        .padding(16)
        .onDisappear { preview = nil }
    }

    private var currentName: String {
        let w = model.config.wallpaper
        if w.kind == .bundled { return model.manifest.wallpapers.first { $0.id == w.value }?.title ?? "Wallpaper" }
        return (w.value as NSString).deletingPathExtension
    }

    /// A wallpaper: the pointer over it shows it on the whole desk, a click keeps it. The chosen one has a white edge.
    private func thumb(still: URL?, name: String, current: Bool, pick: @escaping () -> Void) -> some View {
        PhotoFill(image: Thumbs.image(still, 360)).frame(width: Self.thumb.width, height: Self.thumb.height)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(current ? 1 : 0.12), lineWidth: current ? 1.5 : 1))
            .contentShape(Rectangle())
            .onHover { inside in
                withAnimation(.easeInOut(duration: 0.35)) { preview = inside ? still : nil }
                if inside { hovered = name } else if hovered == name { hovered = nil }
            }
            .onTapGesture { preview = nil; pick() }
            .help(name)
    }
}

struct AddPanel: View {
    @EnvironmentObject var model: AppModel
    @Binding var selection: DeskSelection?
    var close: () -> Void
    private let columns = Array(repeating: GridItem(.fixed(146), spacing: 12), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Heading(pictures.isEmpty ? "On the desk" : "Your pictures")
                Spacer()
                WordButton("Choose from this Mac…") { close(); pick(model.addItemFromMac(.picture)) }
            }
            if !pictures.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(pictures, id: \.self) { name in
                            PhotoFill(image: Thumbs.image(AppGroup.mediaFolder.appendingPathComponent(name), 160)).frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .contentShape(Rectangle())
                                .onTapGesture { pick(model.addItem(.picture, file: name)) }
                        }
                    }
                }
                .frame(height: 64)
                Heading("On the desk").padding(.top, 8)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                specimen("Clock", sample(.clock)) { pick(model.addItem(.clock)) }
                specimen("Words", sample(.text)) { pick(model.addItem(.text)) }
                specimen("Calendar", sample(.calendar)) { pick(model.addItem(.calendar)) }
                specimen("Now playing", sample(.nowPlaying)) { pick(model.addItem(.nowPlaying)) }
                specimen("Picture", image: Thumbs.image(Catalog.file("sets/cosmos/moon.jpg"), 300)) { close(); pick(model.addItemFromMac(.picture)) }
                specimen("Cut-out photo", image: Thumbs.image(Catalog.file("sets/cosmos/saturn.jpg"), 300), sticker: true) {
                    close(); pick(model.addItemFromMac(.sticker))
                }
                specimen("Video", image: Thumbs.image(Catalog.file("sets/nature/sea.jpg"), 300)) { close(); pick(model.addItemFromMac(.video)) }
                specimen("Slideshow", image: Thumbs.image(Catalog.file("sets/nature/dunes.jpg"), 300)) {
                    selection = model.addTile().map { .tile($0) }; close()
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Heading("macOS widgets")
                Text("Velvane's widgets in macOS's own layer: they snap to its grid and don't animate.").font(.system(size: 11)).foregroundStyle(Look.dim)
            }
            .padding(.top, 8)
            HStack(spacing: 0) {
                widgetButton("Picture") { close(); model.addPictureWidget() }
                widgetButton("Calendar") { model.addWidget(kind: "vitrina.label", family: 2); close() }
                widgetButton("Clock") { model.addWidget(kind: "vitrina.clock", family: 1); close() }
                widgetButton("Now playing") { model.addWidget(kind: "vitrina.nowplaying", family: 2); close() }
            }
            if model.widgetsBlocked {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text("To show and move your macOS widgets here, Velvane needs Full Disk Access. Everything else works without it.")
                        .font(.system(size: 11)).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true)
                    WordButton("Open Settings ↗", weight: .regular) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") { NSWorkspace.shared.open(url) }
                    }
                    WordButton("Check again", weight: .regular) { model.refreshWidgets() }
                }
                .padding(.top, 2)
            }
        }
        .padding(16)
    }

    private func widgetButton(_ title: String, _ action: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "plus").font(.system(size: 10, weight: .semibold)).foregroundStyle(Look.dim)
            WordButton(title, weight: .regular, action: action)
        }
        .frame(width: 158, alignment: .leading)
    }

    private var pictures: [String] {
        var seen = Set<String>()
        let all = model.config.photos + model.config.items.filter { $0.kind == .picture }.map(\.file)
        return all.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private func pick(_ id: String?) {
        if let id { withAnimation(.interpolatingSpring(stiffness: 260, damping: 20)) { selection = .item(id) } }
        close()
    }

    private func sample(_ kind: DeskItem.Kind) -> DeskItem {
        var it = DeskItem(kind: kind, x: 0, y: 0, width: 344, height: 164)
        switch kind {
        case .clock: it.font = .didot; it.fontSize = 84; it.seconds = true
        case .text: it.text = "Atelier"; it.fontSize = 84; it.font = .didot
        case .calendar: it.text = model.config.labelText
        default: break
        }
        return it
    }

    /// A thing to add, shown alive (the clock ticks, the calendar is today's), its name under it.
    private func specimen(_ name: String, _ item: DeskItem? = nil, image: CGImage? = nil, sticker: Bool = false, add: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Color.black
                if let item {
                    TimelineView(.periodic(from: .now, by: 1)) { t in
                        DeskItemView(item: item, now: t.date, nowPlaying: model.deskNowPlaying ?? .sample,
                                     artwork: model.deskArtwork ?? SampleArt.image)
                            .modifier(ScaledToFit(size: CGSize(width: item.width, height: item.height)))
                            .padding(6)
                    }
                } else if let image {
                    if sticker { PhotoFill(image: image).mask(Circle().padding(10)) } else { PhotoFill(image: image) }
                }
            }
            .frame(width: 146, height: 84)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(name).font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: add)
    }
}

struct SettingsPanel: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var updater: Updater
    var welcome: () -> Void
    @State private var analog = MacTweak.analogClock.isOn
    @State private var icons = MacTweak.hideDesktopIcons.isOn
    @State private var updates = Updater.enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Heading("Menu bar").padding(.horizontal, 8).padding(.top, 4)
            Button { MacTweak.openMenuBarSettings() } label: {
                HStack { Text("Battery").font(Look.text).foregroundStyle(.white.opacity(0.85)); Spacer(); Text("Hide in System Settings ↗").font(Look.value) }
                    .padding(.horizontal, 8).frame(height: Look.row).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("macOS's Menu Bar settings: switch Battery off there; the island shows the charge.")
            Toggle("Analog clock", isOn: Binding(get: { analog }, set: { analog = $0; MacTweak.analogClock.set($0) }))
            Heading("Desktop").padding(.horizontal, 8).padding(.top, 10)
            Toggle("Hide icons", isOn: Binding(get: { icons }, set: { icons = $0; MacTweak.hideDesktopIcons.set($0) }))
            Heading("Pause the wallpaper").padding(.horizontal, 8).padding(.top, 10)
            Toggle("When windows cover it", isOn: $model.config.pauseWhenCovered)
            Toggle("On battery", isOn: $model.config.pauseOnBattery)
            Toggle("In Low Power Mode", isOn: $model.config.pauseInLowPower)
            Heading("Velvane").padding(.horizontal, 8).padding(.top, 10)
            Toggle("Open at login", isOn: Binding(get: { model.loginEnabled }, set: { model.setLaunchAtLogin($0) }))
            Toggle("Look for updates", isOn: Binding(get: { updates }, set: { updates = $0; Updater.enabled = $0; if $0 { updater.check() } }))
            if let r = updater.available {
                WordButton("Velvane \(r.version) is out") { NSWorkspace.shared.open(r.page) }.padding(.horizontal, 8).frame(height: Look.row)
            }
            Heading("Also by us").padding(.horizontal, 8).padding(.top, 10)
            Button { NSWorkspace.shared.open(Studio.uncork("settings")) } label: {
                HStack { Text("Uncork").font(Look.text).foregroundStyle(.white.opacity(0.85)); Spacer(); Text("Windows games on Mac ↗").font(Look.value) }
                    .padding(.horizontal, 8).frame(height: Look.row).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Uncork runs Windows games on your Mac. Opens its site.")
            Rectangle().fill(Look.line).frame(height: 0.5).padding(.top, 10)
            HStack(spacing: 12) {
                Text("Velvane \(Updater.currentVersion), MIT").font(.system(size: 11)).foregroundStyle(Look.dim)
                Spacer()
                WordButton("Show welcome", weight: .regular, action: welcome).fixedSize()
                WordButton("Quit", weight: .regular) { model.stopEngine(); NSApp.terminate(nil) }.fixedSize()
            }
            .padding(.horizontal, 8).padding(.top, 8)
        }
        .padding(.vertical, 12).padding(.horizontal, 8)
    }
}

/// The island in close-up: the real island hangs from the window's top edge as it would from the screen's, and
/// its switches sit under it in four columns. The hovered switch's sentence shows under the island.
struct IslandStage: View {
    @EnvironmentObject var model: AppModel
    var bar: CGFloat
    @State private var hint = ""

    var body: some View {
        VStack(spacing: 0) {
            IslandDemoView(frozenAt: model.isPreview ? 2.8 : nil, speed: model.config.island.speed, peeks: model.config.island.peekNewTrack,
                           live: !model.isPreview)
                .frame(width: 600, height: 200)
                .scaleEffect(1.35, anchor: .top)
                .frame(width: 810, height: 270, alignment: .top)
                .opacity(model.config.island.enabled ? 1 : 0.25)
                .allowsHitTesting(false)
            Text(hint.isEmpty ? " " : hint).font(.system(size: 13)).foregroundStyle(Look.dim)
                .frame(height: 20).animation(Look.hover, value: hint)
                .padding(.bottom, 20)
            HStack(alignment: .top, spacing: 44) {
                column("Island") {
                    row("Show the island", "The black island in the notch: music, a timer, the charge.") { Toggle("Show the island", isOn: $model.config.island.enabled) }
                    group {
                        row("Open on hover", "Opens when the pointer rests on it; a click always opens it.") { Toggle("Open on hover", isOn: $model.config.island.expandOnHover) }
                        row("Hide in full screen", "Out of the way over full-screen apps and games.") { Toggle("Hide in full screen", isOn: $model.config.island.hideInFullScreen) }
                        row("When idle", "What it shows while nothing plays.") { ValueRow(title: "When idle", value: idle, choices: [(0, "Hidden"), (1, "Dot"), (2, "Date, time")]) }
                        row("Motion", "How lively it moves. Reduce Motion makes it glide.") {
                            ValueRow(title: "Motion", value: $model.config.island.speed, choices: [(.calm, "Calm"), (.normal, "Normal"), (.snappy, "Snappy")])
                        }
                        row("Trackpad tap", "A tap on the trackpad when it opens.") { Toggle("Tap on opening", isOn: $model.config.island.haptics) }
                        row("Charging and low battery", "The charge when you plug in; a word at 20 % and 10 %.") { Toggle("Charging, low battery", isOn: $model.config.island.charging) }
                        row("Battery level", "The charge in the open island's corner.") { Toggle("Battery level", isOn: $model.config.island.batteryInOpen) }
                        row("Siri button", "Opens macOS's own Siri from the island.") { Toggle("Siri button", isOn: $model.config.island.siri) }
                    }
                }
                column("Music") {
                    group {
                        row("Spotify", "Velvane reads the track Spotify broadcasts. No login.") { Toggle("Spotify", isOn: $model.config.island.spotify) }
                        row("Apple Music", "The same for Music.") { Toggle("Apple Music", isOn: $model.config.island.appleMusic) }
                        row("Title peek", "The title shows under the notch for a moment when a track starts.") { Toggle("Show new tracks", isOn: $model.config.island.peekNewTrack) }
                        row("Bars follow the sound", "The bars jump with the bass and the highs. macOS asks once; nothing is recorded.") {
                            Toggle("Bars follow sound", isOn: $model.config.island.liveBars)
                        }
                        row("Bars in cover colour", "The bars take the cover's strongest colour.") { Toggle("Bars in cover colour", isOn: $model.config.island.coverColours) }
                        row("When paused", "How long the island stays out after you pause.") {
                            ValueRow(title: "When paused", value: $model.config.island.hideWhenPausedAfter, choices: [(0, "Stays"), (10, "10 s"), (60, "1 min"), (300, "5 min")])
                        }
                        Button { VelvaneSignal.post(VelvaneSignal.control, "permission") } label: {
                            HStack { Text("Play and skip").font(Look.text).foregroundStyle(.white.opacity(0.85)); Spacer(); Text("Allow ↗").font(Look.value) }
                                .padding(.horizontal, 8).frame(height: Look.row).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                            .onHover { if $0 { hint = "Play and skip need macOS's OK once per player; this asks now." } }
                    }
                }
                column("Pages to swipe") {
                    group {
                        row("Timer", "A countdown by the notch that chimes when it's done.") { Toggle("Timer", isOn: $model.config.island.timer) }
                        row("Calendar", "Today's next events, with Join for calls. macOS asks first.") { Toggle("Calendar", isOn: $model.config.island.calendar) }
                        row("Reminder", "A word under the notch before an event starts.") {
                            ValueRow(title: "Event reminder", value: $model.config.island.meetingAlert, choices: [(0, "Off"), (1, "1 min"), (5, "5 min"), (10, "10 min"), (15, "15 min")])
                        }
                        .disabled(!model.config.island.calendar)
                        row("Shelf", "Drop files on the notch; drag them out or AirDrop them.") { Toggle("Shelf", isOn: $model.config.island.shelf) }
                        row("Mirror", "A camera page, on only while you look.") { Toggle("Mirror", isOn: $model.config.island.mirror) }
                    }
                    Button { NSWorkspace.shared.open(Studio.uncork("island")) } label: {
                        HStack { Text("Uncork").font(Look.text).foregroundStyle(.white.opacity(0.85)); Spacer(); Text("Game launches ↗").font(Look.value).lineLimit(1).fixedSize() }
                            .padding(.horizontal, 8).frame(height: Look.row).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { if $0 { hint = "Other apps can show their progress here. Uncork shows your game starting." } }
                }
            }
            .toggleStyle(MarkToggleStyle())
        }
        .padding(.top, 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func column<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Heading(title).padding(.horizontal, 8).padding(.bottom, 8)
            c()
        }
        .frame(width: 230, alignment: .topLeading)
    }
    @ViewBuilder private func group<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        c().disabled(!model.config.island.enabled)
    }
    private func row<C: View>(_ name: String, _ text: String, @ViewBuilder _ c: () -> C) -> some View {
        c().onHover { if $0 { hint = text } }
    }

    /// Hidden, a dot, or the date and time, kept as two settings.
    private var idle: Binding<Int> {
        Binding(get: {
            let i = model.config.island
            return !i.showWhenIdle ? 0 : i.idleStyle == .dot ? 1 : 2
        }, set: { v in
            model.config.island.showWhenIdle = v != 0
            if v != 0 { model.config.island.idleStyle = v == 1 ? .dot : .clock }
        })
    }
}
