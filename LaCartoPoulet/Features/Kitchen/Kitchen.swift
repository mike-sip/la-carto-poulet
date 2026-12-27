import ActivityKit
import Foundation
import Observation
import UserNotifications

/// A way of cooking a whole chicken. Times are a guide: only 74 °C inside says it is done.
enum Cooking: String, Codable, CaseIterable, Identifiable {
    case oven = "Rôti au four", pot = "En cocotte", flat = "En crapaudine"
    var id: String { rawValue }

    var minutesPerKilo: Int { switch self { case .oven: 50; case .pot: 60; case .flat: 40 } }
    var setting: String {
        switch self {
        case .oven: "Four à 200 °C, dans un plat"
        case .pot: "Four à 180 °C, couvercle fermé"
        case .flat: "Four à 210 °C, poulet ouvert et aplati"
        }
    }
    /// Minutes between two bastings; nil under a lid.
    var basting: Int? { self == .pot ? nil : 20 }

    /// Rounded up to 5 minutes, and never under half an hour.
    func minutes(grams: Int) -> Int { max((grams * minutesPerKilo + 4999) / 5000 * 5, 30) }
}

struct CookingTimer: Codable, Equatable {
    let cooking: Cooking
    let start: Date
    let end: Date

    init(_ cooking: Cooking, grams: Int, start: Date) {
        (self.cooking, self.start) = (cooking, start)
        end = start.addingTimeInterval(Double(cooking.minutes(grams: grams)) * 60)
    }

    /// When to baste, not in the last ten minutes: the skin must crisp.
    var bastings: [Date] {
        guard let step = cooking.basting else { return [] }
        return Array(stride(from: start.addingTimeInterval(Double(step) * 60), through: end.addingTimeInterval(-600), by: Double(step) * 60))
    }
}

@Observable @MainActor final class Kitchen {
    private(set) var timer: CookingTimer?
    /// The timer runs, but the phone will stay silent.
    private(set) var isSilent = false
    private let store: UserDefaults
    private static let key = "cookingTimer", prefix = "cooking-"

    init(store: UserDefaults = .standard) {
        self.store = store
        timer = store.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(CookingTimer.self, from: $0) }
    }

    func start(_ cooking: Cooking, grams: Int) async {
        let timer = CookingTimer(cooking, grams: grams, start: .now)
        await stop()
        self.timer = timer
        store.set(try? JSONEncoder().encode(timer), forKey: Self.key)
        // Refused by the user or unavailable: the timer still runs in the app.
        _ = try? Activity.request(attributes: CookingActivity(title: cooking.rawValue, start: timer.start, end: timer.end),
                                  content: .init(state: .init(), staleDate: timer.end))
        let center = UNUserNotificationCenter.current()
        isSilent = (try? await center.requestAuthorization(options: [.alert, .sound])) != true
        guard !isSilent, self.timer == timer else { return }  // stopped while the question was on screen
        for (index, date) in timer.bastings.enumerated() {
            await notify("\(index)", at: date, title: "Arrose-moi ça !", body: "Une cuillère de jus sur le poulet, et on referme.")
        }
        await notify("end", at: timer.end, title: "Cocorico, c'est l'heure !",
                     body: "Vérifie 74 °C au plus épais de la cuisse, puis laisse reposer 10 minutes.")
        if self.timer != timer { await clearNotifications() }
    }

    func checkSilence() async {
        isSilent = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    func stop() async {
        timer = nil
        store.removeObject(forKey: Self.key)
        await clearNotifications()
        for activity in Activity<CookingActivity>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    private func clearNotifications() async {
        let center = UNUserNotificationCenter.current()
        let mine = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
        center.removePendingNotificationRequests(withIdentifiers: mine)
    }

    private func notify(_ id: String, at date: Date, title: String, body: String) async {
        let content = UNMutableNotificationContent()
        (content.title, content.body, content.sound) = (title, body, .default)
        guard date > .now else { return }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: date.timeIntervalSinceNow, repeats: false)
        try? await UNUserNotificationCenter.current().add(.init(identifier: Self.prefix + id, content: content, trigger: trigger))
    }
}

/// iOS hides notifications while their app is open: the kitchen's must be heard anyway.
final class LoudNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = LoudNotifications()
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
}
