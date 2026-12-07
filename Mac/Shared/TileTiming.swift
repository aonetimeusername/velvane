import Foundation

/// Key frames for live tiles (pure, so the timing is tested).
enum TileTiming {
    /// Discrete `contents` keyframes: one key time per picture plus 1.0 (Core Animation wants n+1 for discrete mode;
    /// without the last one the wrap back to the first picture stutters).
    static func contents(starts: [Double], round: Double) -> ([Int], [Double]) {
        (Array(starts.indices), starts.map { $0 / round } + [1.0])
    }

    /// An effect that kicks at every change: rest until the change, `peak` held for one frame, back to rest in `decay`.
    static func kicks(starts: [Double], round: Double, peak: Double, rest: Double, decay: Double, hold: Double = 0.02) -> ([Double], [Double]) {
        var v: [Double] = [], k: [Double] = []
        for (i, s) in starts.enumerated() {
            if i > 0 { v.append(rest); k.append((s - 0.005) / round) }
            v.append(peak); k.append(s / round)
            v.append(peak); k.append(min(1, (s + hold) / round))
            v.append(rest); k.append(min(1, (s + hold + decay) / round))
        }
        v.append(rest); k.append(1)
        return (v, k)
    }
}
