import CoreLocation
import Foundation

/// The egg from a roulette pick and the chicks already hatched. Everything stays on this phone.
struct Hatchery: Codable, Equatable {
    struct Egg: Codable, Equatable {
        let id: Int
        let name: String
        let kind: String
        let city: String?
        let lat: Double
        let lng: Double
        let timezone: String?

        init(_ place: Restaurant) {
            (id, name, kind, city) = (place.id, place.name, place.kind, place.city)
            (lat, lng, timezone) = (place.lat, place.lng, place.timezone)
        }

        var restaurant: Restaurant {
            Restaurant(id: id, name: name, kind: kind, address: nil, city: city, lat: lat, lng: lng, timezone: timezone)
        }
    }

    enum Chick: String, Codable, CaseIterable, Identifiable {
        case festive, overseas, night, early, sunday, classic
        var id: String { rawValue }

        var name: String {
            switch self {
            case .festive: "Poussin de fête"
            case .overseas: "Poussin des îles"
            case .night: "Poussin de nuit"
            case .early: "Poussin lève-tôt"
            case .sunday: "Poussin du dimanche"
            case .classic: "Poussin classique"
            }
        }

        var hint: String {
            switch self {
            case .festive: "Le 24, le 25, le 31 décembre ou le 1er janvier"
            case .overseas: "Dans un resto d'outre-mer"
            case .night: "Après 22 h"
            case .early: "Avant midi"
            case .sunday: "Un dimanche"
            case .classic: "N'importe quand"
            }
        }

        var symbol: String {
            switch self {
            case .festive: "party.popper.fill"
            case .overseas: "beach.umbrella.fill"
            case .night: "moon.stars.fill"
            case .early: "sunrise.fill"
            case .sunday: "cup.and.saucer.fill"
            case .classic: "bird.fill"
            }
        }

        /// The rarest that fits, in the place's own time.
        static func hatched(at place: Restaurant, on date: Date) -> Chick {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = place.timezone.flatMap(TimeZone.init(identifier:)) ?? TimeZone(identifier: "Europe/Paris")!
            let now = calendar.dateComponents([.month, .day, .hour, .weekday], from: date)
            if [[12, 24], [12, 25], [12, 31], [1, 1]].contains([now.month!, now.day!]) { return .festive }
            if !(41...52).contains(place.lat) || !(-6...10).contains(place.lng) { return .overseas }
            if now.hour! >= 22 || now.hour! < 5 { return .night }
            if now.hour! < 12 { return .early }
            return now.weekday == 1 ? .sunday : .classic
        }
    }

    enum Visit: Equatable { case hatched(Chick), tooFar(meters: Double), unsure }

    private(set) var egg: Egg?
    /// How many of each.
    private(set) var chicks: [String: Int] = [:]

    /// Every chick, first hatched first, so that each keeps its place in the yard. Nil in data saved before v1.6.
    private var hatchOrder: [Chick]?
    var flock: [Chick] { hatchOrder ?? Chick.allCases.flatMap { Array(repeating: $0, count: count($0)) } }

    /// One chick per place, or staying at one table would fill the collection.
    private var hatchedAt: Set<Int> = []

    func hasHatched(at id: Int) -> Bool { hatchedAt.contains(id) }

    func count(_ chick: Chick) -> Int { chicks[chick.rawValue] ?? 0 }

    /// One egg at a time: a new one replaces it.
    mutating func keep(_ place: Restaurant) { egg = Egg(place) }

    /// Hatches the egg within 150 m of the place. A vague fix proves nothing either way.
    mutating func visit(from location: CLLocation, on date: Date) -> Visit? {
        guard let egg else { return nil }
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 100 else { return .unsure }
        let meters = location.distance(from: CLLocation(latitude: egg.lat, longitude: egg.lng))
        guard meters <= 150 else { return .tooFar(meters: meters) }
        let chick = Chick.hatched(at: egg.restaurant, on: date)
        hatchOrder = flock + [chick]
        chicks[chick.rawValue, default: 0] += 1
        hatchedAt.insert(egg.id)
        self.egg = nil
        return .hatched(chick)
    }

    private static let key = "hatchery"

    static func load(from store: UserDefaults = .standard) -> Hatchery {
        store.data(forKey: key).flatMap { try? JSONDecoder().decode(Hatchery.self, from: $0) } ?? Hatchery()
    }

    func save(in store: UserDefaults = .standard) { store.set(try? JSONEncoder().encode(self), forKey: Self.key) }
}
