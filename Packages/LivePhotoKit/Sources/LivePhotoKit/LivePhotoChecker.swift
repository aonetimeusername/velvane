import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// What a Live Photo pair looks like to the Lock Screen's (undocumented) checks.
public struct LivePhotoReport: Sendable {
    public var problems: [String] = []
    public var lines: [String] = []
    public var stillTime: Double?
    public var duration: Double = 0
    public var infoSampleSizes: [Int] = []
    public var stillDifference: (mean: Double, max: Int)?
    public var ok: Bool { problems.isEmpty }
}

public enum LivePhotoChecker {
    public static func check(photo: URL, movie: URL) async -> LivePhotoReport {
        var r = LivePhotoReport()
        var photoID = "-", photoType = "?"
        if let s = CGImageSourceCreateWithURL(photo as CFURL, nil) {
            photoType = (CGImageSourceGetType(s) as String?) ?? "?"
            if let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [String: Any],
               let mk = p[kCGImagePropertyMakerAppleDictionary as String] as? [String: Any] { photoID = "\(mk["17"] ?? "-")" }
        }
        if photoType != UTType.heic.identifier { r.problems.append("the still is \(photoType); the Lock Screen wants HEIC") }
        let asset = AVURLAsset(url: movie)
        var videoID = "-"
        for item in (try? await asset.load(.metadata)) ?? [] where (item.key as? String) == MetadataTracks.contentIdentifierKey {
            videoID = (try? await item.load(.stringValue)) ?? "-"
        }
        if photoID == "-" || photoID != videoID { r.problems.append("content ids differ (still \(photoID), movie \(videoID))") }
        guard let vt = try? await asset.loadTracks(withMediaType: .video).first else { r.problems.append("no video track"); return r }
        let size = (try? await vt.load(.naturalSize)) ?? .zero
        let fps = (try? await vt.load(.nominalFrameRate)) ?? 0
        r.duration = (try? await asset.load(.duration))?.seconds ?? 0
        var codec = "?"
        if let f = (try? await vt.load(.formatDescriptions))?.first {
            let c = CMFormatDescriptionGetMediaSubType(f)
            codec = String(bytes: [UInt8(c >> 24 & 255), UInt8(c >> 16 & 255), UInt8(c >> 8 & 255), UInt8(c & 255)], encoding: .ascii) ?? "?"
        }
        let frames = samples(asset, vt).count
        if codec != "hvc1" { r.problems.append("video codec \(codec); wants HEVC (hvc1)") }
        if max(size.width, size.height) > 1920 { r.problems.append("movie is \(Int(size.width))x\(Int(size.height)); the long side must be ≤ 1920") }
        if abs(fps - 30) > 0.5 { r.lines.append(String(format: "note: %.0f fps (the camera writes 30)", fps)) }
        if r.duration > 5.05 { r.problems.append(String(format: "movie is %.1f s; keep it ≤ 5 s", r.duration)) }
        var hasInfo = false, hasStill = false, linked = 0, stillValue: Int8?
        for t in (try? await asset.loadTracks(withMediaType: .metadata)) ?? [] {
            let ids = ((try? await t.load(.formatDescriptions)) ?? []).flatMap { (CMMetadataFormatDescriptionGetIdentifiers($0) as? [String]) ?? [] }
            let assoc = ((try? await t.load(.availableTrackAssociationTypes)) ?? []).contains(.metadataReferent)
            if ids.contains("mdta/" + MetadataTracks.infoKey) {
                hasInfo = true; if assoc { linked += 1 }
                let s = samples(asset, t)
                r.infoSampleSizes = Array(Set(s.map { $0.1.count })).sorted()
                if s.count != frames { r.problems.append("live-photo-info has \(s.count) samples for \(frames) frames") }
                if r.infoSampleSizes != [144] { r.problems.append("live-photo-info samples are \(r.infoSampleSizes) bytes; the camera writes 144") }
            }
            if ids.contains("mdta/" + MetadataTracks.stillTimeKey) {
                hasStill = true; if assoc { linked += 1 }
                if !ids.contains("mdta/" + MetadataTracks.stillTransformKey) { r.problems.append("still sample has no still-image-transform") }
                if let (time, bytes) = samples(asset, t).first {
                    var movieTime = time   // the reader gives media time; the edit list (empty edit) delays it
                    for seg in (try? await t.load(.segments)) ?? [] where !seg.isEmpty {
                        let src = seg.timeMapping.source
                        if CMTimeRangeContainsTime(src, time: time) || CMTimeCompare(time, src.start) == 0 {
                            movieTime = CMTimeAdd(seg.timeMapping.target.start, CMTimeSubtract(time, src.start)); break
                        }
                    }
                    r.stillTime = movieTime.seconds
                    if bytes.count >= 9 { stillValue = Int8(bitPattern: bytes[8]) }
                }
            }
        }
        if !hasInfo { r.problems.append("no live-photo-info track") }
        if !hasStill { r.problems.append("no still-image-time track") }
        if linked < 2 { r.problems.append("\(2 - linked) metadata track(s) don't refer to the video (cdsc)") }
        if let v = stillValue, v != -1 { r.problems.append("still-image-time value \(v); the camera writes -1") }
        if let st = r.stillTime, r.duration > 0 {
            let share = st / r.duration
            if st < 0.5 || share < 0.25 || share > 0.75 {
                r.problems.append(String(format: "the still is at %.2f s of %.1f s; keep it in the middle third", st, r.duration))
            }
        }
        // the still must be the movie's frame at the still time (same render, same colours)
        if let st = r.stillTime, let src = CGImageSourceCreateWithURL(photo as CFURL, nil), let still = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            let gen = AVAssetImageGenerator(asset: asset)
            gen.requestedTimeToleranceBefore = .zero; gen.requestedTimeToleranceAfter = .zero
            gen.appliesPreferredTrackTransform = true
            if let (frame, _) = try? await gen.image(at: CMTime(seconds: st, preferredTimescale: 600)) {
                let w = 220, h = max(2, Int((220.0 * size.height / max(1, size.width)).rounded()))
                let a = rgbaPixels(still, width: w, height: h), b = rgbaPixels(frame, width: w, height: h)
                var diffs = [Int](); diffs.reserveCapacity(w * h * 3)
                for i in 0..<(w * h) { for c in 0..<3 { diffs.append(abs(Int(a[i * 4 + c]) - Int(b[i * 4 + c]))) } }
                let mean = Double(diffs.reduce(0, +)) / Double(diffs.count)
                diffs.sort()
                let p999 = diffs[min(diffs.count - 1, Int(Double(diffs.count) * 0.999))]   // a few edge pixels may differ; a wrong render differs widely
                r.stillDifference = (mean, p999)
                if mean > 2 || p999 > 50 {
                    r.problems.append(String(format: "the still differs from the movie frame at the still time (mean %.1f, 99.9%% %d of 255): another frame, another render or colours", mean, p999))
                }
            }
        }
        r.lines.insert("still: \(photoType), id \(photoID)", at: 0)
        r.lines.insert(String(format: "movie: %@ %dx%d, %.1f fps, %.2f s, %d frames", codec, Int(size.width), Int(size.height), fps, r.duration, frames), at: 1)
        r.lines.insert("live-photo-info samples: \(r.infoSampleSizes) bytes; still at " + (r.stillTime.map { String(format: "%.3f s", $0) } ?? "-") + "; tracks linked: \(linked)/2", at: 2)
        if let d = r.stillDifference { r.lines.append(String(format: "still vs movie frame: mean %.2f, 99.9%% %d (of 255)", d.mean, d.max)) }
        return r
    }

    static func samples(_ asset: AVAsset, _ track: AVAssetTrack) -> [(CMTime, Data)] {
        guard let reader = try? AVAssetReader(asset: asset) else { return [] }
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        reader.add(out)
        guard reader.startReading() else { return [] }
        var result: [(CMTime, Data)] = []
        while let s = out.copyNextSampleBuffer() {
            var d = Data()
            if let b = CMSampleBufferGetDataBuffer(s) {
                let n = CMBlockBufferGetDataLength(b)
                d = Data(count: n)
                _ = d.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(b, atOffset: 0, dataLength: n, destination: $0.baseAddress!) }
            }
            if CMSampleBufferGetNumSamples(s) > 0 { result.append((CMSampleBufferGetPresentationTimeStamp(s), d)) }
        }
        return result
    }
}
