import SwiftUI
import UniformTypeIdentifiers

/// TapGloss in the share sheet. Translates the shared pictures right there, so
/// the user stays in the app they shared from.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        let sources = items.flatMap { $0.attachments ?? [] }
            .filter { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }
            .map { provider -> PictureBatch.Source in { try await SharedPicture.file(from: provider) } }

        let screen = UIHostingController(rootView: PictureBatchView(
            batch: PictureBatch(sources, settings: ShareBox.settings, savesHistory: ShareBox.savesHistory),
            onTurnOn: { ShareBox.rememberTurningOn($0) },
            onDone: { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
        ))
        addChild(screen)
        screen.view.frame = view.bounds
        screen.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(screen.view)
        screen.didMove(toParent: self)
    }
}

enum SharedPicture {
    /// Copies the picture, because iOS deletes its own copy right away.
    static func file(from provider: NSItemProvider) async throws -> URL {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
                _ = provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, error in
                    done.resume(with: Result {
                        guard let url else { throw error ?? TranslationError.unreadableImage }
                        try FileManager.default.copyItem(at: url, to: copy)
                    })
                }
            }
        } catch {
            // Some apps, such as the screenshot editor, hand over a picture
            // that was never a file.
            let item = try await provider.loadItem(forTypeIdentifier: UTType.image.identifier)
            switch item {
            case let image as UIImage:
                guard let data = image.pngData() else { throw TranslationError.unreadableImage }
                try data.write(to: copy)
            case let data as Data:
                try data.write(to: copy)
            case let url as URL:
                try FileManager.default.copyItem(at: url, to: copy)
            default:
                throw TranslationError.unreadableImage
            }
        }
        return copy
    }
}
