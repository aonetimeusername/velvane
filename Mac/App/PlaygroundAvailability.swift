import ImagePlayground

/// Whether to offer "Create with Image Playground".
///
/// macOS 15.4–26: the system can report the sheet as supported on a Mac where generation itself is switched off;
/// ImageCreator then throws `notSupported`, so the app asks it once and hides a button that could only fail.
/// macOS 27 deprecates ImageCreator in favour of the sheet and it answers `notSupported` there regardless, so on
/// 27 and later the system's own flag for the sheet decides.
enum PlaygroundAvailability {
    enum Generation: Equatable { case unknown, supported, notSupported }

    static func showsButton(sheetSupported: Bool, generation: Generation) -> Bool {
        sheetSupported && generation == .supported
    }

    static func probe() async -> Generation {
        if #available(macOS 27, *) { return .supported }
        guard #available(macOS 15.4, *) else { return .supported }
        do {
            _ = try await ImageCreator()
            return .supported
        } catch ImageCreator.Error.notSupported {
            return .notSupported
        } catch {
            return .supported   // e.g. the model is still downloading: the sheet explains that itself
        }
    }
}
