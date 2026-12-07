import AVFoundation
import CoreImage

/// Measures how Apple's player decodes BT.709 video (a grey ramp, encoded and read back as sRGB) and builds the
/// inverse, so sRGB frames re-encoded through it show exactly the still's values. Formula curves are 4–14/255 off
/// (measured 06.12.2026): plain copy +4, BT.709 OETF -8, Core Image itur_709 +14.
actor ColorMatch {
    static let shared = ColorMatch()
    private var cached: Data?

    /// RGB float triples for CIColorCurves (domain 0...1).
    func curve() async throws -> Data {
        if let cached { return cached }
        let c = try await measure()
        cached = c
        return c
    }

    private func measure() async throws -> Data {
        let w = 512, h = 32
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pb)
        guard let pb else { throw LivePhotoError.writer("calibration buffer") }
        CVPixelBufferLockBaseAddress(pb, [])
        let base = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
        let row = CVPixelBufferGetBytesPerRow(pb)
        for y in 0..<h { for x in 0..<w { let v = UInt8(x / 2); let p = base + y * row + x * 4; p[0] = v; p[1] = v; p[2] = v; p[3] = 255 } }
        CVPixelBufferUnlockBaseAddress(pb, [])
        tag709(pb)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("livephotokit-ramp-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        let mw = try MovieWriter(url: url, width: w, height: h, fps: 30, bitrate: 20_000_000, liveIdentifier: nil, stillFrame: nil)
        for _ in 0..<3 { try mw.append(pb) }
        try await mw.finish()
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.requestedTimeToleranceBefore = .zero; gen.requestedTimeToleranceAfter = .zero
        let (img, _) = try await gen.image(at: CMTime(value: 1, timescale: 30))
        let px = rgbaPixels(img, width: w, height: h)
        var shown = [Double](repeating: 0, count: 256)
        for v in 0..<256 {
            var sum = 0.0
            for y in 8..<24 { let i = (y * w + v * 2) * 4; sum += Double(px[i]) + Double(px[i + 1]) + Double(px[i + 2]) }
            shown[v] = sum / (16 * 3)
        }
        for v in 1..<256 { shown[v] = max(shown[v], shown[v - 1]) }
        var d = Data()
        for i in 0..<1024 {
            let t = Double(i) / 1023 * 255
            var e = 255.0
            if t <= shown[0] { e = 0 } else if t < shown[255] {
                var v = 0
                while v < 255 && shown[v + 1] < t { v += 1 }
                let span = shown[v + 1] - shown[v]
                e = Double(v) + (span > 1e-9 ? (t - shown[v]) / span : 0)
            }
            let f = Float(e / 255)
            for _ in 0..<3 { withUnsafeBytes(of: f) { d.append(contentsOf: $0) } }
        }
        return d
    }
}
