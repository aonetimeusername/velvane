import SwiftUI

@main
struct VelvanePhoneApp: App {
    var body: some Scene {
        WindowGroup {
            RootTabs()
                .preferredColorScheme(.dark)
                .task {
                    let a = CommandLine.arguments
                    if a.contains("-selftest") { await SelfTest.run(make: a.contains("-maketest")) }
                }
        }
    }
}

enum Tab: String { case wallpapers, make, setup }

struct RootTabs: View {
    @State private var tab: Tab = Tab(rawValue: UserDefaults.standard.string(forKey: "tab") ?? "") ?? .wallpapers
    var body: some View {
        TabView(selection: $tab) {
            GalleryView().tabItem { Label("Wallpapers", systemImage: "sparkles") }.tag(Tab.wallpapers)
            MakeView().tabItem { Label("From video", systemImage: "film") }.tag(Tab.make)
            GuideView().tabItem { Label("Set up", systemImage: "list.number") }.tag(Tab.setup)
        }
        .tint(.white)
    }
}

enum Look {
    static func title(_ s: CGFloat) -> Font { .custom("Didot", size: s) }
    static let card = Color(white: 0.08)
    static let line = Color(white: 0.2)
    static let dim = Color(white: 0.62)
}
