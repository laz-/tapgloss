import SwiftUI
import Photos
import UIKit

/// In-memory state for the one-tap flow. Nothing here is written to disk;
/// dismissing (or backgrounding the app) drops the image.
@MainActor
final class QuickResult: ObservableObject {
    static let shared = QuickResult()

    enum State {
        case idle
        case working
        case done(UIImage)
        case failed(String)
    }

    @Published var state: State = .idle

    var isPresented: Binding<Bool> {
        Binding(
            get: { if case .idle = self.state { return false } else { return true } },
            set: { if !$0 { self.state = .idle } }
        )
    }

    func dismiss() { state = .idle }
}

enum QuickTranslate {
    /// Screenshot data -> translated image. Does not archive or persist anything.
    @MainActor
    static func run(data: Data) async throws -> UIImage {
        guard let image = UIImage(data: data) else { throw TranslationError.unreadableImage }
        let settings = AppSettings.fromDefaults()
        let working = ImageScaler.downscale(image)
        guard let cg = working.cgImage else { throw TranslationError.unreadableImage }
        let boxes = try await OCRService().recognizeText(in: cg, languageHints: settings.ocrLanguages)
        guard !boxes.isEmpty else { throw TranslationError.noTextFound }
        let result = try await BoxTranslator.translate(boxes: boxes, settings: settings)
        let rendered = try ScreenshotRenderer().render(
            source: cg,
            boxes: boxes,
            translations: result.translations,
            skippedIndices: result.skipped
        )
        return UIImage(cgImage: rendered, scale: working.scale, orientation: working.imageOrientation)
    }
}

struct QuickResultView: View {
    @ObservedObject var model: QuickResult
    @State private var saveError: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch model.state {
            case .idle:
                EmptyView()
            case .working:
                VStack(spacing: 12) {
                    ProgressView().tint(.white)
                    Text("Translating…").foregroundStyle(.white)
                }
            case .done(let image):
                VStack(spacing: 0) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if let saveError {
                        Text(saveError).font(.footnote).foregroundStyle(.red).padding(.top, 6)
                    }
                    HStack(spacing: 16) {
                        Button { model.dismiss() } label: {
                            Label("Done", systemImage: "xmark")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        Button { save(image) } label: {
                            Label("Save", systemImage: "square.and.arrow.down")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .controlSize(.large)
                    .padding()
                }
            case .failed(let message):
                VStack(spacing: 16) {
                    Text(message).foregroundStyle(.white).multilineTextAlignment(.center)
                    Button("Done") { model.dismiss() }.buttonStyle(.borderedProminent)
                }
                .padding()
            }
        }
        .onChange(of: model.state.isDone) { _ in saveError = nil }
    }

    private func save(_ image: UIImage) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { saveError = "Photos access denied." }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }) { ok, error in
                DispatchQueue.main.async {
                    if ok { model.dismiss() } else { saveError = error?.localizedDescription ?? "Save failed." }
                }
            }
        }
    }
}

private extension QuickResult.State {
    var isDone: Bool { if case .done = self { return true } else { return false } }
}
