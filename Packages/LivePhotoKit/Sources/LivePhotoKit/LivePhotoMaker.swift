import AVFoundation
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// How the Live Photo is cut. The defaults are what an iPhone 17 Pro Max Lock Screen accepted on iOS 27
/// (06.12.2026): a 3 s movie with the still in the middle, HEVC at most 1920 px on the long side.
public struct LivePhotoOptions: Sendable {
    /// Where the still sits in the movie, seconds. Keep it in the middle third: near the start or the end the
    /// Lock Screen says "Motion Not Available".
    public var keyTime: Double = 1.5
    /// Movie length, seconds (1.5–5).
    public var duration: Double = 3.0
    public var maxMovieSide: Int = 1920
    public var bitrate: Int = 12_000_000
    public init() {}
}

public struct LivePhoto: Sendable {
    public let photoURL: URL
    public let movieURL: URL
    public let identifier: String
}

public enum LivePhotoMaker {
    /// For rendered wallpapers: `loop` is a seamless loop whose first frame is `still`. The movie is the loop
    /// turned so that frame 0 sits at `keyTime` and the motion runs through it.
    public static func fromLoop(still: URL, loop: URL, to base: URL, options: LivePhotoOptions = .init()) async throws -> LivePhoto {
        try validate(options)
        let clip = try await ClipReader.open(loop)
        let (sw, sh) = try pixelSize(still)
        guard abs(Double(sw) / Double(sh) - Double(clip.size.width / clip.size.height)) < 0.01 else {
            throw LivePhotoError.unreadable("the still is \(sw)x\(sh) but the loop is \(Int(clip.size.width))x\(Int(clip.size.height))")
        }
        let fps = clip.fps
        let (mw, mh) = movieSize(clip.size, maxSide: options.maxMovieSide)
        let renderer = FrameRenderer(source: clip.size, width: mw, height: mh, curve: try await ColorMatch.shared.curve())
        let lead = Int((options.keyTime * Double(fps)).rounded())
        let total = Int((options.duration * Double(fps)).rounded())
        var count = 0
        try clip.each { _, _ in count += 1; return true }
        guard count > lead, count >= total - lead else {
            throw LivePhotoError.badTiming("the loop has \(count) frames; a \(options.duration) s movie with the still at \(options.keyTime) s needs \(max(lead + 1, total - lead))")
        }
        let id = UUID().uuidString
        let urls = outputURLs(base)
        try writeHEIC(source: still, to: urls.photo, identifier: id)
        let w = try MovieWriter(url: urls.movie, width: mw, height: mh, fps: fps, bitrate: options.bitrate, liveIdentifier: id, stillFrame: lead)
        // frames (count - lead ..< count), then (0 ..< total - lead): the loop seam is invisible by construction
        try clip.each { i, pb in
            if i >= count - lead { try w.append(try renderer.render(pb)) }
            return true
        }
        try clip.each { i, pb in
            guard w.frames < total else { return false }
            try w.append(try renderer.render(pb))
            return true
        }
        try await w.finish()
        return LivePhoto(photoURL: urls.photo, movieURL: urls.movie, identifier: id)
    }

    /// For any video: `options.duration` seconds from `start`, cropped to `aspect` (width / height, e.g. the
    /// phone's screen) around `focusX` (0 = left, 1 = right). The still is the frame at `start + keyTime`,
    /// rendered at `stillLongSide` pixels on its long side through the same crop, so it matches the movie.
    public static func fromVideo(_ video: URL, start: Double, aspect: Double, focusX: Double = 0.5,
                                 stillLongSide: Int = 2868, to base: URL, options: LivePhotoOptions = .init()) async throws -> LivePhoto {
        try validate(options)
        let asset = AVURLAsset(url: video)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw LivePhotoError.unreadable("no video track") }
        let natural = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let length = try await asset.load(.duration).seconds
        guard start >= 0, start + options.duration <= length + 0.01 else {
            throw LivePhotoError.badTiming(String(format: "the clip is %.1f s; %.1f s from %.1f s doesn't fit", length, options.duration, start))
        }
        let upright = CGRect(origin: .zero, size: natural).applying(transform).standardized.size
        // crop rectangle in the upright frame
        var crop = CGRect(origin: .zero, size: upright)
        if upright.width / upright.height > aspect {
            crop.size.width = upright.height * aspect
            crop.origin.x = (upright.width - crop.width) * min(1, max(0, focusX))
        } else {
            crop.size.height = upright.width / aspect
            crop.origin.y = (upright.height - crop.height) / 2
        }
        let fps = 30
        let (mw, mh) = movieSize(crop.size, maxSide: options.maxMovieSide)
        let stillScale = Double(stillLongSide) / Double(max(crop.width, crop.height))
        let stillSize = CGSize(width: (crop.width * stillScale / 2).rounded() * 2, height: (crop.height * stillScale / 2).rounded() * 2)

