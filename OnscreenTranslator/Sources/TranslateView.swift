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
    }

    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var history: TranslationHistory
    @State private var selectedItem: PhotosPickerItem?
    @State private var source: UIImage?
    @State private var stage: ProcessingStage?
    @State private var errorMessage: String?
    @State private var offer: Offer?
    @State private var translation: Translation?
    @State private var showsResult = false

    private var isBusy: Bool { stage != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    ShortcutSetupCard()
                    chooser
                    preview
                }
                .alert("This looks like \(offer?.name ?? "")", isPresented: Binding(
                    get: { offer != nil },
                    set: { if !$0 { offer = nil } }
                ), presenting: offer) { offer in
                    Button("Turn On \(offer.name)") {
                        settings.turnOn(offer.code)
                        retry(offer.image)
                    }
                    Button("Don't Ask Again") {
                        settings.stopOffering(offer.code)
                        retry(offer.image)
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { offer in
                    Text("\(offer.name) is off in Settings, under Translate from.")
                }
                .padding()
            }
            .navigationTitle("TapGloss")
            .navigationDestination(isPresented: $showsResult) {
                if let translation {
                    ResultView(
                        title: "Translation",
                        translated: translation.output.image,
                        original: translation.original,
                        translatedText: translation.output.translatedText,
                        originalText: translation.output.originalText,
                        note: translation.output.partialFailureNote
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
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var chooser: some View {
        VStack(spacing: 12) {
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
        guard let image = next.image else {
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

    private func translate(_ image: UIImage) async {
        defer { stage = nil }
        source = image
        translation = nil
        let snapshot = settings.snapshot()
        do {
            let output = try await ScreenshotTranslator.translate(image, settings: snapshot) { stage = $0 }
            translation = Translation(original: image, output: output)
            showsResult = true
            if settings.saveHistory {
                history.save(output, original: image, settings: snapshot)
            }
        } catch TranslationError.languageOff(let code) {
            offer = Offer(code: code, image: image)
        } catch {
            errorMessage = error.localizedDescription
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
            Label("Set up one-press translation", systemImage: "button.programmable")
                .font(.headline)
                .foregroundStyle(Color.primary)
        }
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}
