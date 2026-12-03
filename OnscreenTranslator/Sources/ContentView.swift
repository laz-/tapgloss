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
            .navigationTitle("Onscreen Translator")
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
            // Persist source + output + OCR diagnostic to a timestamped
            // folder under Documents/runs/ so the user can collect multiple
            // device-side test cases and share them in one go for debugging.
            DebugArchive.save(
                source: working,
                output: image,
                boxes: boxes,
                translations: result.translations,
                skipped: result.skipped,
                targetLanguage: settingsSnapshot.targetLanguage,
                entryPoint: "in-app"
            )
            outputImage = image
            try history.add(
                outputImage: image,
                sourceImage: working,
                targetLanguage: settingsSnapshot.targetLanguage,
                recognizedCount: boxes.count,
                translatedText: Transcript.make(rects: boxes.map(\.rect), texts: result.translations),
                originalText: Transcript.make(rects: boxes.map(\.rect), texts: boxes.map(\.text))
            )
            if let note = result.note {
                errorMessage = note
            }
        } catch {
            errorMessage = Self.userMessage(for: error)
        }
    }

    private static func userMessage(for error: Error) -> String {
        switch error {
        case TranslationError.missingAPIKey:
            return "Add a Gemini (or other OpenAI-compatible) API key in Settings to translate."
        case TranslationError.noTextFound:
            return "No readable text was found in this image."
        case TranslationError.unreadableImage:
            return "Could not read the selected image."
        case let TranslationError.requestFailed(message):
            if message.contains("RESOURCE_EXHAUSTED") || message.contains("quota") {
                return "Gemini quota exceeded. Wait a moment or upgrade your plan."
            }
            if message.contains("API_KEY_INVALID") || message.contains("401") {
                return "API key was rejected. Check Settings."
            }
            return "Translation request failed: \(message.prefix(200))"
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
            VStack(alignment: .leading, spacing: 14) {
                Text("Create a shortcut with these actions, in order:")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                step("app.badge", "Get Current App")
                step("camera.viewfinder", "Take Screenshot")
                step("character.bubble", "Translate Current Screenshot",
                     detail: "Source App: Current App")
                step("eye", "Show in Quick Look",
                     detail: "Swipe to compare with the original")

                Divider()

                Text("Then assign it in Settings → Action Button, or Accessibility → Touch → Back Tap.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Link(destination: URL(string: "shortcuts://create-shortcut")!) {
                    Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 12)
        } label: {
            Text("Shortcut?")
                .font(.headline)
                .foregroundStyle(.primary)
        }
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func step(_ icon: String, _ title: String, detail: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body)
                .foregroundStyle(.tint)
                .frame(width: 36, height: 36)
                .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore

    private var understoodLanguagesBinding: Binding<Set<String>> {
        Binding(
            get: {
                Set(settings.understoodLanguages
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty })
            },
            set: { codes in
                settings.understoodLanguages = SupportedLanguage.all
                    .map(\.code)
                    .filter { codes.contains($0) }
                    .joined(separator: ",")
            }
        )
    }

    private var understoodLanguagesSummary: String {
        let codes = settings.understoodLanguages
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let names = codes.compactMap { code in
            SupportedLanguage.all.first(where: { $0.code == code })?.displayName
        }
        guard !names.isEmpty else { return "None" }
        if names.count <= 2 { return names.joined(separator: ", ") }
        return "\(names.count) selected"
    }

    private var ocrLanguagesBinding: Binding<Set<String>> {
        Binding(
            get: {
                Set(settings.ocrLanguages
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty })
            },
            set: { codes in
                settings.ocrLanguages = SupportedLanguage.all
                    .map(\.ocrCode)
                    .filter { codes.contains($0) }
                    .joined(separator: ",")
            }
        )
    }

    private var selectedOCRLanguagesSummary: String {
        let codes = settings.ocrLanguages
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let names = SupportedLanguage.languages(forOCRCodes: codes).map(\.displayName)
        guard !names.isEmpty else { return "None" }
        if names.count <= 2 { return names.joined(separator: ", ") }
        return "\(names.count) selected"
    }

    private var targetLanguageBinding: Binding<String> {
        Binding(
            get: { settings.targetLanguageCode },
            set: { newCode in
                settings.targetLanguageCode = newCode
                settings.targetLanguage = SupportedLanguage.promptName(forCode: newCode)
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Shortcut result") {
                    Toggle("Include original screenshot", isOn: $settings.includeOriginalInResult)
                    Text("Returns the original after the translation, so you can swipe between them in Quick Look.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Section("History") {
                    Toggle("Save Shortcut runs to History", isOn: $settings.saveShortcutRunsToHistory)
                    Text("Keeps the original and translated image in this app's private storage (not Photos). Clear them any time from the History tab.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Section("Translation") {
                    Picker("Target language", selection: targetLanguageBinding) {
                        ForEach(SupportedLanguage.all) { language in
                            Text(language.displayName).tag(language.code)
                        }
                    }
                    Toggle("Fast on-device for Shortcut", isOn: $settings.preferOnDeviceTranslation)
                    Text("When triggered from Shortcuts, try Apple's on-device translation first (much faster). Falls back to the cloud model below if the language pair isn't installed or the call fails.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text("Defaults to Gemini 2.5 Flash via Google's OpenAI-compatible endpoint. Bring your own key from aistudio.google.com.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    TextField("Endpoint", text: $settings.endpoint)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                    TextField("Model", text: $settings.model)
                        .textInputAutocapitalization(.never)
                    SecureField("API key", text: $settings.apiKey)
                        .textInputAutocapitalization(.never)
                }

                Section("Languages You Understand") {
                    NavigationLink {
                        LanguagePicker(
                            selection: understoodLanguagesBinding,
                            title: "Understood Languages"
                        )
                    } label: {
                        HStack {
                            Text("Skip translating")
                            Spacer()
                            Text(understoodLanguagesSummary)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Text("Text detected in these languages stays in the original. Only other languages get translated into the target language.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Section("OCR") {
                    NavigationLink {
                        OCRLanguagesPicker(selection: ocrLanguagesBinding)
                    } label: {
                        HStack {
                            Text("Language hints")
                            Spacer()
                            Text(selectedOCRLanguagesSummary)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Text("Languages Vision should prioritize when reading text on-device. Add the ones you encounter — leaving extras in is fine.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Section("Privacy") {
                    Text("Recognized text is sent to the configured cloud endpoint for translation. OCR runs on-device.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }
}

private struct LanguagePicker: View {
    @Binding var selection: Set<String>
    let title: String

    var body: some View {
        List {
            ForEach(SupportedLanguage.all) { language in
                Button {
                    if selection.contains(language.code) {
                        selection.remove(language.code)
                    } else {
                        selection.insert(language.code)
                    }
                } label: {
                    HStack {
                        Text(language.displayName)
                            .foregroundStyle(.primary)
                        Spacer()
                        if selection.contains(language.code) {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.tint)
                        }
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct OCRLanguagesPicker: View {
    @Binding var selection: Set<String>

    var body: some View {
        List {
            ForEach(SupportedLanguage.all) { language in
                Button {
                    if selection.contains(language.ocrCode) {
                        selection.remove(language.ocrCode)
                    } else {
                        selection.insert(language.ocrCode)
                    }
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(language.displayName)
                                .foregroundStyle(.primary)
                            Text(language.ocrCode)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if selection.contains(language.ocrCode) {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.tint)
                        }
                    }
                }
            }
        }
        .navigationTitle("OCR Languages")
        .navigationBarTitleDisplayMode(.inline)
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
