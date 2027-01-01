import SwiftUI

@main
struct OnscreenTranslatorApp: App {
    @StateObject private var settings = SettingsStore.shared
    @StateObject private var history = TranslationHistory.shared
    /// A picture opened from another app's share sheet.
    @State private var incoming: IncomingImage?
    @AppStorage(Keys.didCompleteSetup) private var didCompleteSetup = false

    var body: some Scene {
        WindowGroup {
            Group {
                if didCompleteSetup {
                    ContentView(incoming: $incoming)
                } else {
                    SetupView()
                }
            }
            // Waits here if setup isn't finished yet.
            .onOpenURL { incoming = IncomingImage(opening: $0) }
            .task { ShortcutSetup.recordEarlierRun(from: history.records) }
            .task { await LanguageCatalog.shared.load() }
            .environmentObject(settings)
            .environmentObject(history)
            .mountAppleTranslationHost()
        }
    }
}
