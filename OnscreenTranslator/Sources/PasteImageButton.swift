import SwiftUI

/// Apple's paste button, which doesn't ask for permission to paste. SwiftUI's
/// own version can't be stretched, and this one can.
struct PasteImageButton: UIViewRepresentable {
    let onPaste: (UIImage?) -> Void

    func makeUIView(context: Context) -> PasteImageView { PasteImageView() }

    func updateUIView(_ view: PasteImageView, context: Context) {
        view.onPaste = onPaste
        view.isUserInteractionEnabled = context.environment.isEnabled
        view.alpha = context.environment.isEnabled ? 1 : 0.4
    }
}

final class PasteImageView: UIView {
    var onPaste: (UIImage?) -> Void = { _ in }

    init() {
        super.init(frame: .zero)
        pasteConfiguration = UIPasteConfiguration(forAccepting: UIImage.self)
        let configuration = UIPasteControl.Configuration()
        configuration.displayMode = .iconAndLabel
        configuration.cornerStyle = .capsule
        configuration.baseBackgroundColor = .tintColor
        configuration.baseForegroundColor = .white
        let control = UIPasteControl(configuration: configuration)
        control.target = self
        control.frame = bounds
        control.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(control)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) isn't used") }

    /// Takes the first picture if there are several.
    override func paste(itemProviders: [NSItemProvider]) {
        guard let provider = itemProviders.first(where: { $0.canLoadObject(ofClass: UIImage.self) }) else { return }
        _ = provider.loadObject(ofClass: UIImage.self) { object, _ in
            let image = object as? UIImage
            Task { @MainActor [weak self] in self?.onPaste(image) }
        }
    }
}
