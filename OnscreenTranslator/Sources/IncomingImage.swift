import UIKit

/// A picture on its way to being translated.
struct IncomingImage: Equatable {
    let id = UUID()
    /// Nil when the file couldn't be read as a picture.
    let image: UIImage?

    init(image: UIImage?) {
        self.image = image
    }

    /// Reads a file another app opened in TapGloss. iOS leaves its own copy in
    /// the app's Inbox folder, which is deleted so nothing is kept.
    init(opening url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        image = (try? Data(contentsOf: url)).flatMap(UIImage.init(data:))
        if url.deletingLastPathComponent().lastPathComponent == "Inbox" {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func == (a: IncomingImage, b: IncomingImage) -> Bool { a.id == b.id }
}
