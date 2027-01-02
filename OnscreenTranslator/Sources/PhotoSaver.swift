import Photos
import UIKit

enum PhotoSaver {
    /// Returns a message describing what happened.
    static func save(_ image: UIImage) async -> String {
        await save { _ = PHAssetChangeRequest.creationRequestForAsset(from: image) }
    }

    static func save(_ files: [URL]) async -> String {
        await save {
            for file in files { _ = PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: file) }
        }
    }

    private static func save(_ changes: @escaping @Sendable () -> Void) async -> String {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            return String(localized: "Allow adding to Photos in Settings to save images.")
        }
        do {
            try await PHPhotoLibrary.shared().performChanges(changes)
            return String(localized: "Saved to Photos")
        } catch {
            return String(localized: "Couldn't save: \(error.localizedDescription)")
        }
    }
}
