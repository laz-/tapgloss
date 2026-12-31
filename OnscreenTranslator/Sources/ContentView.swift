import PhotosUI
import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var history: TranslationHistory

    var body: some View {
        TabView {
            TranslateView()
                .tabItem {
                    Label("Translate", systemImage: "text.viewfinder")
                }

            HistoryView()
                .tabItem {
                    Label("History", systemImage: "clock")
                }

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
        }
    }
}

private enum ProcessingStage: String {
    case recognizing = "Recognizing text…"
    case translating = "Translating…"
    case rendering = "Rendering…"
}

private struct TranslateView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var history: TranslationHistory
    @State private var selectedItem: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var outputImage: UIImage?
    @State private var stage: ProcessingStage?
    @State private var errorMessage: String?
    @State private var savedToPhotosToast = false

    private var isProcessing: Bool { stage != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ShortcutSetupCard()

                    PhotosPicker(selection: $selectedItem, matching: .images) {
                        Label("Choose Screenshot", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    if let selectedImage {
                        PreviewImage(title: "Source", image: selectedImage)
                    }

                    Button {
                        Task { await translateSelectedImage() }
                    } label: {
                        if let stage {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text(stage.rawValue)
                            }
                        } else {
                            Label("Translate", systemImage: "wand.and.stars")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .buttonStyle(.bordered)
                    .disabled(selectedImage == nil || isProcessing)

                    if let outputImage {
                        PreviewImage(title: "Translated", image: outputImage)
                        Button {
                            saveToPhotos(outputImage)
                        } label: {
                            Label("Save to Photos", systemImage: "square.and.arrow.down")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding()
            }
            .navigationTitle("Unforeign")
            .onChange(of: selectedItem) { _, newValue in
                Task { await loadImage(from: newValue) }
            }
            .alert("Translation", isPresented: errorBinding) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .overlay(alignment: .top) {
                if savedToPhotosToast {
                    Text("Saved to Photos")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(.thinMaterial, in: Capsule())
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func saveToPhotos(_ image: UIImage) {
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        withAnimation { savedToPhotosToast = true }
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            withAnimation { savedToPhotosToast = false }
        }
    }

    private func loadImage(from item: PhotosPickerItem?) async {
        errorMessage = nil
        outputImage = nil
        guard let item else { return }

        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                throw TranslationError.unreadableImage
            }
            selectedImage = image
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func translateSelectedImage() async {
        guard let selectedImage else { return }
        errorMessage = nil
        outputImage = nil

        defer { stage = nil }
        do {
            let settingsSnapshot = settings.snapshot()
            let working = ImageScaler.downscale(selectedImage)
            guard let workingCG = working.cgImage else {
                throw TranslationError.unreadableImage
            }

            stage = .recognizing
            let boxes = try await OCRService().recognizeText(
                in: workingCG,
                languageHints: settingsSnapshot.ocrLanguages
            )
            guard !boxes.isEmpty else {
                throw TranslationError.noTextFound
            }

            stage = .translating
            let result = try await BoxTranslator.translate(boxes: boxes, settings: settingsSnapshot)

            stage = .rendering
            let renderedCG = try ScreenshotRenderer().render(
                source: workingCG,
                boxes: boxes,
                translations: result.translations,
                skippedIndices: result.skipped
            )
            let image = UIImage(cgImage: renderedCG, scale: working.scale, orientation: working.imageOrientation)
            outputImage = image
            if settings.saveHistory { try history.add(
                outputImage: image,
                sourceImage: working,
                targetLanguage: settingsSnapshot.targetLanguage,
                recognizedCount: boxes.count,
                translatedText: Transcript.make(rects: boxes.map(\.rect), texts: result.translations),
                originalText: Transcript.make(rects: boxes.map(\.rect), texts: boxes.map(\.text))
            ) }
            if let note = result.note {
                errorMessage = note
            }
        } catch {
            errorMessage = Self.userMessage(for: error)
        }
    }

    private static func userMessage(for error: Error) -> String {
        switch error {
        case TranslationError.noTextFound:
            return "No readable text was found in this image."
        case TranslationError.unreadableImage:
            return "Could not read the selected image."
        default:
            return error.localizedDescription
        }
    }
}

/// Collapsible how-to for wiring the app to the Action Button.
private struct ShortcutSetupCard: View {
    @AppStorage("showShortcutSetup") private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            ShortcutInstructions()
                .padding(.top, 12)
        } label: {
            Text("Shortcut?")
                .font(.headline)
                .foregroundStyle(Color.primary)
        }
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var catalog = LanguageCatalog.shared

    private func summary(_ codes: [String]) -> String {
        switch codes.count {
        case 0: "None"
        case 1...2: codes.map(SupportedLanguage.promptName).joined(separator: ", ")
        default: "\(codes.count) selected"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TargetLanguagePicker()
                    NavigationLink {
                        List { SourceLanguageRows() }
                            .navigationTitle("Translate from")
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        LabeledContent("Translate from", value: summary(settings.snapshot().sourceLanguages))
                    }
                    NavigationLink {
                        List {
                            LanguageCheckRows(
                                languages: catalog.targets.filter { $0.code != settings.targetLanguageCode },
                                selection: $settings.understoodLanguageCodes
                            )
                        }
                        .navigationTitle("Never translate")
                        .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        LabeledContent("Never translate", value: summary(settings.understoodLanguageCodes.filter {
                            $0 != settings.targetLanguageCode
                        }))
                    }
                } header: {
                    Text("Languages")
                } footer: {
                    Text("Use Never translate for other languages you can read.")
                }

                Section("Downloads") {
                    LanguageDownloadRows()
                }

                Section {
                    Toggle("Include original screenshot", isOn: $settings.includeOriginalInResult)
                } header: {
                    Text("Shortcut result")
                } footer: {
                    Text("Swipe in Quick Look to compare the translation with the original.")
                }

                Section {
                    Toggle("Save translations to History", isOn: $settings.saveHistory)
                } header: {
                    Text("History")
                } footer: {
                    Text("Keeps screenshots and translations in this app, not in Photos. Turning this off doesn't delete what's already saved.")
                }

                Section("Privacy") {
                    Text("Your screen is read and translated on this iPhone. This app doesn't send it anywhere.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Link("Privacy policy", destination: AppInfo.privacyPolicy)
                }

                Section {
                    NavigationLink("About") { AboutView() }
                }
            }
            .navigationTitle("Settings")
        }
    }
}

private struct HistoryView: View {
    @EnvironmentObject private var history: TranslationHistory
    @State private var confirmClear = false
    @State private var sizeText = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(history.records) { record in
                    NavigationLink {
                        HistoryDetailView(record: record)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text([
                                record.sourceApp,
                                record.createdAt.formatted(date: .abbreviated, time: .shortened),
                                record.languagePair ?? "→ \(record.targetLanguage)"
                            ].compactMap { $0 }.joined(separator: " · "))
                                .font(.headline)
                            Text("\(record.recognizedCount) text regions")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete(perform: history.remove(at:))
            }
            .overlay {
                if history.records.isEmpty {
                    ContentUnavailableView("No History", systemImage: "clock")
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 10) {
                        if !history.records.isEmpty {
                            Text(sizeText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Button("Clear All") {
                            confirmClear = true
                        }
                        .disabled(history.records.isEmpty)
                    }
                }
            }
            .task(id: history.records.count) {
                let bytes = await Task.detached { ImageStorage.totalBytes() }.value
                sizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            }
            .confirmationDialog("Clear all history?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear All", role: .destructive) { history.clear() }
                Button("Cancel", role: .cancel) {}
            }
            .navigationTitle("History")
        }
    }
}

private struct PreviewImage: View {
    let title: String
    let image: UIImage

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(.quaternary, lineWidth: 1)
                }
        }
    }
}
