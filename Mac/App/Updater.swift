import Foundation

/// Asks GitHub once a day whether a newer release exists. Sends nothing but the request itself; installing stays
/// manual (download the new disk image). Can be switched off in Settings.
final class Updater: ObservableObject {
    static let repository = "aonetimeusername/velvane"
    static let releasesPage = URL(string: "https://github.com/\(repository)/releases/latest")!
    static let enabledKey = "checkForUpdates"

    struct Release: Equatable {
        let version: String
        let page: URL
    }

    @Published private(set) var available: Release?
    @Published private(set) var lastResult = ""
    private let lastCheckKey = "lastUpdateCheck"
    private var checking = false

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    func checkIfDue() {
        guard Self.enabled else { return }
        let last = UserDefaults.standard.double(forKey: lastCheckKey)
        guard Date().timeIntervalSince1970 - last > 24 * 3600 else { return }
        check()
    }

    func check(manual: Bool = false) {
        guard !checking else { return }
        checking = true
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Velvane/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            guard let self else { return }
            var found: Release?
            var note = ""
            if let data, (response as? HTTPURLResponse)?.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let tag = json["tag_name"] as? String {
                let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                let page = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? Self.releasesPage
                if Self.isNewer(version, than: Self.currentVersion) { found = Release(version: version, page: page) } else { note = "You have the latest version" }
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: self.lastCheckKey)
            } else {
                note = "Couldn't reach GitHub"
            }
            DispatchQueue.main.async {
                self.checking = false
                self.available = found
                self.lastResult = manual ? note : ""
            }
        }.resume()
    }

    /// "1.10" is newer than "1.9"; missing parts count as 0.
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}

/// Where Velvane sends people who want more from the same studio: one link, marked with where it was clicked.
enum Studio {
    static func uncork(_ from: String) -> URL { URL(string: "https://uncorkmac.com/en/?src=velvane-\(from)")! }
    static let site = URL(string: "https://nazaroff.studio")!
    static let repository = URL(string: "https://github.com/\(Updater.repository)")!
}
