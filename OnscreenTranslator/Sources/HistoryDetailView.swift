import Photos
import SwiftUI
import UIKit
import VisionKit

/// Full-screen view of one History entry: tap the image to flip between the translation and the
/// original (zoom and scroll position are kept), copy the text, share, or save
/// the image to Photos.
struct HistoryDetailView: View {
    let record: TranslationRecord

    private enum Version: String, CaseIterable {
        case translated = "Translated"
        case original = "Original"
        case text = "Text"
    }

    @State private var version = Version.translated
    @State private var translated: UIImage?
    @State private var original: UIImage?
    @State private var loaded = false
    @State private var saveMessage: String?
    @State private var copied: String?
    @State private var translatedAnalysis: ImageAnalysis?
    @State private var originalAnalysis: ImageAnalysis?

    private var imageName: String {
        version == .translated ? record.outputImageName : record.sourceImageName
    }

    private var image: UIImage? {
        version == .translated ? translated : original
    }

    var body: some View {
        VStack(spacing: 12) {
            Picker("Version", selection: $version) {
                ForEach(Version.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            if version == .text {
                textPane
            } else if let image {
                ZoomableImage(
                    image: image,
                    analysis: version == .translated ? $translatedAnalysis : $originalAnalysis
                ) {
                    version = version == .translated ? .original : .translated
                }
                .accessibilityLabel(version.rawValue)
                .accessibilityAction(named: "Switch version") {
                    version = version == .translated ? .original : .translated
                }
            } else if loaded {
                ContentUnavailableView("Image Missing", systemImage: "photo")
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(record.sourceApp ?? "Translation")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if version == .text {
                    if let text = record.translatedText {
                        ShareLink(item: text)
                    }
                } else if let image {
                    ShareLink(item: ImageStorage.url(for: imageName))
                    Button {
                        Task { saveMessage = await PhotoSaver.save(image) }
                    } label: {
                        Label("Save to Photos", systemImage: "square.and.arrow.down")
                    }
                }
            }
        }
        .alert(saveMessage ?? "", isPresented: Binding(
            get: { saveMessage != nil },
            set: { if !$0 { saveMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        }
        .task {
            translated = ImageStorage.load(name: record.outputImageName)
            original = ImageStorage.load(name: record.sourceImageName)
            loaded = true
        }
    }

    @ViewBuilder
    private var textPane: some View {
        if let translatedText = record.translatedText, let originalText = record.originalText {
            VStack(spacing: 12) {
                SelectableText(text: translatedText + "\n\n— Original —\n\n" + originalText)
                HStack {
                    copyButton("Copy translation", translatedText)
                    copyButton("Copy original", originalText)
                }
                .padding([.horizontal, .bottom])
            }
        } else {
            ContentUnavailableView("No Text Saved", systemImage: "text.alignleft",
                                   description: Text("Entries made before this version only have images."))
        }
    }

    private func copyButton(_ title: String, _ value: String) -> some View {
        Button {
            UIPasteboard.general.string = value
            copied = title
        } label: {
            Label(copied == title ? "Copied" : title,
                  systemImage: copied == title ? "checkmark" : "doc.on.doc")
                .font(.subheadline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }
}

/// SwiftUI's textSelection can only copy a whole Text; UITextView allows ranges.
private struct SelectableText: UIViewRepresentable {
    let text: String

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.backgroundColor = .clear
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.textColor = .label
        view.textContainerInset = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if view.text != text { view.text = text }
    }
}

private enum PhotoSaver {
    /// Returns a message describing what happened.
    static func save(_ image: UIImage) async -> String {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            return "Allow adding to Photos in Settings to save images."
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                _ = PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
            return "Saved to Photos"
        } catch {
            return "Couldn't save: \(error.localizedDescription)"
        }
    }
}

/// Tap to flip, pinch and double-tap to zoom. SwiftUI has no native zooming scroll view.
private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    let analysis: Binding<ImageAnalysis?>
    let onTap: () -> Void

    func makeUIView(context: Context) -> ZoomScrollView {
        ZoomScrollView()
    }

    func updateUIView(_ view: ZoomScrollView, context: Context) {
        view.onTap = onTap
        view.show(image, cachedAnalysis: analysis.wrappedValue) { result in
            analysis.wrappedValue = result
        }
    }
}

private final class ZoomScrollView: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    var onTap: () -> Void = {}
    let imageView = UIImageView()
    private var laidOutSize = CGSize.zero
    private let liveText = ImageAnalysisInteraction()
    private let analyzer = ImageAnalyzer()
    private var analysisTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 6
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        imageView.addInteraction(liveText)
        addSubview(imageView)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)

        let flip = UITapGestureRecognizer(target: self, action: #selector(flipVersion))
        flip.delegate = self
        flip.require(toFail: doubleTap)
        addGestureRecognizer(flip)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Displays `image` and offers Live Text (select and copy) on it.
    /// Reuses the analysis cached by the History detail view when available.
    func show(
        _ image: UIImage,
        cachedAnalysis: ImageAnalysis?,
        onAnalysis: @escaping (ImageAnalysis) -> Void
    ) {
        // Leave the image on screen alone: setting its analysis again could clear a text selection.
        guard imageView.image !== image else { return }
        imageView.image = image
        analysisTask?.cancel()
        liveText.analysis = nil
        liveText.preferredInteractionTypes = []
        if let cachedAnalysis {
            liveText.analysis = cachedAnalysis
            liveText.preferredInteractionTypes = .automatic
            return
        }
        guard ImageAnalyzer.isSupported else { return }
        analysisTask = Task { [weak self, analyzer] in
            var configuration = ImageAnalyzer.Configuration([.text])
            let readable = Set(ImageAnalyzer.supportedTextRecognitionLanguages)
            let wanted = AppSettings.fromDefaults().ocrLanguages.filter { readable.contains($0) }
            if !wanted.isEmpty { configuration.locales = wanted }
            let analysis = try? await analyzer.analyze(image, configuration: configuration)
            guard let self, !Task.isCancelled, self.imageView.image === image,
                  let analysis else { return }
            self.liveText.analysis = analysis
            self.liveText.preferredInteractionTypes = .automatic
            onAnalysis(analysis)
        }
    }

    /// Leave double taps on recognized text to Live Text (word selection).
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        if let tap = gesture as? UITapGestureRecognizer, tap.numberOfTapsRequired == 2,
           liveText.hasText(at: gesture.location(in: imageView)) {
            return false
        }
        return super.gestureRecognizerShouldBegin(gesture)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Only reset when the view itself is resized; layout also runs while zooming.
        guard bounds.size != laidOutSize else { return }
        laidOutSize = bounds.size
        zoomScale = 1
        imageView.frame = CGRect(origin: .zero, size: bounds.size)
        contentSize = bounds.size
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        imageView
    }

    /// Live Text has its own recognizers on the image; let the flip run beside them.
    func gestureRecognizer(
        _ gesture: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }

    /// Leave taps on Live Text's own buttons alone.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view = touch.view
        while let current = view, current !== self {
            if current is UIControl { return false }
            view = current.superview
        }
        return true
    }

    @objc private func flipVersion() {
        // A tap while text is selected only clears the selection.
        guard !liveText.hasActiveTextSelection else { return }
        onTap()
    }

    @objc private func toggleZoom(_ gesture: UITapGestureRecognizer) {
        if zoomScale > 1 {
            setZoomScale(1, animated: true)
            return
        }
        let point = gesture.location(in: imageView)
        let size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
        zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                        width: size.width, height: size.height), animated: true)
    }
}
