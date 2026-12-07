import AVFoundation
import CoreMedia
import VideoToolbox

func tag709(_ pb: CVPixelBuffer) {
    CVBufferSetAttachment(pb, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
    CVBufferSetAttachment(pb, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
    CVBufferSetAttachment(pb, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
}

func frameTime(_ i: Int, fps: Int) -> CMTime {
    CMTime(value: CMTimeValue(i) * CMTimeValue(MetadataTracks.timescale) / CMTimeValue(fps), timescale: MetadataTracks.timescale)
}

/// HEVC Main 8-bit movie (30 fps, no frame reordering, a key frame each second, BT.709 tags). With a content
/// identifier it also carries the two Live Photo metadata tracks, linked to the video track (cdsc).
final class MovieWriter {
    let writer: AVAssetWriter
    let video: AVAssetWriterInput
    let adaptor: AVAssetWriterInputPixelBufferAdaptor
    let fps: Int
    private var info: AVAssetWriterInput?
    private var infoFormat: CMFormatDescription?
    private(set) var frames = 0

    init(url: URL, width: Int, height: Int, fps: Int, bitrate: Int, liveIdentifier: String?, stillFrame: Int?) throws {
        self.fps = fps
        try? FileManager.default.removeItem(at: url)
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitrate,
                                              AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main_AutoLevel as String,
                                              AVVideoAllowFrameReorderingKey: false,
                                              AVVideoMaxKeyFrameIntervalKey: fps,
                                              AVVideoExpectedSourceFrameRateKey: fps],
        ]
        video = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        video.expectsMediaDataInRealTime = false
        video.mediaTimeScale = MetadataTracks.timescale
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
        guard writer.canAdd(video) else { throw LivePhotoError.writer("can't add the HEVC track") }
        writer.add(video)
        var still: AVAssetWriterInput?
        var stillFormat: CMFormatDescription?
        if let liveIdentifier {
            writer.metadata = [MetadataTracks.contentIdentifierItem(liveIdentifier)]
            let iF = try MetadataTracks.infoFormat(), sF = try MetadataTracks.stillFormat()
            let i = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: iF)
            let s = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: sF)
            let cdsc = AVAssetTrack.AssociationType.metadataReferent.rawValue
            for input in [i, s] {
                input.expectsMediaDataInRealTime = false
                guard writer.canAdd(input) else { throw LivePhotoError.writer("can't add a metadata track") }
                writer.add(input)
                guard input.canAddTrackAssociation(withTrackOf: video, type: cdsc) else { throw LivePhotoError.writer("can't link metadata to video") }
                input.addTrackAssociation(withTrackOf: video, type: cdsc)
            }
            info = i; infoFormat = iF; still = s; stillFormat = sF
        }
        guard writer.startWriting() else { throw LivePhotoError.writer(writer.error?.localizedDescription ?? "start") }
        writer.startSession(atSourceTime: .zero)
        if let still, let stillFormat, let stillFrame {
            // the still's moment is known up front: written first, its track is done before the frames
            try wait(still)
            guard still.append(try MetadataTracks.sample(MetadataTracks.stillPayload, format: stillFormat, at: frameTime(stillFrame, fps: fps),
                                                         duration: CMTime(value: 1, timescale: MetadataTracks.timescale))) else {
                throw LivePhotoError.writer("still-image-time: \(writer.error?.localizedDescription ?? "?")")
            }
            still.markAsFinished()
        }
    }

    private func wait(_ input: AVAssetWriterInput) throws {
        var n = 0
        while !input.isReadyForMoreMediaData {
            if writer.status == .failed { throw LivePhotoError.writer(writer.error?.localizedDescription ?? "failed") }
            usleep(1000); n += 1
            if n > 30_000 { throw LivePhotoError.writer("writer stalled for 30 s") }
        }
    }

    func append(_ pb: CVPixelBuffer) throws {
        let t = frameTime(frames, fps: fps)
        try wait(video)
        guard adaptor.append(pb, withPresentationTime: t) else { throw LivePhotoError.writer("frame \(frames): \(writer.error?.localizedDescription ?? "?")") }
        if let info, let infoFormat {
            try wait(info)   // each frame's camera record right after it, so the writer can interleave them
            guard info.append(try MetadataTracks.sample(MetadataTracks.infoPayload, format: infoFormat, at: t, duration: frameTime(1, fps: fps))) else {
                throw LivePhotoError.writer("live-photo-info: \(writer.error?.localizedDescription ?? "?")")
            }
        }
        frames += 1
    }

    func finish() async throws {
        video.markAsFinished()
        info?.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw LivePhotoError.writer(writer.error?.localizedDescription ?? "finish") }
    }
}
