import CoreGraphics

/// Where the island sits. Pure functions, so they can be tested without a screen.
/// A two-finger swipe on the island, by the way the fingers moved.
enum IslandSwipe: Equatable {
    case left, right, up, down

    /// One swipe per gesture: far enough (40 pt sideways, 30 pt up or down) and clearly in one direction.
    /// `dx`, `dy`: how far the fingers moved (right and down are positive).
    static func classify(dx: CGFloat, dy: CGFloat) -> IslandSwipe? {
        if abs(dx) > 40 && abs(dx) > abs(dy) * 1.5 { return dx < 0 ? .left : .right }
        if abs(dy) > 30 && abs(dy) > abs(dx) * 1.5 { return dy < 0 ? .up : .down }
        return nil
    }
}

enum IslandGeometry {
    /// The notch in screen coordinates (bottom-left origin), from the areas the menu bar leaves on either side of it.
    /// nil when the screen has no notch.
    static func notch(screenFrame: CGRect, safeTop: CGFloat, leftArea: CGRect?, rightArea: CGRect?) -> CGRect? {
        guard safeTop > 0, let l = leftArea, let r = rightArea, r.minX > l.maxX else { return nil }
        return CGRect(x: l.maxX, y: screenFrame.maxY - safeTop, width: r.minX - l.maxX, height: safeTop)
    }

    /// Screens without a notch get a pill of this size centred at the top, the height of the menu bar.
    static func virtualNotch(screenFrame: CGRect, menuBarHeight: CGFloat) -> CGRect {
        let w: CGFloat = 180, h = max(24, menuBarHeight)
        return CGRect(x: screenFrame.midX - w / 2, y: screenFrame.maxY - h, width: w, height: h)
    }

    /// A rectangle of `size` hanging from the top edge, centred on the notch.
    static func hanging(_ size: CGSize, under notch: CGRect, screenFrame: CGRect) -> CGRect {
        CGRect(x: notch.midX - size.width / 2, y: screenFrame.maxY - size.height, width: size.width, height: size.height)
    }

    /// Where the pointer counts as over an island of this size: the island, its shoulders and a margin, reaching
    /// past the top edge (a pointer pushed against the top of the screen reports exactly the screen's maxY, which
    /// a rectangle that ends there doesn't contain).
    static func hoverArea(island: CGSize, under notch: CGRect, screenFrame: CGRect) -> CGRect {
        let r = hanging(CGSize(width: island.width + 24, height: island.height + 8), under: notch, screenFrame: screenFrame)
        return CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height + 10)
    }

    /// With a window covering the whole screen (full screen, or a hidden menu bar), macOS slides the menu bar and
    /// the window's title bar in as soon as the pointer touches the top edge. So there the island also opens from
    /// a strip just under the notch, and you never have to go all the way up.
    static func reachArea(notch: CGRect, screenFrame: CGRect) -> CGRect {
        CGRect(x: notch.midX - notch.width / 2 - 24, y: screenFrame.maxY - notch.height - 30, width: notch.width + 48, height: 30)
    }

    /// The island itself with its shoulders, reaching past the top edge: where a click lands on the island.
    static func islandArea(island: CGSize, under notch: CGRect, screenFrame: CGRect) -> CGRect {
        let r = hanging(CGSize(width: island.width + 16, height: island.height), under: notch, screenFrame: screenFrame)
        return CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height + 10)
    }

    /// Where files dragged towards the notch open the island and can be dropped: wider and deeper than the
    /// island, so a drag doesn't have to find the notch exactly.
    static func dropArea(notch: CGRect, screenFrame: CGRect) -> CGRect {
        let r = hanging(CGSize(width: max(notch.width + 300, 520), height: notch.height + 150), under: notch, screenFrame: screenFrame)
        return CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height + 10)
    }

    /// The band along the top of the screen where the pointer is watched closely (see IslandController).
    static func nearTop(_ p: CGPoint, screenFrame: CGRect) -> Bool {
        p.x >= screenFrame.minX && p.x <= screenFrame.maxX && p.y >= screenFrame.maxY - 140 && p.y <= screenFrame.maxY + 10
    }
}
