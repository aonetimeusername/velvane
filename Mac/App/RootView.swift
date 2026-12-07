import IOKit.ps
import SwiftUI

/// What the window opens on (screenshots and the menu-bar item ask for one).
enum Section: String, CaseIterable, Identifiable {
    case desk = "Desk", island = "Island", settings = "Settings"
    var id: String { rawValue }
}

enum Panel: Equatable { case wallpaper, add, settings }

/// The window is the Mac in miniature: the desk fills it, and its menu bar is the app's only chrome. Panels drop
/// from the bar like menus; the selected thing's settings hang on a tag beside it; the island opens in close-up.
struct RootView: View {
    @EnvironmentObject var model: AppModel
    @State private var selection: DeskSelection?
    @State private var panel: Panel?
    @State private var island = false
    @State private var curtain = false
    @State private var preview: URL?
    @StateObject private var updater = Updater()
    private let start: Section
    private let startPanel: Panel?
    private let startSelection: DeskSelection?

    init(section: Section = .desk, panel: Panel? = nil, select: DeskSelection? = nil) {
        start = section; startPanel = panel; startSelection = select
    }

    var body: some View {
        GeometryReader { g in
            let geo = model.desk
            let s = g.size.width / max(1, geo.screen.width)
            let bar = max(26, geo.menuBar * s)
            ZStack(alignment: .top) {
                DeskCanvas(selection: $selection, showsTag: !island, showsThings: !island, wallpaperOverride: preview)
                    .scaleEffect(island ? 1.12 : 1, anchor: .top)
                    .allowsHitTesting(!island)
                if island {
                    Color.black.opacity(0.5).ignoresSafeArea()
                        .onTapGesture { withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) { island = false } }
                        .transition(.opacity)
                    IslandStage(bar: bar).transition(.opacity)
                }
                MenuBarStrip(panel: $panel, island: $island, height: bar, updater: updater)
                panels(width: g.size.width, bar: bar)
                if model.widgetsBlocked && panel == nil && !island { widgetsNote.frame(maxHeight: .infinity, alignment: .bottom) }
                if curtain { Curtain { finishWelcome() }.transition(.opacity) }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .background(Color.black)
        .ignoresSafeArea()
        .toggleStyle(MarkToggleStyle())
        .onExitCommand { withAnimation(Look.panel) { if panel != nil { panel = nil } else if island { island = false } else { selection = nil } } }
        .onChange(of: selection) { old, sel in
            switch sel {
            case .wallpaper?:     // a click on the bare wallpaper: closes what's open; with nothing open, the wallpapers
                selection = nil
                let somethingOpen = panel != nil || (old != nil && old != .wallpaper)
                withAnimation(Look.panel) { panel = somethingOpen ? nil : .wallpaper }
            case .island?:
                selection = nil
                withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) { panel = nil; island = true }
            case .some:
                withAnimation(Look.panel) { panel = nil }
            case nil:
                break
            }
        }
        .onAppear {
            switch start {
            case .desk: break
            case .island: island = true
            case .settings: panel = .settings
            }
            if let startPanel { panel = startPanel }
            if let startSelection { DispatchQueue.main.async { selection = startSelection } }
            if !model.config.onboarded && !model.isPreview { curtain = true }
            if model.config.onboarded && !model.isPreview { model.startEngine() }
            if !model.isPreview { updater.checkIfDue() }
            model.refreshWidgets()
        }
    }

    @ViewBuilder private func panels(width: CGFloat, bar: CGFloat) -> some View {
        if let panel {
            Color.black.opacity(0.001).ignoresSafeArea()
                .onTapGesture { withAnimation(Look.panel) { self.panel = nil; preview = nil } }
            Group {
                switch panel {
                case .wallpaper:
                    WallpaperPanel(preview: $preview)
                        .frame(width: 492).glass()
                        .frame(maxWidth: .infinity, alignment: .topLeading).padding(.leading, 150)
                case .add:
                    AddPanel(selection: $selection, close: { withAnimation(Look.panel) { self.panel = nil } })
                        .frame(width: 664).glass()
                        .frame(maxWidth: .infinity, alignment: .topLeading).padding(.leading, 230)
                case .settings:
                    SettingsPanel(updater: updater, welcome: { withAnimation(Look.panel) { self.panel = nil; curtain = true } })
                        .frame(width: 272).glass()
                        .frame(maxWidth: .infinity, alignment: .topTrailing).padding(.trailing, 12)
                }
            }
            .padding(.top, bar + 6)
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
        }
    }

    /// Only shown when macOS keeps the widget layout from Velvane.
    private var widgetsNote: some View {
        HStack(spacing: 14) {
            Text("macOS keeps your widgets' layout private, so they aren't on this desk. Give Velvane Full Disk Access to see and move them.")
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
            WordButton("Open") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") { NSWorkspace.shared.open(url) }
            }
            WordButton("Check again") { model.refreshWidgets() }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .glass(radius: 12)
        .frame(maxWidth: 640)
        .padding(.bottom, 16)
    }

    private func finishWelcome() {
        withAnimation(.easeInOut(duration: 0.45)) { curtain = false }
        model.config.onboarded = true
        model.startEngine()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { withAnimation(Look.panel) { panel = .add } }
    }
}

// MARK: - The bar

