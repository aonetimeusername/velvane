import AVFoundation
import CoreMedia

/// The two timed-metadata tracks the Lock Screen wants in a Live Photo movie, laid out byte for byte as the
/// iPhone camera writes them (the tests compare with a camera template):
/// - `com.apple.quicktime.live-photo-info`: one 144-byte camera record per video frame;
/// - `com.apple.quicktime.still-image-time` (-1) + `com.apple.quicktime.live-photo-still-image-transform`
///   (identity 3x3) in one sample at the still's frame.
enum MetadataTracks {
    static let contentIdentifierKey = "com.apple.quicktime.content.identifier"
    static let infoKey = "com.apple.quicktime.live-photo-info"
    static let stillTimeKey = "com.apple.quicktime.still-image-time"
    static let stillTransformKey = "com.apple.quicktime.live-photo-still-image-transform"
    /// The metadata timescale the camera uses. At the video's own timescale AVAssetWriter drops the empty edit
    /// that delays the still sample, and the still would land at 0 s.
    static let timescale: CMTimeScale = 600

    static func infoFormat() throws -> CMFormatDescription {
        var dims = Data()
        dims.appendBigEndian(CameraReference.captureWidth)
        dims.appendBigEndian(CameraReference.captureHeight)
        let setup = Atom.make("cfgv", CameraReference.setupPlist) + Atom.make("dims", dims)
        // the doubled prefix in the data type is what the camera writes
        let key = keyDeclaration(infoKey) + Atom.make("dtyp", reverseDNSType("com.apple.quicktime." + infoKey))
            + Atom.make("setu", setup) + Atom.make("ctps", Atom.make("dtyp", wellKnownType(0)))
        return try description(keys: Atom.make(key: 1, key))
    }

    static func stillFormat() throws -> CMFormatDescription {
        let t = keyDeclaration(stillTimeKey) + Atom.make("dtyp", wellKnownType(0x41))       // int8
        let m = keyDeclaration(stillTransformKey) + Atom.make("dtyp", wellKnownType(0x53))  // 3x3 float64 matrix
        return try description(keys: Atom.make(key: 1, t) + Atom.make(key: 2, m))
    }

    /// One camera record with its key header: 144 bytes. A computed property on purpose (see the 06.12.2026 bug:
    /// a stored global built before the record was initialised produced empty 8-byte samples).
    static var infoPayload: Data { Atom.make(key: 1, CameraReference.infoRecord) }

    static var stillPayload: Data {
        var matrix = Data()
        for v in [1.0, 0, 0, 0, 1, 0, 0, 0, 1] as [Double] { matrix.appendBigEndian(v.bitPattern) }
        return Atom.make(key: 1, Data([UInt8(bitPattern: -1)])) + Atom.make(key: 2, matrix)
    }

    static func sample(_ bytes: Data, format: CMFormatDescription, at time: CMTime, duration: CMTime) throws -> CMSampleBuffer {
        var block: CMBlockBuffer?
        var status = CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: bytes.count,
                                                        blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
                                                        dataLength: bytes.count, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        guard status == noErr, let block else { throw LivePhotoError.metadata("block buffer \(status)") }
        status = bytes.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes.count)
        }
        guard status == noErr else { throw LivePhotoError.metadata("sample bytes \(status)") }
        var timing = CMSampleTimingInfo(duration: duration, presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var size = bytes.count
        var sample: CMSampleBuffer?
        status = CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format, sampleCount: 1,
                                           sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1,
                                           sampleSizeArray: &size, sampleBufferOut: &sample)
        guard status == noErr, let sample else { throw LivePhotoError.metadata("sample \(status)") }
        return sample
    }

    static func contentIdentifierItem(_ id: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.keySpace = .quickTimeMetadata
        item.key = contentIdentifierKey as NSString
        item.value = id as NSString
        item.dataType = "com.apple.metadata.datatype.UTF-8"
        return item
    }

    /// The big-endian `mebx` sample description of a format (what ends up in the movie's `stsd`).
    static func bigEndianDescription(_ format: CMFormatDescription) -> Data? {
        var block: CMBlockBuffer?
        guard CMMetadataFormatDescriptionCopyAsBigEndianMetadataDescriptionBlockBuffer(
            allocator: kCFAllocatorDefault, metadataFormatDescription: format, flavor: nil, blockBufferOut: &block) == noErr,
            let block else { return nil }
        let n = CMBlockBufferGetDataLength(block)
        var d = Data(count: n)
        let st = d.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: n, destination: $0.baseAddress!) }
        return st == noErr ? d : nil
    }

    private static func keyDeclaration(_ key: String) -> Data { Atom.make("keyd", Data("mdta".utf8) + Data(key.utf8)) }

    private static func wellKnownType(_ type: UInt32) -> Data {
        var d = Data(); d.appendBigEndian(UInt32(0)); d.appendBigEndian(type); return d
    }

    private static func reverseDNSType(_ type: String) -> Data {
        var d = Data(); d.appendBigEndian(UInt32(1)); d.append(Data(type.utf8)); return d
    }

    /// A `mebx` sample description: 6 reserved bytes, data reference index 1, the key table.
    private static func description(keys: Data) throws -> CMFormatDescription {
        var body = Data(count: 6); body.appendBigEndian(UInt16(1)); body.append(Atom.make("keys", keys))
        let data = Atom.make("mebx", body)
        var desc: CMFormatDescription?
        let st = data.withUnsafeBytes { buf in
            CMMetadataFormatDescriptionCreateFromBigEndianMetadataDescriptionData(
                allocator: kCFAllocatorDefault, bigEndianMetadataDescriptionData: buf.bindMemory(to: UInt8.self).baseAddress!,
                size: data.count, flavor: nil, formatDescriptionOut: &desc)
        }
        guard st == noErr, let desc else { throw LivePhotoError.metadata("format description \(st)") }
        return desc
    }
}
