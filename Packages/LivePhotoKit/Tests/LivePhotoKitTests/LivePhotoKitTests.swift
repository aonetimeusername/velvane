import AVFoundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import LivePhotoKit

/// Every check here guards a bug that shipped on 06.12.2026 and made the Lock Screen say "Motion Not Available"
/// or would have: empty camera records, a still from another render, a still at the edge of the movie.
final class LivePhotoKitTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("lpk-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func testInfoPayloadIsTheCamera144ByteRecord() {
        XCTAssertEqual(MetadataTracks.infoPayload.count, 144)
        XCTAssertEqual(CameraReference.infoRecord.count, 136)
    }

    /// What the Lock Screen reads: the `mebx` entries in the written movie's `stsd` boxes.
    func testWrittenTrackDescriptionsMatchTheCameraTemplateByteForByte() async throws {
        let (still, loop) = try makeLoop(frames: 90, stillFrame: 0)
        let lp = try await LivePhotoMaker.fromLoop(still: still, loop: loop, to: dir.appendingPathComponent("stsd"))
        let entries = try stsdEntries(of: lp.movieURL)
        XCTAssertTrue(entries.contains(CameraTemplate.infoDescription), "live-photo-info description differs from the camera's")
        XCTAssertTrue(entries.contains(CameraTemplate.stillDescription), "still-image-time description differs from the camera's")
    }

    /// The first sample description of every track (bytes after the stsd header), from the movie's moov box.
    func stsdEntries(of url: URL) throws -> [Data] {
        let data = try Data(contentsOf: url)
        var out: [Data] = []
        func walk(_ range: Range<Int>) {
            var i = range.lowerBound
            while i + 8 <= range.upperBound {
                let size = Int(data[i..<i + 4].reduce(0) { $0 << 8 | UInt32($1) })
                let kind = String(bytes: data[i + 4..<i + 8], encoding: .ascii) ?? ""
                guard size >= 8, i + size <= range.upperBound else { return }
                if ["moov", "trak", "mdia", "minf", "stbl"].contains(kind) { walk(i + 8..<i + size) }
                if kind == "stsd" { out.append(Data(data[i + 16..<i + size])) }
                i += size
            }
        }
        walk(0..<data.count)
        return out
    }

    func testLoopLivePhotoPassesTheLockScreenChecks() async throws {
        let (still, loop) = try makeLoop(frames: 90, stillFrame: 0)
        let lp = try await LivePhotoMaker.fromLoop(still: still, loop: loop, to: dir.appendingPathComponent("loop"))
        let r = await LivePhotoChecker.check(photo: lp.photoURL, movie: lp.movieURL)
        XCTAssertTrue(r.ok, r.problems.joined(separator: "; "))
        XCTAssertEqual(r.infoSampleSizes, [144])
        XCTAssertEqual(r.stillTime ?? 0, 1.5, accuracy: 0.01)
        XCTAssertEqual(r.duration, 3.0, accuracy: 0.05)
    }

    func testVideoLivePhotoPassesTheLockScreenChecks() async throws {
        let clip = dir.appendingPathComponent("clip.mov")
        try writeClip(to: clip, width: 640, height: 360, frames: 120, fps: 30)
        let lp = try await LivePhotoMaker.fromVideo(clip, start: 0.5, aspect: 1320.0 / 2868.0, stillLongSide: 1434,
                                                    to: dir.appendingPathComponent("video"))
        let r = await LivePhotoChecker.check(photo: lp.photoURL, movie: lp.movieURL)
        XCTAssertTrue(r.ok, r.problems.joined(separator: "; "))
        XCTAssertEqual(r.stillTime ?? 0, 1.5, accuracy: 0.01)
    }

    func testCheckerCatchesAStillFromAnotherFrame() async throws {
        let (still, loop) = try makeLoop(frames: 90, stillFrame: 40)
        let lp = try await LivePhotoMaker.fromLoop(still: still, loop: loop, to: dir.appendingPathComponent("wrong"))
        let r = await LivePhotoChecker.check(photo: lp.photoURL, movie: lp.movieURL)
        XCTAssertFalse(r.ok)
        XCTAssertTrue(r.problems.contains { $0.contains("still differs") }, r.problems.joined(separator: "; "))
    }

    func testStillAtTheEdgeIsRefused() async throws {
        let (still, loop) = try makeLoop(frames: 90, stillFrame: 0)
        var o = LivePhotoOptions(); o.keyTime = 0.3
        do {
            _ = try await LivePhotoMaker.fromLoop(still: still, loop: loop, to: dir.appendingPathComponent("edge"), options: o)
            XCTFail("an edge still must be refused")
        } catch LivePhotoError.badTiming {
        }
    }

    // MARK: - synthetic media

    /// A smooth moving scene (gradients and a soft blob), sRGB.
    func frame(_ i: Int, width: Int, height: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let t = Double(i) / 30
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                           colors: [CGColor(red: 0.05, green: 0.05, blue: 0.08, alpha: 1), CGColor(red: 0.55, green: 0.55, blue: 0.6, alpha: 1)] as CFArray,
                           locations: [0, 1])!
        ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: width, y: height), options: [])
        let cx = Double(width) * (0.5 + 0.3 * sin(t * 2.1)), cy = Double(height) * (0.5 + 0.3 * cos(t * 1.7))
        let blob = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                              colors: [CGColor(gray: 1, alpha: 0.95), CGColor(gray: 1, alpha: 0)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(blob, startCenter: CGPoint(x: cx, y: cy), startRadius: 0, endCenter: CGPoint(x: cx, y: cy),
                               endRadius: Double(min(width, height)) * 0.35, options: [])
        return ctx.makeImage()!
    }

    func writeClip(to url: URL, width: Int, height: Int, frames: Int, fps: Int) throws {
        try? FileManager.default.removeItem(at: url)
        let w = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                        AVVideoTransferFunctionKey: AVVideoTransferFunction_IEC_sRGB,
                                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000]])
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height])
        w.add(input)
        XCTAssertTrue(w.startWriting())
        w.startSession(atSourceTime: .zero)
        for i in 0..<frames {
            while !input.isReadyForMoreMediaData { usleep(1000) }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, ad.pixelBufferPool!, &pb)
            let buffer = pb!
            CVPixelBufferLockBaseAddress(buffer, [])
            let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            ctx.draw(frame(i, width: width, height: height), in: CGRect(x: 0, y: 0, width: width, height: height))
            CVPixelBufferUnlockBaseAddress(buffer, [])
            ad.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(fps)))
        }
        input.markAsFinished()
        let sem = DispatchSemaphore(value: 0)
        w.finishWriting { sem.signal() }
        sem.wait()
        XCTAssertEqual(w.status, .completed)
    }

    func writePNG(_ img: CGImage, to url: URL) throws {
        let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(d, img, nil)
        XCTAssertTrue(CGImageDestinationFinalize(d))
    }

    /// A 330x716 loop and a 660x1432 still of its frame `stillFrame` (phone aspect).
    func makeLoop(frames: Int, stillFrame: Int) throws -> (URL, URL) {
        let loop = dir.appendingPathComponent("loop-\(stillFrame).mov"), still = dir.appendingPathComponent("still-\(stillFrame).png")
        try writeClip(to: loop, width: 330, height: 716, frames: frames, fps: 30)
        try writePNG(frame(stillFrame, width: 660, height: 1432), to: still)
        return (still, loop)
    }
}
