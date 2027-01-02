import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var history: TranslationHistory
    @EnvironmentObject private var settings: SettingsStore
    @State private var confirmClear = false
    @State private var sizeText = ""
    @State private var search = ""

    private var matches: [TranslationRecord] {
        let wanted = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return wanted.isEmpty ? history.records : history.records.filter { $0.contains(wanted) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if history.records.isEmpty {
                    emptyState
                } else {
                    list
                }
            }
            .navigationTitle("History")
        }
    }

    private var list: some View {
        List {
            Section {
                ForEach(matches) { record in
                    NavigationLink {
                        HistoryDetailView(record: record)
                    } label: {
                        HistoryRow(record: record)
                    }
                }
                .onDelete { offsets in
                    offsets.map { matches[$0] }.forEach(history.remove)
                }
            } footer: {
                if search.isEmpty, !settings.saveHistory {
                    Text("New translations aren't being saved.")
                }
            }
        }
        .searchable(text: $search, prompt: "Search text or app")
        .overlay {
            if matches.isEmpty { ContentUnavailableView.search(text: search) }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Clear All") { confirmClear = true }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Text(sizeText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .accessibilityLabel("Storage used: \(sizeText)")
            }
            // It isn't a button, so it shouldn't look like one.
            .sharedBackgroundVisibility(.hidden)
        }
        .task(id: history.records.count) {
            let bytes = await Task.detached { ImageStorage.totalBytes() }.value
            sizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        }
        .confirmationDialog("Clear all history?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear All", role: .destructive) { history.clear() }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if settings.saveHistory {
            ContentUnavailableView(
                "No History",
                systemImage: "clock",
                description: Text("Screens you translate will appear here.")
            )
        } else {
            ContentUnavailableView {
                Label("History Is Off", systemImage: "clock")
            } description: {
                Text("Turn it on to keep screenshots and translations on this iPhone.")
            } actions: {
                Button("Turn On History") { settings.saveHistory = true }
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

private struct HistoryRow: View {
    let record: TranslationRecord
    @State private var thumbnail: UIImage?

    private var lines: [Substring] { record.translatedText?.split(separator: "\n") ?? [] }

    /// Without an app name, the first line of the screen stands in for it.
    private var title: String { record.sourceApp ?? lines.first.map(String.init) ?? String(localized: "Picture") }

    private var snippet: String? {
        let rest = lines.dropFirst(record.sourceApp == nil ? 1 : 0)
        return rest.isEmpty ? nil : rest.prefix(4).joined(separator: " ")
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Color(.tertiarySystemFill)
                if let thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFill()
                }
            }
            .frame(width: 48, height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                if let snippet {
                    Text(snippet)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Text([
                    record.createdAt.formatted(date: .abbreviated, time: .shortened),
                    record.languagePair ?? "→ \(record.targetLanguage)"
                ].joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: record.id) {
            let name = record.outputImageName
            thumbnail = await Task.detached { ImageStorage.thumbnail(name: name, maxPixels: 480) }.value
        }
    }
}

extension TranslationRecord {
    /// Whether the app name or the text, before or after, has `text` in it.
    func contains(_ text: String) -> Bool {
        [sourceApp, translatedText, originalText].contains {
            $0?.localizedStandardContains(text) ?? false
        }
    }
}
