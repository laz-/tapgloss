import SwiftUI

/// One saved translation.
struct HistoryDetailView: View {
    let record: TranslationRecord

    @EnvironmentObject private var history: TranslationHistory
    @Environment(\.dismiss) private var dismiss
    @State private var translated: UIImage?
    @State private var original: UIImage?
    @State private var loaded = false
    @State private var confirmDelete = false

    var body: some View {
        Group {
            if loaded {
                ResultView(
                    title: record.sourceApp ?? String(localized: "Translation"),
                    translated: translated,
                    original: original,
                    translatedText: record.translatedText,
                    originalText: record.originalText,
                    languagePair: record.languagePair,
                    translatedOn: record.createdAt
                )
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    .confirmationDialog("Delete this translation?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) {
                            dismiss()
                            history.remove(record)
                        }
                    }
            }
        }
        .task {
            translated = ImageStorage.load(name: record.outputImageName)
            original = ImageStorage.load(name: record.sourceImageName)
            loaded = true
        }
    }
}
