import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Translates a picture chosen, pasted or shared into the app. It starts right
/// away and opens the result when it's done.
struct TranslateView: View {
    @Binding var incoming: IncomingImage?

    /// A picture in a language that isn't turned on.
    private struct Offer {
        let code: String
        let image: UIImage

        var name: String { SupportedLanguage.promptName(forCode: code) }
    }

    private struct Translation {
        let original: UIImage
        let output: TranslationOutput
        let languagePair: String?
    }

    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var history: TranslationHistory
    @State private var selectedItem: PhotosPickerItem?
    @State private var source: UIImage?
    @State private var stage: ProcessingStage?
    @State private var errorMessage: String?
    /// The picture behind `errorMessage`, if one was opened.
    @State private var failedImage: UIImage?
    @State private var report: ProblemReport?
    @State private var offer: Offer?
    @State private var translation: Translation?
    @State private var showsResult = false
    @State private var showsSetup = false
    @AppStorage(Keys.shortcutHasRun) private var shortcutHasRun = false

    private var isBusy: Bool { stage != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    onePress
                    chooser
                    preview
                }
                .alert("This looks like \(offer?.name ?? "")", isPresented: Binding(
                    get: { offer != nil },
                    set: { if !$0 { offer = nil } }
                ), presenting: offer) { offer in
                    Button("Turn On \(offer.name)") {
                        settings.turnOn(offer.code)
                        Task { await downloadAndRetry(offer) }
                    }
                    Button("Don't Ask Again") {
                        settings.offersLanguages = false
                        retry(offer.image)
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { offer in
                    Text("It isn't one of the languages you translate from.")
                }
                .padding()
            }
            .navigationTitle("TapGloss")
            .navigationDestination(isPresented: $showsSetup) { ShortcutSetupPage() }
            .navigationDestination(isPresented: $showsResult) {
                if let translation {
                    ResultView(
                        title: "Translation",
                        translated: translation.output.image,
                        original: translation.original,
                        translatedText: translation.output.translatedText,
                        originalText: translation.output.originalText,
                        note: translation.output.partialFailureNote,
                        languagePair: translation.languagePair
                    )
                }
            }
            .onChange(of: selectedItem) { _, item in
                guard let item else { return }
                // Cleared so that choosing the same picture again works.
                selectedItem = nil
                Task {
                    let data = try? await item.loadTransferable(type: Data.self)
                    incoming = IncomingImage(image: data.flatMap(UIImage.init(data:)))
                }
            }
            .onChange(of: incoming, initial: true) { startIncoming() }
            // A picture that arrived during a translation goes next.
            .onChange(of: isBusy) { startIncoming() }
            .alert("Couldn't translate", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            ), presenting: errorMessage) { message in
                Button("Report a Problem") {
                    report = ProblemReport(message: message, original: failedImage)
                }
                Button("OK", role: .cancel) {}
            } message: { message in
                Text(message)
            }
            .sheet(item: $report) { ReportView(report: $0) }
        }
    }

    /// Asks for setup until a Shortcut has sent a screenshot. After that it's
    /// only a reminder, and setup stays in Settings. "Don't Remind Me" can be
    /// undone there too.
    @ViewBuilder
    private var onePress: some View {
        if shortcutHasRun {
            Text("To translate the screen you're on, press the button you chose for your Shortcut. You don't need to open TapGloss.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if settings.remindsAboutShortcut {
            VStack(spacing: 10) {
                setupCard
                Button("Don't Remind Me") {
                    withAnimation { settings.remindsAboutShortcut = false }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var setupCard: some View {
        Button { showsSetup = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "button.programmable")
                    .font(.title2)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Set up one-press translation")
                        .font(.headline)
                        .foregroundStyle(Color.primary)
                    Text("Translate any screen without leaving the app you're in.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding()
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private var chooser: some View {
        VStack(spacing: 12) {
            Text("Translate a picture")
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)

            PhotosPicker(selection: $selectedItem, matching: .images) {
                Label("Choose a Picture", systemImage: "photo.on.rectangle")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)

            PasteButton(supportedContentTypes: [.image]) { providers in
                guard let provider = providers.first(where: { $0.canLoadObject(ofClass: UIImage.self) }) else { return }
                _ = provider.loadObject(ofClass: UIImage.self) { object, _ in
                    let image = object as? UIImage
                    Task { @MainActor in incoming = IncomingImage(image: image) }
                }
            }
            .buttonBorderShape(.capsule)

            Text("Or share a picture from Photos and choose TapGloss.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .disabled(isBusy)
    }

    @ViewBuilder
    private var preview: some View {
        if let stage, let source {
            picture(source)
                .opacity(0.35)
                .overlay {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(stage.rawValue)
                    }
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(.regularMaterial, in: Capsule())
                }
                .accessibilityElement(children: .combine)
        } else if let translation {
            Button { showsResult = true } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Last translation").font(.headline)
                    picture(translation.output.image)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func picture(_ image: UIImage) -> some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .frame(maxHeight: 420)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12).stroke(.quaternary, lineWidth: 1)
            }
            .frame(maxWidth: .infinity)
    }

    private func startIncoming() {
        guard !isBusy, let next = incoming else { return }
        incoming = nil
        showsResult = false
        showsSetup = false
        guard let image = next.image else {
            failedImage = nil
            errorMessage = "That picture couldn't be opened."
            return
        }
        stage = .recognizing
        Task { await translate(ImageScaler.downscale(image)) }
    }

    private func retry(_ image: UIImage) {
        stage = .recognizing
        Task { await translate(image) }
    }

    /// If the download doesn't happen, translating says what's missing.
    private func downloadAndRetry(_ offer: Offer) async {
        let target = settings.targetLanguageCode
        source = offer.image
        stage = .recognizing
        if await !AppleTranslationService.isInstalled(source: offer.code, target: target) {
            stage = .downloading
            try? await AppleTranslationService().download(source: offer.code, target: target)
        }
        retry(offer.image)
    }

    private func translate(_ image: UIImage) async {
        defer { stage = nil }
        source = image
        translation = nil
        let snapshot = settings.snapshot()
        do {
            let output = try await ScreenshotTranslator.translate(image, settings: snapshot) { stage = $0 }
            translation = Translation(
                original: image,
                output: output,
                languagePair: output.languagePair(for: snapshot)
            )
            showsResult = true
            if settings.saveHistory {
                history.save(output, original: image, settings: snapshot)
            }
        } catch TranslationError.languageOff(let code) {
            offer = Offer(code: code, image: image)
        } catch {
            failedImage = image
            errorMessage = error.localizedDescription
        }
    }
}
