import CoreLocation
import Foundation

/// "La Tournée": three places to walk between. Kept on this phone.
struct Tour: Codable, Equatable {
    enum Visit: Equatable { case checked, finished, tooFar(meters: Double), unsure }

    private(set) var stops: [Hatchery.Egg] = []
    private(set) var visited: Set<Int> = []
    /// Tours finished so far.
    private(set) var finished = 0

    static let walk = 2500.0  // metres, first stop to last, as the crow flies

    var isDone: Bool { !stops.isEmpty && visited.count == stops.count }

    /// Metres from the first stop to the last.
    var length: Double { zip(stops, stops.dropFirst()).reduce(0) { $0 + Self.meters($1.0.restaurant, $1.1.restaurant) } }

    /// From a random start, always the closest next place. Nil when no three places are close enough.
    static func plan(among places: [Restaurant]) -> [Restaurant]? {
        for start in places.shuffled() {
            var route = [start], length = 0.0
            while route.count < 3 {
                let last = route[route.count - 1]
                guard let next = places.filter({ place in !route.contains { $0.id == place.id } })
                    .min(by: { meters(last, $0) < meters(last, $1) }) else { return nil }
                length += meters(last, next)
                route.append(next)
            }
            if length <= walk { return route }
        }
        return nil
    }

    mutating func begin(_ places: [Restaurant]) { (stops, visited) = (places.map(Hatchery.Egg.init), []) }

    mutating func clear() { (stops, visited) = ([], []) }

    /// Same rule as the egg: within 150 m, and a vague fix proves nothing.
    mutating func visit(_ id: Int, from location: CLLocation) -> Visit? {
        guard let stop = stops.first(where: { $0.id == id }), !visited.contains(id) else { return nil }
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 100 else { return .unsure }
        let meters = location.distance(from: CLLocation(latitude: stop.lat, longitude: stop.lng))
        guard meters <= 150 else { return .tooFar(meters: meters) }
        visited.insert(id)
        guard isDone else { return .checked }
        finished += 1
        return .finished
    }

    static func meters(_ a: Restaurant, _ b: Restaurant) -> Double {
        CLLocation(latitude: a.lat, longitude: a.lng).distance(from: CLLocation(latitude: b.lat, longitude: b.lng))
    }

    private static let key = "tour"
    static func load(from store: UserDefaults = .standard) -> Tour {
        store.data(forKey: key).flatMap { try? JSONDecoder().decode(Tour.self, from: $0) } ?? Tour()
    }
    func save(in store: UserDefaults = .standard) { store.set(try? JSONEncoder().encode(self), forKey: Self.key) }
}
