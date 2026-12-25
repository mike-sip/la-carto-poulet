import AppIntents
import Observation

/// Asks the map to start the roulette: from Siri, the Action button or the widget.
@Observable @MainActor final class RouletteRequest {
    static let shared = RouletteRequest()
    var isPending = false
}

struct RouletteIntent: AppIntent {
    static let title: LocalizedStringResource = "Choisis un resto poulet"
    static let description = IntentDescription("Cocotte choisit pour toi un resto poulet ouvert sur la carte.")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        RouletteRequest.shared.isPending = true
        return .result()
    }
}

/// Siri needs the app's name in every phrase.
struct PouletShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: RouletteIntent(),
                    phrases: ["J'ai faim avec \(.applicationName)", "Choisis un resto avec \(.applicationName)",
                              "Lance la roulette de \(.applicationName)"],
                    shortTitle: "Roulette du poulet", systemImageName: "dice.fill")
    }
}
