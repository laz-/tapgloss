import SwiftUI

@main
struct OnscreenTranslatorApp: App {
    @StateObject private var settings = SettingsStore.shared
    @StateObject private var history = TranslationHistory.shared
    /// A picture chosen or pasted in the app.
    @State private var incoming: IncomingImage?
    @AppStorage(Keys.didCompleteSetup) private var didCompleteSetup = false

    @Environment(\.scenePhase) private var scenePhase

    init() {
        AppleTranslationCoordinator.shared.isHostVisible = {
            UIApplication.shared.applicationState != .background
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if didCompleteSetup {
                    ContentView(incoming: $incoming)
                } else {
                    SetupView()
                }
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active {
                    ShareBox.collect(into: history, settings: settings)
                    Task { await LanguageDownloads.shared.addFinished(to: settings) }
                }
                ShareBox.publishSettings()
            }
            .task { ShortcutSetup.recordEarlierRun(from: history.records) }
            .task {
                await LanguageCatalog.shared.load()
                await settings.chooseVariants(among: LanguageCatalog.shared.targets)
                ShareBox.publishSettings()
            }
            .environmentObject(settings)
            .environmentObject(history)
            .mountAppleTranslationHost()
        }
    }
}
