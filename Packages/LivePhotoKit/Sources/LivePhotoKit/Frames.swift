import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins

/// Decodes a clip to BGRA frames; every call is a fresh pass.
struct ClipReader {
    let asset: AVURLAsset
    let track: AVAssetTrack
    let size: CGSize
    let fps: Int

    static func open(_ url: URL) async throws -> ClipReader {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw LivePhotoError.unreadable("no video track in \(url.lastPathComponent)") }
        let size = try await track.load(.naturalSize)
        let rate = try await track.load(.nominalFrameRate)
        guard size.width >= 2 else { throw LivePhotoError.unreadable("no video size") }
        return ClipReader(asset: asset, track: track, size: size, fps: max(1, Int(rate.rounded())))
    }

    func each(_ body: (Int, CVPixelBuffer) throws -> Bool) throws {
        let reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        out.alwaysCopiesSampleData = false
        reader.add(out)
        guard reader.startReading() else { throw LivePhotoError.unreadable(reader.error?.localizedDescription ?? "decode") }
        var i = 0
        while let s = out.copyNextSampleBuffer() {
            guard let pb = CMSampleBufferGetImageBuffer(s) else { continue }
            if try !body(i, pb) { reader.cancelReading(); return }
            i += 1
        }
        if reader.status == .failed { throw LivePhotoError.unreadable(reader.error?.localizedDescription ?? "decode") }
    }
}

/// Scales frames to the movie size and, for sRGB sources, re-encodes them so Apple's BT.709 decode shows the
/// still's values. Renders into its own buffers (safe to keep across reader passes).
final class FrameRenderer {
    private let ctx = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!, .cacheIntermediates: false])
    private let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    let width: Int, height: Int
    private let sx: CGFloat, sy: CGFloat
    private let curve: Data?
    private var pool: CVPixelBufferPool?

    init(source: CGSize, width: Int, height: Int, curve: Data?) {
        self.width = width; self.height = height; self.curve = curve
        sx = CGFloat(width) / source.width; sy = CGFloat(height) / source.height
        let attrs: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                    kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
                                    kCVPixelBufferIOSurfacePropertiesKey as String: [:]]
        CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &pool)
    }

    func render(_ src: CVPixelBuffer, sourceIsSRGB: Bool = true) throws -> CVPixelBuffer {
        var dst: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool!, &dst)
        guard let dst else { throw LivePhotoError.writer("out of pixel buffers") }
        var img = CIImage(cvPixelBuffer: src, options: [.colorSpace: srgb])
        if abs(sx - 1) > 1e-6 || abs(sy - 1) > 1e-6 {
            let f = CIFilter.lanczosScaleTransform()
            f.inputImage = img; f.scale = Float(sy); f.aspectRatio = Float(sx / sy)
            img = f.outputImage ?? img
        }
        img = img.cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
        if sourceIsSRGB, let curve {
            let f = CIFilter.colorCurves()
            f.inputImage = img; f.curvesData = curve; f.curvesDomain = CIVector(x: 0, y: 1); f.colorSpace = srgb
            img = f.outputImage ?? img
        }
        ctx.render(img, to: dst, bounds: CGRect(x: 0, y: 0, width: width, height: height), colorSpace: srgb)
        tag709(dst)
        return dst
    }
}

/// The same shape, long side at most `maxSide`, even sides (4:2:0).
func movieSize(_ s: CGSize, maxSide: Int) -> (Int, Int) {
    let w = Int(s.width.rounded()), h = Int(s.height.rounded())
    let longest = max(w, h)
    if longest <= maxSide { return (w / 2 * 2, h / 2 * 2) }
    let k = Double(maxSide) / Double(longest)
    func side(_ v: Int) -> Int { min(maxSide, max(2, Int((Double(v) * k / 2).rounded()) * 2)) }
    return (side(w), side(h))
}

func rgbaPixels(_ img: CGImage, width: Int, height: Int) -> [UInt8] {
    var px = [UInt8](repeating: 0, count: width * height * 4)
    let ctx = CGContext(data: &px, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: width, height: height))
    return px
}
