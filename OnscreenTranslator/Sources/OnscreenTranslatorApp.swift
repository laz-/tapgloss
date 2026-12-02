import SwiftUI

@main
struct OnscreenTranslatorApp: App {
    @StateObject private var settings = SettingsStore()
    @StateObject private var history = TranslationHistory()
    @StateObject private var quick = QuickResult.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settings)
                .environmentObject(history)
                .mountAppleTranslationHost()
                .fullScreenCover(isPresented: quick.isPresented) { QuickResultView(model: quick) }
                .onChange(of: scenePhase) { phase in
                    if phase == .background { quick.dismiss() }
                }
        }
    }
}
