import CoreLocation
import Foundation
import Testing
@testable import LaCartoPoulet

private func date(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }

private func tasting(_ id: Int, _ day: String, city: String? = "Lyon", stars: Int = 3, kind: String = "fast_food", cuisine: String? = nil) -> Tasting {
    Tasting(restaurant: Restaurant(id: id, name: "Poulet \(id)", kind: kind, address: nil, city: city, lat: 45.75, lng: 4.84),
            stars: stars, date: date(day), cuisine: cuisine)
}

struct HatcheryTests {
    private let lyon = Restaurant(id: 1, name: "Le Poulet Doré", kind: "fast_food", address: nil, city: "Lyon", lat: 45.75, lng: 4.84)
    private let tuesday = date("2026-11-17T14:00:00+01:00")

    private func fix(_ lat: Double, _ lng: Double, accuracy: Double = 10) -> CLLocation {
        CLLocation(coordinate: .init(latitude: lat, longitude: lng), altitude: 0, horizontalAccuracy: accuracy, verticalAccuracy: 1, timestamp: .now)
    }

    @Test func hatchesOnlyThere() {
        var hatchery = Hatchery()
        #expect(hatchery.visit(from: fix(45.75, 4.84), on: tuesday) == nil)
        hatchery.keep(lyon)
        guard case .tooFar = hatchery.visit(from: fix(45.76, 4.84), on: tuesday) else { Issue.record("should be too far"); return }
        #expect(hatchery.visit(from: fix(45.75, 4.84, accuracy: 900), on: tuesday) == .unsure)
        #expect(hatchery.egg?.id == 1)
        #expect(hatchery.visit(from: fix(45.7505, 4.84), on: tuesday) == .hatched(.classic))
        #expect(hatchery.egg == nil && hatchery.count(.classic) == 1)
        #expect(hatchery.hasHatched(at: 1) && !hatchery.hasHatched(at: 2))
    }

    @Test func theChickDependsOnTheVisit() {
        func chick(_ day: String, at place: Restaurant? = nil) -> Hatchery.Chick { .hatched(at: place ?? lyon, on: date(day)) }
        #expect(chick("2026-11-17T23:00:00+01:00") == .night)
        #expect(chick("2026-11-17T11:00:00+01:00") == .early)
        #expect(chick("2026-11-22T14:00:00+01:00") == .sunday)
        #expect(chick("2026-12-25T23:00:00+01:00") == .festive)
        var reunion = Restaurant(id: 2, name: "Pizza Uno", kind: "fast_food", address: nil, city: nil, lat: -20.9, lng: 55.45)
        reunion.timezone = "Indian/Reunion"
        #expect(chick("2026-11-17T14:00:00+04:00", at: reunion) == .overseas)
        #expect(chick("2026-12-31T21:00:00Z", at: reunion) == .festive)  // already 1 January there
    }

    @Test func survivesARestart() throws {
        let store = try #require(UserDefaults(suiteName: "HatcheryTests-\(UUID())"))
        var hatchery = Hatchery()
        hatchery.keep(lyon)
        hatchery.save(in: store)
        #expect(Hatchery.load(from: store) == hatchery)
    }
}

struct DiscoveriesTests {
    @Test(arguments: [("chicken;korean", "Bonchon", ChickenStyle.korean), ("", "Frango Rei", .portuguese), ("chicken", "Chez Paul", .classic),
                      ("fried_chicken", "KFC", .fried), ("", "Rôtisserie du Port", .roasted), ("", "Poulet Braisé d'Abidjan", .african)])
    func readsTheStyle(_ cuisine: String, _ name: String, _ style: ChickenStyle) {
        #expect(ChickenStyle(cuisine: cuisine, name: name) == style)
    }

    @Test func theChallengeChangesEveryWeekAndCountsThisWeekOnly() {
        let old = tasting(1, "2026-01-02T12:00:00+01:00"), new = tasting(2, "2026-01-06T12:00:00+01:00")
        let first = WeeklyChallenge(tastings: [old], now: date("2026-01-07T12:00:00+01:00"))
        #expect(!first.isDone)
        #expect(WeeklyChallenge(tastings: [old, new], now: date("2026-01-11T23:00:00+01:00")) == WeeklyChallenge(tastings: [new], now: date("2026-01-05T00:00:00+01:00")))
        #expect(WeeklyChallenge(tastings: [old, new], now: date("2026-01-07T12:00:00+01:00")).isDone)
        #expect(WeeklyChallenge(tastings: [], now: date("2026-01-12T00:00:00+01:00")).text != first.text)
    }

    @Test func aNewCityMustBeNew() {
        let secondWeek = date("2026-01-14T12:00:00+01:00"), old = tasting(1, "2026-01-02T12:00:00+01:00")
        #expect(!WeeklyChallenge(tastings: [old, tasting(2, "2026-01-13T12:00:00+01:00")], now: secondWeek).isDone)
        #expect(WeeklyChallenge(tastings: [old, tasting(2, "2026-01-13T12:00:00+01:00", city: "Paris")], now: secondWeek).isDone)
    }

    @Test func theYearCountsThisYearOnly() {
        let all = [tasting(1, "2025-06-01T12:00:00+02:00", stars: 5), tasting(2, "2026-06-01T12:00:00+02:00", stars: 4, cuisine: "fried_chicken"),
                   tasting(3, "2026-07-01T12:00:00+02:00", city: "Paris", stars: 2, cuisine: "fried_chicken")]
        let year = YearInChicken(tastings: all, now: date("2026-12-25T12:00:00+01:00"))
        #expect(year?.count == 2 && year?.cities == 2 && year?.style == .fried && year?.best == "Poulet 2")
        #expect(YearInChicken(tastings: [all[0]], now: date("2026-12-25T12:00:00+01:00")) == nil)
    }
}
