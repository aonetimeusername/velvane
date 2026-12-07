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
                .frame(minWidth: 1120, minHeight: 680)
                .preferredColorScheme(.dark)
                .background(WindowShape(screen: model.desk.screen))
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 1180 * model.desk.screen.height / max(1, model.desk.screen.width))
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
        Button("Uncork: Windows Games on Your Mac") { NSWorkspace.shared.open(Studio.uncork("menu")) }
        Divider()
        Button("Quit Velvane") { model.stopEngine(); NSApp.terminate(nil) }
    }
}

/// The window keeps the screen's proportions, so the desk in it is the whole desk with nothing round it.
struct WindowShape: NSViewRepresentable {
    var screen: CGSize
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            guard let w = v.window else { return }
            w.contentAspectRatio = NSSize(width: max(1, screen.width), height: max(1, screen.height))
            w.titlebarAppearsTransparent = true
        }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
}
