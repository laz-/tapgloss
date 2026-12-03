import Photos
import SwiftUI
import UIKit

/// Full-screen view of one History entry: flip between the translation and the
/// original (zoom and scroll position are kept), share it, or save it to Photos.
struct HistoryDetailView: View {
    let record: TranslationRecord

    private enum Version: String, CaseIterable {
        case translated = "Translated"
        case original = "Original"
    }

    @State private var version = Version.translated
    @State private var translated: UIImage?
    @State private var original: UIImage?
    @State private var loaded = false
    @State private var saveMessage: String?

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

            if let image {
                ZoomableImage(image: image)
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
                if let image {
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

/// Pinch and double-tap zoom. SwiftUI has no native zooming scroll view.
private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> ZoomScrollView {
        ZoomScrollView()
    }

    func updateUIView(_ view: ZoomScrollView, context: Context) {
        view.imageView.image = image
    }
}

private final class ZoomScrollView: UIScrollView, UIScrollViewDelegate {
    let imageView = UIImageView()
    private var laidOutSize = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 6
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        imageView.contentMode = .scaleAspectFit
        addSubview(imageView)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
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
