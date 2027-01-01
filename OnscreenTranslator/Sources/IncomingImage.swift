import UIKit

/// A picture on its way to being translated.
struct IncomingImage: Equatable {
    let id = UUID()
    /// Nil when the file couldn't be read as a picture.
    let image: UIImage?

    init(image: UIImage?) {
        self.image = image
    }

    static func == (a: IncomingImage, b: IncomingImage) -> Bool { a.id == b.id }
}
