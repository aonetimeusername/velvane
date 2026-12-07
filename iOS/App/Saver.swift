import Photos
import UIKit

enum Saver {
    enum Failure: LocalizedError {
        case denied
        var errorDescription: String? { "Velvane can't add to your photo library. Allow it in Settings → Velvane → Photos." }
    }

    /// Saves a HEIC still and its paired movie as one Live Photo.
    static func saveLivePhoto(photo: URL, movie: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw Failure.denied }
        try await PHPhotoLibrary.shared().performChanges {
            let req = PHAssetCreationRequest.forAsset()
            let p = PHAssetResourceCreationOptions(); p.shouldMoveFile = false
            req.addResource(with: .photo, fileURL: photo, options: p)
            let v = PHAssetResourceCreationOptions(); v.shouldMoveFile = false
            req.addResource(with: .pairedVideo, fileURL: movie, options: v)
        }
    }
}