        func composition(renderSize: CGSize) -> AVMutableVideoComposition {
            let c = AVMutableVideoComposition()
            c.renderSize = renderSize
            c.frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))
            c.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2          // SDR output, HDR clips are tone-mapped
            c.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
            c.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
            let ins = AVMutableVideoCompositionInstruction()
            ins.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: length + 1, preferredTimescale: 600))
            let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
            let up = CGRect(origin: .zero, size: natural).applying(transform)
            let t = transform
                .concatenating(CGAffineTransform(translationX: -up.minX - crop.minX, y: -up.minY - crop.minY))
                .concatenating(CGAffineTransform(scaleX: renderSize.width / crop.width, y: renderSize.height / crop.height))
            layer.setTransform(t, at: .zero)
            ins.layerInstructions = [layer]
            c.instructions = [ins]
            return c
        }

        let id = UUID().uuidString
        let urls = outputURLs(base)
        // still: the frame at start + keyTime through the same crop, full resolution
        let gen = AVAssetImageGenerator(asset: asset)
        gen.videoComposition = composition(renderSize: stillSize)
        gen.requestedTimeToleranceBefore = .zero; gen.requestedTimeToleranceAfter = .zero
        let (stillImage, _) = try await gen.image(at: CMTime(seconds: start + options.keyTime, preferredTimescale: 600))
        try writeHEIC(image: stillImage, to: urls.photo, identifier: id)
        // movie
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), duration: CMTime(seconds: options.duration, preferredTimescale: 600))
        let out = AVAssetReaderVideoCompositionOutput(videoTracks: [track], videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        out.videoComposition = composition(renderSize: CGSize(width: mw, height: mh))
        reader.add(out)
        guard reader.startReading() else { throw LivePhotoError.unreadable(reader.error?.localizedDescription ?? "decode") }
        let keyFrame = Int((options.keyTime * Double(fps)).rounded())
        let total = Int((options.duration * Double(fps)).rounded())
        let w = try MovieWriter(url: urls.movie, width: mw, height: mh, fps: fps, bitrate: options.bitrate, liveIdentifier: id, stillFrame: keyFrame)
        let renderer = FrameRenderer(source: CGSize(width: mw, height: mh), width: mw, height: mh, curve: nil)
        while w.frames < total, let s = out.copyNextSampleBuffer() {
            guard let pb = CMSampleBufferGetImageBuffer(s) else { continue }
            try w.append(try renderer.render(pb, sourceIsSRGB: false))   // already BT.709 from the composition
        }
        reader.cancelReading()
        guard w.frames >= keyFrame + 1 else { throw LivePhotoError.badTiming("only \(w.frames) frames decoded") }
        try await w.finish()
        return LivePhoto(photoURL: urls.photo, movieURL: urls.movie, identifier: id)
    }

    // MARK: - helpers

    static func validate(_ o: LivePhotoOptions) throws {
        guard (1.5...5).contains(o.duration) else { throw LivePhotoError.badTiming("the movie must be 1.5–5 s long (camera Live Photos are ~3 s)") }
        let share = o.keyTime / o.duration
        guard o.keyTime >= 0.5, (0.3...0.7).contains(share) else {
            throw LivePhotoError.badTiming(String(format: "the still at %.2f s of %.1f s is too close to an edge; keep it in the middle third (the Lock Screen refuses edge stills)", o.keyTime, o.duration))
        }
    }

    static func outputURLs(_ base: URL) -> (photo: URL, movie: URL) {
        try? FileManager.default.createDirectory(at: base.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (base.appendingPathExtension("heic"), base.appendingPathExtension("mov"))
    }

    static func pixelSize(_ url: URL) throws -> (Int, Int) {
        guard let s = CGImageSourceCreateWithURL(url as CFURL, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [String: Any],
              let w = p[kCGImagePropertyPixelWidth as String] as? Int, let h = p[kCGImagePropertyPixelHeight as String] as? Int else {
            throw LivePhotoError.unreadable("can't read the still \(url.lastPathComponent)")
        }
        return (w, h)
    }

    static func heicProperties(_ id: String) -> [String: Any] {
        [kCGImagePropertyMakerAppleDictionary as String: ["17": id], kCGImageDestinationLossyCompressionQuality as String: 0.95]
    }

    static func writeHEIC(source: URL, to dst: URL, identifier: String) throws {
        guard let s = CGImageSourceCreateWithURL(source as CFURL, nil), CGImageSourceGetCount(s) > 0 else { throw LivePhotoError.unreadable(source.lastPathComponent) }
        try? FileManager.default.removeItem(at: dst)
        guard let d = CGImageDestinationCreateWithURL(dst as CFURL, UTType.heic.identifier as CFString, 1, nil) else { throw LivePhotoError.writer("HEIC isn't supported here") }
        CGImageDestinationAddImageFromSource(d, s, 0, heicProperties(identifier) as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw LivePhotoError.writer("HEIC write") }
    }

    static func writeHEIC(image: CGImage, to dst: URL, identifier: String) throws {
        try? FileManager.default.removeItem(at: dst)
        guard let d = CGImageDestinationCreateWithURL(dst as CFURL, UTType.heic.identifier as CFString, 1, nil) else { throw LivePhotoError.writer("HEIC isn't supported here") }
        CGImageDestinationAddImage(d, image, heicProperties(identifier) as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw LivePhotoError.writer("HEIC write") }
    }
}
