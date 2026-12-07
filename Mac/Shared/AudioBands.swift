import Accelerate
import Foundation

/// Turns a stream of sound into four bar heights (bass, low mids, high mids, treble), 0…1, the way the island's
/// bars move with the music. The sound itself is never kept: each block is measured and dropped.
struct AudioBands {
    static let count = 4
    /// Band edges in Hz.
    static let edges: [Double] = [40, 250, 1200, 4500, 14000]
    /// Music has less energy up high; each band gets this many dB back so all four bars move.
    static let tilt: [Float] = [0, 5, 10, 16]
    /// The loudest band (after tilt) shows full height; this many dB below it shows nothing.
    static let range: Float = 30

    private let size = 1024
    private let fft: vDSP.FFT<DSPSplitComplex>
    private let window: [Float]
    private let sampleRate: Double
    private var ring: [Float]
    private var peak: Float = -60            // the loudest band lately, in dB; falls slowly
    private(set) var levels: [Float] = Array(repeating: 0, count: count)

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        fft = vDSP.FFT(log2n: 10, radix: .radix2, ofType: DSPSplitComplex.self)!
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: 1024, isHalfWindow: false)
        ring = Array(repeating: 0, count: 1024)
    }

    /// Adds a block of mono samples (`dt`: how long it lasts) and returns the bars.
    mutating func process(_ mono: UnsafeBufferPointer<Float>, dt: Double) -> [Float] {
        let n = min(mono.count, size)
        if n < size { ring.removeFirst(n); ring.append(contentsOf: mono.suffix(n)) }
        else { ring = Array(mono.suffix(size)) }

        let windowed = vDSP.multiply(ring, window)
        var real = [Float](repeating: 0, count: size / 2), imag = [Float](repeating: 0, count: size / 2)
        var power = [Float](repeating: 0, count: size / 2)
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                windowed.withUnsafeBufferPointer { wp in
                    wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: size / 2) { vDSP_ctoz($0, 2, &split, 1, vDSP_Length(size / 2)) }
                }
                fft.forward(input: split, output: &split)
                vDSP.squareMagnitudes(split, result: &power)
            }
        }

        let binHz = sampleRate / Double(size)
        var db = [Float](repeating: -120, count: Self.count)
        for b in 0..<Self.count {
            let lo = max(1, Int(Self.edges[b] / binHz)), hi = min(size / 2 - 1, Int(Self.edges[b + 1] / binHz))
            guard hi >= lo else { continue }
            let e = power[lo...hi].reduce(0, +) / Float(hi - lo + 1)
            db[b] = 10 * log10(e + 1e-12) + Self.tilt[b]
        }
        let loudest = db.max() ?? -120
        // the reference follows the music up at once and comes down slowly (about 8 dB a second)
        peak = max(loudest, peak - Float(8 * dt), -60)
        for b in 0..<Self.count {
            let target = min(1, max(0, (db[b] - (peak - Self.range)) / Self.range))
            let k: Float = target > levels[b] ? 0.6 : Float(min(1, dt * 7))     // quick up, gentle down
            levels[b] += (target - levels[b]) * k
        }
        return levels
    }

    /// True when a block is (near enough) silent.
    static func silent(_ mono: UnsafeBufferPointer<Float>) -> Bool { vDSP.maximumMagnitude(mono) < 1e-5 }
}
