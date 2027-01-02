import PhotosUI
import SwiftUI

/// Translates a picture chosen or pasted in the app. It starts right
/// away and opens the result when it's done.
struct TranslateView: View {
    @Binding var incoming: IncomingImage?

    /// A picture in a language that isn't turned on.
    private struct Offer {
        /// An `AppleLanguage.id`.
        let id: String
        let image: UIImage

        var name: String { AppleLanguage.name(for: id) }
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
            GeometryReader { screen in
                ScrollView {
                    VStack(spacing: 28) {
                        Spacer(minLength: 0)
                        picture
                        buttons
                        Spacer(minLength: 0)
                        otherWays
                    }
                    .frame(maxWidth: 480)
                    .padding(24)
                    .frame(maxWidth: .infinity, minHeight: screen.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .alert("This looks like \(offer.map { AppleLanguage.nameInSentence(for: $0.id) } ?? "")", isPresented: Binding(
                    get: { offer != nil },
                    set: { if !$0 { offer = nil } }
                ), presenting: offer) { offer in
                    Button("Turn On \(offer.name)") {
                        stage = .recognizing
                        source = offer.image
                        Task { await turnOn(offer) }
                    }
                    Button("Don't Ask Again") {
                        settings.offersLanguages = false
                        retry(offer.image)
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { offer in
                    Text("It isn't one of the languages you translate from.")
                }
            }
            .navigationTitle("TapGloss")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $showsSetup) { ShortcutSetupPage() }
            .navigationDestination(isPresented: $showsResult) {
                if let translation {
                    ResultView(
                        title: String(localized: "Translation"),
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

    /// What's being translated, else the last result, else an invitation.
    @ViewBuilder
    private var picture: some View {
        if let stage, let source {
            thumbnail(source)
                .opacity(0.35)
                .overlay {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(stage.title)
                    }
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(.regularMaterial, in: Capsule())
                }
                .accessibilityElement(children: .combine)
        } else if let translation {
            Button { showsResult = true } label: {
                VStack(spacing: 10) {
                    thumbnail(translation.output.image)
                    Text("Last translation")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
        } else {
            VStack(spacing: 14) {
                Image(systemName: "text.viewfinder")
                    .font(.system(size: 64, weight: .light))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text("Translate a picture")
                    .font(.title2.bold())
            }
        }
    }

    private func thumbnail(_ image: UIImage) -> some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12).stroke(.quaternary, lineWidth: 1)
            }
            .frame(maxHeight: 300)
    }

    /// Apple draws Paste and grays it out when there's no picture to paste, so
    /// Choose a Picture copies its look.
    private var buttons: some View {
        VStack(spacing: 12) {
            PhotosPicker(selection: $selectedItem, matching: .images) {
                Label("Choose a Picture", systemImage: "photo.on.rectangle")
            }
            .buttonStyle(WideButtonStyle())

            PasteImageButton { incoming = IncomingImage(image: $0) }
                .frame(height: 54)
        }
        .disabled(isBusy)
    }

    /// The quicker ways in. Asks for Shortcut setup until a Shortcut has sent a
    /// screenshot, unless the user says not to, which Settings can undo.
    private var otherWays: some View {
        VStack(alignment: .leading, spacing: 14) {
            if shortcutHasRun {
                hint(
                    "To translate the screen you're on, use your Shortcut with the Action Button or Back Tap. You don't need to open TapGloss.",
                    icon: "hand.tap"
                )
            } else if settings.remindsAboutShortcut {
                VStack(spacing: 10) {
                    setupCard
                    Button("Don't Remind Me") {
                        withAnimation { settings.remindsAboutShortcut = false }
                    }
                    .font(.footnote)
                }
                .frame(maxWidth: .infinity)
            }
            hint("In Photos and other apps, you can share one or several pictures to TapGloss.", icon: "square.and.arrow.up")
        }
    }

    private func hint(_ text: LocalizedStringKey, icon: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(text)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private var setupCard: some View {
        Button { showsSetup = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "hand.tap")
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

    private func startIncoming() {
        guard !isBusy, let next = incoming else { return }
        incoming = nil
        showsResult = false
        showsSetup = false
        guard let image = next.image else {
            failedImage = nil
            errorMessage = String(localized: "That picture couldn't be opened.")
            return
        }
        stage = .recognizing
        Task { await translate(ImageScaler.downscale(image)) }
    }

    private func retry(_ image: UIImage) {
        stage = .recognizing
        Task { await translate(image) }
    }

    /// Downloads the language first if it's missing.
    private func turnOn(_ offer: Offer) async {
        stage = .downloading
        switch await LanguageDownloads.shared.add(offer.id, to: settings) {
        case .installed:
            return retry(offer.image)
        case .downloading, .closed:
            errorMessage = String(localized: "\(offer.name) isn't downloaded yet. If you started the download, try again when it's done.")
        case .failed(let message):
            errorMessage = message
        }
        failedImage = offer.image
        stage = nil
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
            offer = Offer(id: await AppleLanguage.bestSource(for: code, target: snapshot.target), image: image)
        } catch {
            failedImage = image
            errorMessage = error.localizedDescription
        }
    }
}

/// Matches `PasteImageButton`.
private struct WideButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(.tint, in: Capsule())
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
    }
}
