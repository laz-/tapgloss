import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VisionKit

/// Full-screen result: tap the image to flip between the translation and the
/// original (zoom and scroll position are kept), copy the text, share, or save
/// the image to Photos.
struct ResultView: View {
    let title: String
    let translated: UIImage?
    let original: UIImage?
    let translatedText: String?
    let originalText: String?
    /// Says that part of the screen couldn't be translated.
    var note: String?
    /// For a problem report.
    var languagePair: String?
    var translatedOn: Date?

    private enum Version: CaseIterable {
        case translated, original, text

        var title: String {
            switch self {
            case .translated: String(localized: "Translated")
            case .original: String(localized: "Original")
            case .text: String(localized: "Text")
            }
        }
    }

    @State private var version = Version.translated
    @State private var saveMessage: String?
    @State private var report: ProblemReport?
    @State private var copied: String?
    @State private var translatedAnalysis: ImageAnalysis?
    @State private var originalAnalysis: ImageAnalysis?

    private var image: UIImage? {
        version == .translated ? translated : original
    }

    var body: some View {
        VStack(spacing: 12) {
            Picker("Version", selection: $version) {
                ForEach(Version.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            if let note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
            }

            if version == .text {
                textPane
            } else if let image {
                ZoomableImage(
                    image: image,
                    analysis: version == .translated ? $translatedAnalysis : $originalAnalysis
                ) {
                    version = version == .translated ? .original : .translated
                }
                .accessibilityLabel(version.title)
                .accessibilityAction(named: "Switch version") {
                    version = version == .translated ? .original : .translated
                }
            } else {
                ContentUnavailableView("Image Missing", systemImage: "photo")
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        // Leaves the whole height to the picture.
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if version == .text {
                    if let text = translatedText {
                        ShareLink(item: text)
                    }
                } else if let image {
                    ShareLink(
                        item: SharedImage(image: image, name: version.title),
                        preview: SharePreview(version.title, image: Image(uiImage: image))
                    )
                    Button {
                        Task { saveMessage = await PhotoSaver.save(image) }
                    } label: {
                        Label("Save to Photos", systemImage: "square.and.arrow.down")
                    }
                }
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Report a Problem", systemImage: "exclamationmark.bubble") {
                    report = ProblemReport(
                        languagePair: languagePair,
                        translatedOn: translatedOn,
                        message: note,
                        original: original,
                        translated: translated
                    )
                }
            }
        }
        .sheet(item: $report) { ReportView(report: $0) }
        .alert(saveMessage ?? "", isPresented: Binding(
            get: { saveMessage != nil },
            set: { if !$0 { saveMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var textPane: some View {
        if let translatedText, let originalText {
            VStack(spacing: 12) {
                SelectableText(text: translatedText + "\n\n— \(Version.original.title) —\n\n" + originalText)
                HStack {
                    copyButton(String(localized: "Copy translation"), translatedText)
                    copyButton(String(localized: "Copy original"), originalText)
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
            Task {
                try? await Task.sleep(for: .seconds(2))
                if copied == title { copied = nil }
            }
        } label: {
            Label(copied == title ? String(localized: "Copied") : title,
                  systemImage: copied == title ? "checkmark" : "doc.on.doc")
                .font(.subheadline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }
}

/// Shares as a PNG named "Translated" or "Original".
private struct SharedImage: Transferable {
    let image: UIImage
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { shared in
            guard let data = shared.image.pngData() else { throw TranslationError.unreadableImage }
            return data
        }
        .suggestedFileName { "\($0.name).png" }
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
