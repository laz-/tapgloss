import SwiftUI

/// Translated pictures to swipe through. They fill in as they finish.
struct PictureBatchView: View {
    @StateObject private var batch: PictureBatch
    private let onTurnOn: (String) -> Void
    private let onDone: () -> Void

    @State private var page = 0
    @State private var message: String?

    init(
        batch: @autoclosure @escaping () -> PictureBatch,
        onTurnOn: @escaping (String) -> Void,
        onDone: @escaping () -> Void
    ) {
        _batch = StateObject(wrappedValue: batch())
        self.onTurnOn = onTurnOn
        self.onDone = onDone
    }

    private var title: String {
        batch.pictures.count == 1 ? "Translation" : "\(page + 1) of \(batch.pictures.count)"
    }

    private var current: PictureBatch.Result? {
        guard batch.pictures.indices.contains(page),
              case .done(let result) = batch.pictures[page].state else { return nil }
        return result
    }

    private var isFinished: Bool { batch.finishedCount == batch.pictures.count }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                TabView(selection: $page) {
                    ForEach(batch.pictures) { picture in
                        PicturePage(picture: picture) { code in
                            batch.turnOn(code)
                            onTurnOn(code)
                            Task { await batch.run() }
                        } onGoWithout: { code in
                            batch.goWithout(code)
                            Task { await batch.run() }
                        }
                        .tag(picture.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                if batch.pictures.count > 1, !isFinished {
                    ProgressView(value: Double(batch.finishedCount), total: Double(batch.pictures.count)) {
                        Text("\(batch.finishedCount) of \(batch.pictures.count) done")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.bottom, 8)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done", action: onDone)
                }
                ToolbarItem(placement: .primaryAction) { actions }
            }
            .alert(message ?? "", isPresented: Binding(
                get: { message != nil },
                set: { if !$0 { message = nil } }
            )) {
                Button("OK", role: .cancel) {}
            }
        }
        .task { await batch.run() }
        .onDisappear { batch.deleteFiles() }
    }

    private var actions: some View {
        Menu("More", systemImage: "ellipsis") {
            if let current {
                Button("Copy Text", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = current.text
                }
                Button("Save to Photos", systemImage: "square.and.arrow.down") { save([current]) }
            }
            if batch.results.count > 1 {
                Button("Save All \(batch.results.count) to Photos", systemImage: "square.and.arrow.down.on.square") {
                    save(batch.results)
                }
            }
        }
        .disabled(batch.results.isEmpty)
    }

    private func save(_ results: [PictureBatch.Result]) {
        Task { message = await PhotoSaver.save(results.map(\.translated)) }
    }
}

private struct PicturePage: View {
    let picture: PictureBatch.Picture
    let onTurnOn: (String) -> Void
    let onGoWithout: (String) -> Void

    @State private var showsOriginal = false
    /// Read from disk only while the page is near the screen.
    @State private var image: UIImage?

    private var file: URL? {
        if case .done(let result) = picture.state, !showsOriginal { return result.translated }
        return picture.original
    }

    private var isDone: Bool {
        if case .done = picture.state { true } else { false }
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                if let image {
                    ZoomableImage(image: image, analysis: nil) {
                        if isDone { showsOriginal.toggle() }
                    }
                    .opacity(isDone ? 1 : 0.35)
                    .accessibilityElement()
                    .accessibilityLabel(isDone && !showsOriginal ? "Translated" : "Original")
                    .accessibilityAction(named: "Switch version") { if isDone { showsOriginal.toggle() } }
                }
                status
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if case .done(let result) = picture.state {
                Text(result.note ?? (showsOriginal ? "Original. Tap to see the translation." : "Tap to see the original."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
        }
        .task(id: file) {
            guard let file else { return }
            image = await Task.detached { ImageScaler.open(file) }.value
        }
        .onDisappear { image = nil }
    }

    @ViewBuilder
    private var status: some View {
        switch picture.state {
        case .done:
            EmptyView()
        case .waiting:
            label("Waiting…")
        case .working(let stage):
            label(stage.rawValue, isWorking: true)
        case .failed(let message):
            card { Text(message) }
        case .languageOff(let code):
            let name = SupportedLanguage.promptName(forCode: code)
            card {
                Text("This looks like \(name), which is off in TapGloss.")
                Button("Turn On \(name)") { onTurnOn(code) }
                    .buttonStyle(.borderedProminent)
                Button("Translate Without It") { onGoWithout(code) }
            }
        }
    }

    private func label(_ text: String, isWorking: Bool = false) -> some View {
        HStack(spacing: 10) {
            if isWorking { ProgressView() }
            Text(text)
        }
        .font(.callout.weight(.semibold))
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: Capsule())
        .accessibilityElement(children: .combine)
    }

    private func card(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 14, content: content)
            .font(.callout)
            .multilineTextAlignment(.center)
            .padding(20)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(32)
    }
}
