import AppKit
import Darwin

/// Keeps the island's panel on a window-server space of its own that never slides. With only
/// `.canJoinAllSpaces`, macOS draws the panel into both desktops while you swipe between them, so the island
/// shows twice for a moment. Notch apps solve this with a private space that sits above the others; the functions
/// are private, so they are looked up at run time, and if a future macOS drops them the island simply works as
/// before. `defaults write <engine bundle id> VelvaneIslandOwnSpace -bool NO` turns it off.
final class IslandSpace {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias Destroy = @convention(c) (Int32, UInt64) -> Void
    private typealias SetLevel = @convention(c) (Int32, UInt64, Int32) -> Void
    private typealias ShowHide = @convention(c) (Int32, CFArray) -> Void
    private typealias Windows = @convention(c) (Int32, CFArray, CFArray) -> Void

    private let connection: Int32
    private let id: UInt64
    private let destroySpace: Destroy
    private let hideSpaces: ShowHide
    private let addWindows: Windows
    private let removeWindows: Windows
    private var windowNumbers: [Int] = []

    init?() {
        guard UserDefaults.standard.object(forKey: "VelvaneIslandOwnSpace") as? Bool ?? true else { return nil }
        func symbol<T>(_ name: String, as _: T.Type) -> T? {
            guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }   // RTLD_DEFAULT
            return unsafeBitCast(p, to: T.self)
        }
        guard let main = symbol("CGSMainConnectionID", as: Connection.self) ?? symbol("_CGSDefaultConnection", as: Connection.self),
              let create = symbol("CGSSpaceCreate", as: Create.self),
              let setLevel = symbol("CGSSpaceSetAbsoluteLevel", as: SetLevel.self),
              let show = symbol("CGSShowSpaces", as: ShowHide.self),
              let hide = symbol("CGSHideSpaces", as: ShowHide.self),
              let destroy = symbol("CGSSpaceDestroy", as: Destroy.self),
              let add = symbol("CGSAddWindowsToSpaces", as: Windows.self),
              let remove = symbol("CGSRemoveWindowsFromSpaces", as: Windows.self) else { return nil }
        connection = main()
        id = create(connection, 1, nil)
        guard id != 0 else { return nil }
        setLevel(connection, id, Int32.max)
        show(connection, [NSNumber(value: id)] as CFArray)
        destroySpace = destroy; hideSpaces = hide; addWindows = add; removeWindows = remove
    }

    var spaceID: UInt64 { id }

    func add(_ window: NSWindow) {
        guard window.windowNumber > 0 else { return }
        windowNumbers.append(window.windowNumber)
        addWindows(connection, [NSNumber(value: window.windowNumber)] as CFArray, [NSNumber(value: id)] as CFArray)
    }

    deinit {
        if !windowNumbers.isEmpty {
            removeWindows(connection, windowNumbers.map { NSNumber(value: $0) } as CFArray, [NSNumber(value: id)] as CFArray)
        }
        hideSpaces(connection, [NSNumber(value: id)] as CFArray)
        destroySpace(connection, id)
    }
}
