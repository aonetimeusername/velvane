import ServiceManagement
import SwiftUI

@main
struct VelvaneApp: App {
    @StateObject private var model = AppModel()

    init() {
        // headless helpers: `Velvane --render-screens <dir>` writes a PNG of every screen (docs, CI, checks)
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--render-screens"), i + 1 < args.count {
            let ok = MainActor.assumeIsolated { Screenshots.renderAll(to: URL(fileURLWithPath: args[i + 1])) }
            exit(ok ? 0 : 1)
        }
        // `Velvane --island-preview <video.mp4> [sheet.png]`: the island's animations as a video, drawn off screen
        if let i = args.firstIndex(of: "--island-preview"), i + 1 < args.count {
            let sheet = i + 2 < args.count && !args[i + 2].hasPrefix("-") ? URL(fileURLWithPath: args[i + 2]) : nil
            let ok = MainActor.assumeIsolated { IslandPreviewRender.run(video: URL(fileURLWithPath: args[i + 1]), sheet: sheet) }
            exit(ok ? 0 : 1)
        }
        // `Velvane --login-item on|off`: start the engine at login (or not), from this copy of the app; prints the status
        if let i = args.firstIndex(of: "--login-item"), i + 1 < args.count {
            let service = SMAppService.loginItem(identifier: AppGroup.bundlePrefix + ".engine")
            do { if args[i + 1] == "on" { try service.register() } else { try service.unregister() } }
            catch { print("login item: \(error.localizedDescription)") }
            let status = [SMAppService.Status.enabled: "on", .notRegistered: "off", .requiresApproval: "waiting for approval in Login Items",
                          .notFound: "not found"][service.status] ?? "unknown"
            print("engine at login: \(status)")
            exit(0)
        }
        // `Velvane --render-desk <file.png>`: the Desk with your real desktop (wallpaper, tiles, widgets), off screen
        if let i = args.firstIndex(of: "--render-desk"), i + 1 < args.count {
            let ok = MainActor.assumeIsolated { () -> Bool in
                NSApplication.shared.setActivationPolicy(.prohibited)
                let model = AppModel()
                let geo = model.desk
                model.placedWidgets = DesktopWidgets.placed(menuBar: geo.menuBar, visibleSize: geo.visibleSize)
                let view = RootView(section: .desk).environmentObject(model).environment(\.colorScheme, .dark)
                let out = URL(fileURLWithPath: args[i + 1])
                let add = AddPanel(selection: .constant(nil), close: {}).frame(width: 664).glass().padding(20).background(Color.black)
                    .environmentObject(model).environment(\.colorScheme, .dark)
                _ = Screenshots.snapshot(add, CGSize(width: 704, height: 560), out.deletingPathExtension().appendingPathExtension("add.png"))
                return Screenshots.snapshot(view, CGSize(width: 1400, height: 860), out)
            }
            exit(ok ? 0 : 1)
        }
        // `Velvane --island-states <sheet.png>`: every island state side by side, drawn off screen
        if let i = args.firstIndex(of: "--island-states"), i + 1 < args.count {
            let ok = MainActor.assumeIsolated { IslandPreviewRender.runStates(sheet: URL(fileURLWithPath: args[i + 1])) }
            exit(ok ? 0 : 1)
        }
        // `Velvane --hidden-windows [seconds]`: real windows under the desktop picture, for tools/engine-check.sh
        if let i = args.firstIndex(of: "--hidden-windows") {
            let seconds = i + 1 < args.count ? Double(args[i + 1]) ?? 8 : 8
            MainActor.assumeIsolated { Screenshots.showHidden(seconds: seconds) }
        }
    }

    var body: some Scene {
        Window("Velvane", id: "main") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: DeskGeometry.minWindowWidth, minHeight: model.desk.windowHeight(for: DeskGeometry.minWindowWidth))
                .preferredColorScheme(.dark)
                .background(WindowShape(screen: model.desk.screen))
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: model.desk.windowHeight(for: 1180))
        MenuBarExtra("Velvane", systemImage: "capsule.fill") {
            MenuBarContent().environmentObject(model)
        }
    }
}

struct MenuBarContent: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Toggle("Live wallpaper", isOn: $model.config.wallpaperEnabled)
        Toggle("Island", isOn: $model.config.island.enabled)
        Divider()
        Button("Open Velvane…") { openWindow(id: "main"); NSApp.activate() }
        if model.engineState == "not running" { Button("Start the Wallpaper and the Island") { model.startEngine() } }
        Divider()
        Button("Quit Velvane") { model.stopEngine(); NSApp.terminate(nil) }
    }
}

/// The window keeps the screen's proportions, so the desk in it is the whole desk with nothing round it.
struct WindowShape: NSViewRepresentable {
    var screen: CGSize
    func makeNSView(context: Context) -> ShapeKeeper { ShapeKeeper(screen: screen) }
    func updateNSView(_ v: ShapeKeeper, context: Context) { v.screen = screen }
}

/// Holds its window to the screen's proportions. Dragging an edge already keeps them (contentAspectRatio); this also
/// puts right a size the window gets any other way: a frame saved by an earlier version and put back at launch, a
/// minimum size, zoom. Any of those left a black strip above and below the desk.
final class ShapeKeeper: NSView {
    var screen: CGSize { didSet { if screen != oldValue { fit() } } }
    private var resizes: NSObjectProtocol?
    private var fitting = false

    init(screen: CGSize) { self.screen = screen; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let resizes { NotificationCenter.default.removeObserver(resizes); self.resizes = nil }
        guard let w = window else { return }
        w.titlebarAppearsTransparent = true
        resizes = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: w, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.fit() }
        }
        fit()
        DispatchQueue.main.async { [weak self] in self?.fit() }     // after SwiftUI has put back a saved frame
    }

    private func fit() {
        guard !fitting, let w = window, screen.width > 0, screen.height > 0 else { return }
        w.contentAspectRatio = screen
        guard !w.inLiveResize, let size = w.contentView?.bounds.size, size.width > 0 else { return }
        let ratio = screen.width / screen.height
        var width = size.width, height = (width / ratio).rounded()
        if let room = w.screen?.visibleFrame, height > room.height {     // too tall for the screen: narrower instead
            height = room.height.rounded(.down); width = (height * ratio).rounded()
        }
        guard abs(size.height - height) > 1 || abs(size.width - width) > 1 else { return }
        fitting = true; defer { fitting = false }
        var f = w.frame
        let target = w.frameRect(forContentRect: NSRect(origin: .zero, size: NSSize(width: width, height: height))).size
        f.origin.y += f.height - target.height                            // the top edge stays where it was
        f.size = target
        w.setFrame(f, display: true)
    }
}
