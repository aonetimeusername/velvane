import CoreGraphics
import Foundation
import ImageIO

enum ImageLoader {
    /// Downsampled image (keeps widget extensions far under their memory limit).
    static func cgImage(_ url: URL?, maxPixel: Int) -> CGImage? {
        guard let url, let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                                     kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }
}