/// The miniature's menu bar: the window's own buttons where the Apple logo is, the name where an app's name is,
/// three titles, and on the right the real charge and time.
struct MenuBarStrip: View {
    @EnvironmentObject var model: AppModel
    @Binding var panel: Panel?
    @Binding var island: Bool
    var height: CGFloat
    @ObservedObject var updater: Updater

    var body: some View {
        HStack(spacing: 18) {
            Color.clear.frame(width: 62)                     // the window's own three buttons sit here
            HStack(spacing: 5) {
                Text("Velvane").font(Look.title(15)).foregroundStyle(.white)
                if model.config.onboarded && model.engineState == "not running" && !model.isPreview {
                    Button { model.stopEngine(); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { model.startEngine() } } label: {
                        Circle().fill(Color(red: 1, green: 0.3, blue: 0.27)).frame(width: 6, height: 6)
                    }
                    .buttonStyle(.plain).help("The wallpaper and the island aren't running. Click to start them again.")
                }
            }
            if island {
                Spacer()
                WordButton("Done") { withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) { island = false } }
            } else {
                title("Wallpaper", .wallpaper)
                Button { withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) { panel = nil; island = true } } label: { BarTitle(text: "Island", open: false) }
                    .buttonStyle(.plain)
                title("Add", .add)
                Spacer()
                if updater.available != nil {
                    WordButton("Update", weight: .regular) { if let r = updater.available { NSWorkspace.shared.open(r.page) } }
                }
                TimelineView(.periodic(from: .now, by: 30)) { t in
                    HStack(spacing: 12) {
                        if let p = Charge.percent() { Text("\(p)%").font(Look.number()).foregroundStyle(.white.opacity(0.85)) }
                        Text(t.date.formatted(date: .omitted, time: .shortened)).font(Look.number()).foregroundStyle(.white.opacity(0.85))
                    }
                }
                .onTapGesture { toggle(.settings) }
                title("Settings", .settings)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: height)
        .background(LinearGradient(colors: [.black.opacity(0.45), .black.opacity(0)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false))
    }

    private func title(_ text: String, _ p: Panel) -> some View {
        Button { toggle(p) } label: { BarTitle(text: text, open: panel == p) }.buttonStyle(.plain)
    }
    private func toggle(_ p: Panel) { withAnimation(Look.panel) { panel = panel == p ? nil : p } }
}

private struct BarTitle: View {
    var text: String
    var open: Bool
    @State private var hover = false
    var body: some View {
        Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(open || hover ? 1 : 0.85))
            .overlay(alignment: .bottom) { Rectangle().fill(Color.white).frame(height: 1).offset(y: 4).opacity(open ? 1 : 0) }
            .contentShape(Rectangle())
            .onHover { h in withAnimation(Look.hover) { hover = h } }
    }
}

/// The Mac's charge, for the miniature's menu bar.
enum Charge {
    static func percent() -> Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return Int((Double(cur) / Double(max) * 100).rounded())
        }
        return nil
    }
}

// MARK: - The first run

/// The first run: the wallpaper, dimmed, with the name, three switches and Begin low on the left.
struct Curtain: View {
    @EnvironmentObject var model: AppModel
    var begin: () -> Void
    @State private var icons = true
    @State private var clock = true

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .bottomLeading) {
                Color.black
                PhotoFill(image: Thumbs.image(still, 2400)).saturation(0).frame(width: g.size.width, height: g.size.height).clipped()
                // dark only under the words: the picture stays bright on the right
                LinearGradient(stops: [.init(color: .black.opacity(0.78), location: 0), .init(color: .black.opacity(0.55), location: 0.3),
                                       .init(color: .black.opacity(0), location: 0.5)], startPoint: .leading, endPoint: .trailing)
                VStack(alignment: .leading, spacing: 18) {
                    Text("Velvane").font(Look.title(72)).foregroundStyle(.white)
                    Text("Dress your Mac.").font(.system(size: 17)).foregroundStyle(.white.opacity(0.8))
                    VStack(alignment: .leading, spacing: 0) {
                        Toggle("Open at login", isOn: Binding(get: { model.loginEnabled }, set: { model.setLaunchAtLogin($0) }))
                        Toggle("Hide desktop icons", isOn: $icons)
                        Toggle("Analog clock in the menu bar", isOn: $clock)
                    }
                    .padding(.horizontal, -8)              // the rows' own inset, so the words line up with the name
                    .frame(width: 300)
                    OutlineButton("Begin") {
                        if icons, !MacTweak.hideDesktopIcons.isOn { MacTweak.hideDesktopIcons.set(true) }
                        if clock, !MacTweak.analogClock.isOn { MacTweak.analogClock.set(true) }
                        model.dressDefaults()
                        begin()
                    }
                    .keyboardShortcut(.defaultAction)
                    .padding(.top, 8)
                }
                .padding(.leading, 94)
                .padding(.bottom, g.size.height * 0.18)
            }
        }
        .ignoresSafeArea()
        .toggleStyle(MarkToggleStyle())
    }

    /// The chosen wallpaper's still (the default one's if it is the user's own video).
    private var still: URL? {
        let w = model.config.wallpaper, all = model.manifest.wallpapers
        if w.kind == .bundled, let m = all.first(where: { $0.id == w.value }) { return Catalog.file(m.still) }
        if w.kind != .bundled, ["jpg", "jpeg", "png", "heic"].contains((w.value as NSString).pathExtension.lowercased()) {
            return AppGroup.mediaFolder.appendingPathComponent(w.value)
        }
        return all.first.flatMap { Catalog.file($0.still) }
    }
}
