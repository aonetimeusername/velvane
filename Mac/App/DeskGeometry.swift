import AppKit

/// The main display as the Desk draws it: live from the screen, or fixed for screenshots.
struct DeskGeometry: Equatable {
    var screen: CGSize              // points
    var menuBar: CGFloat
    var notch: CGRect?              // from the top-left of the screen

    static func current() -> DeskGeometry {
        guard let s = NSScreen.screens.first else { return .sample }
        var notch: CGRect?
        if let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea, r.minX > l.maxX {
            notch = CGRect(x: l.maxX - s.frame.minX, y: 0, width: r.minX - l.maxX, height: s.safeAreaInsets.top)
        }
        return DeskGeometry(screen: s.frame.size, menuBar: s.frame.maxY - s.visibleFrame.maxY, notch: notch)
    }
    static let sample = DeskGeometry(screen: CGSize(width: 1512, height: 982), menuBar: 37, notch: CGRect(x: 663, y: 0, width: 186, height: 32))
    var visibleSize: CGSize { CGSize(width: screen.width, height: screen.height - menuBar) }

    /// The window is the screen in miniature, so its height always follows the screen's proportions.
    static let minWindowWidth: CGFloat = 1120
    func windowHeight(for width: CGFloat) -> CGFloat { (width * screen.height / max(1, screen.width)).rounded() }

    /// Live tiles and widgets line up on macOS's widget grid: 16 pt from the edges, 180 pt apart. A spot near a
    /// grid line snaps to it (from the left or from the right edge); hold Option to place freely.
    func snapped(_ p: CGPoint, size: CGSize) -> CGPoint {
        guard !NSEvent.modifierFlags.contains(.option) else { return p }
        func near(_ v: CGFloat, _ candidates: [CGFloat]) -> CGFloat {
            let best = candidates.min { abs($0 - v) < abs($1 - v) } ?? v
            return abs(best - v) < 40 ? best : v
        }
        let steps = (0...12).map { CGFloat($0) * 180 }
        let xs = steps.map { 16 + $0 } + steps.map { screen.width - 16 - size.width - $0 }
        let ys = steps.map { menuBar + 16 + $0 }
        let x = near(p.x, xs), y = near(p.y, ys)
        return CGPoint(x: min(max(0, x), screen.width - size.width), y: min(max(menuBar, y), screen.height - size.height))
    }
}
