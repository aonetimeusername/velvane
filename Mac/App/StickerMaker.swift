import AppKit
import CoreImage
import Vision

/// Cuts the subject out of a photo (a person, a car, an object), the way Photos does with "Copy Subject", on the
/// Mac itself. Saves it as a PNG with a transparent background and returns its file name in the media folder.
enum StickerMaker {
    static func cutOut(_ url: URL) -> String? {
        guard let image = ImageLoader.cgImage(url, maxPixel: 2400) else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        guard (try? handler.perform([request])) != nil, let result = request.results?.first, !result.allInstances.isEmpty,
              let buffer = try? result.generateMaskedImage(ofInstances: result.allInstances, from: handler, croppedToInstancesExtent: true)
        else { return nil }
        let ci = CIImage(cvPixelBuffer: buffer)
        let context = CIContext()
        guard let cg = context.createCGImage(ci, from: ci.extent) else { return nil }
        let name = "sticker-\(UUID().uuidString.prefix(8)).png"
        let out = AppGroup.mediaFolder.appendingPathComponent(name)
        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, nil)
        return CGImageDestinationFinalize(dest) ? name : nil
    }
}
