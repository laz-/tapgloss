import SwiftUI
import UIKit
import VisionKit

/// Tap to flip, pinch and double-tap to zoom. SwiftUI has no native zooming scroll view.
struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    /// Nil leaves Live Text out.
    let analysis: Binding<ImageAnalysis?>?
    let onTap: () -> Void

    func makeUIView(context: Context) -> ZoomScrollView {
        ZoomScrollView()
    }

    func updateUIView(_ view: ZoomScrollView, context: Context) {
        view.onTap = onTap
        view.show(image, cachedAnalysis: analysis?.wrappedValue, onAnalysis: analysis.map { analysis in
            { analysis.wrappedValue = $0 }
        })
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
        onAnalysis: ((ImageAnalysis) -> Void)?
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
        guard let onAnalysis, ImageAnalyzer.isSupported else { return }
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
