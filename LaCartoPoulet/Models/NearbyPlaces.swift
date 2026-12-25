import Foundation

/// The places last seen on the map, shared with the widget through the app group. No position of the user in it.
struct NearbyPlaces: Codable, Equatable {
    struct Place: Codable, Equatable {
        let name: String
        let openHours: [[Int]]
        let timezone: String?
        var hours: OpeningHours? { OpeningHours(openHours, timeZone: timezone) }
    }

    let places: [Place]

    func open(at date: Date) -> [Place] { places.filter { $0.hours?.isOpen(at: date) == true } }

    private static let key = "nearbyPlaces"
    static var shared: UserDefaults? { UserDefaults(suiteName: "group.fr.lacartopoulet.app") }

    static func load(from store: UserDefaults? = shared) -> NearbyPlaces? {
        store?.data(forKey: key).flatMap { try? JSONDecoder().decode(NearbyPlaces.self, from: $0) }
    }

    /// False when nothing changed, so the widget isn't redrawn for nothing.
    func save(to store: UserDefaults? = shared) -> Bool {
        guard self != Self.load(from: store), let data = try? JSONEncoder().encode(self) else { return false }
        store?.set(data, forKey: Self.key)
        return true
    }
}
