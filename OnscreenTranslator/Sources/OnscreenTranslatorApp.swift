import SwiftUI

@main
struct OnscreenTranslatorApp: App {
    @StateObject private var settings = SettingsStore()
    @StateObject private var history = TranslationHistory.shared
    @AppStorage(Keys.didCompleteSetup) private var didCompleteSetup = false

    var body: some Scene {
        WindowGroup {
            Group {
                if didCompleteSetup {
                    ContentView()
                } else {
                    SetupView()
                }
            }
            .task { await LanguageCatalog.shared.load() }
            .environmentObject(settings)
            .environmentObject(history)
            .mountAppleTranslationHost()
        }
    }
}
