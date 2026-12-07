import Foundation

/// When the live wallpaper stops moving. A pure function of the machine's state and the user's settings, so the
/// rules can be tested without a screen.
enum PauseRules {
    struct State {
        var displaysAsleep = false
        var lowPowerMode = false
        var onBattery = false
    }

    /// Below this share of desktop showing, the wallpaper counts as covered.
    static let minVisible = 0.04

    /// `visible` measures how much of the desktop shows (0...1). It scans every window, so it is only asked when
    /// the "covered" rule is on and nothing else has paused the wallpaper already.
    static func decide(_ s: State, config: VelvaneConfig, visible: () -> Double) -> (play: Bool, reason: String) {
        if s.displaysAsleep { return (false, "displays asleep") }
        if config.pauseInLowPower && s.lowPowerMode { return (false, "low power mode") }
        if config.pauseOnBattery && s.onBattery { return (false, "on battery") }
        if config.pauseWhenCovered && visible() < minVisible { return (false, "desktop covered") }
        return (true, "visible")
    }
}
