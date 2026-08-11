import Foundation
import Combine

@MainActor
final class PreferencesStore: ObservableObject {
    static let shared = PreferencesStore()

    @Published var preferences: AppPreferences {
        didSet { save() }
    }

    private init() {
        if let data = try? Data(contentsOf: AppPaths.preferencesURL),
           let prefs = try? JSONDecoder().decode(AppPreferences.self, from: data) {
            preferences = prefs
        } else {
            preferences = AppPreferences()
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        try? data.write(to: AppPaths.preferencesURL, options: .atomic)
    }

    func resetSystemPrompt() {
        preferences.systemPrompt = AppPreferences.defaultSystemPrompt
    }
}
