import Foundation
import Testing
@testable import LaCartoPoulet

struct NearbyPlacesTests {
    @Test func knowsWhatIsOpenAndSavesOnlyChanges() throws {
        let store = try #require(UserDefaults(suiteName: "NearbyPlacesTests-\(UUID())"))
        let monday = try Date("2026-12-21T09:00:00+01:00", strategy: .iso8601)
        let nearby = NearbyPlaces(places: [.init(name: "Matin", openHours: [[480, 600]], timezone: nil),
                                           .init(name: "Soir", openHours: [[1080, 1380]], timezone: nil)])
        #expect(nearby.open(at: monday).map(\.name) == ["Matin"])
        #expect(nearby.open(at: monday.addingTimeInterval(6 * 3600)).isEmpty)
        #expect(nearby.save(to: store))
        #expect(!nearby.save(to: store))
        #expect(NearbyPlaces.load(from: store) == nearby)
    }
}
