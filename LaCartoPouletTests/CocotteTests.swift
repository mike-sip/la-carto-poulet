import Foundation
import Testing
@testable import LaCartoPoulet

private func place(_ id: Int, hours: [[Int]]? = nil) -> Restaurant {
    var place = Restaurant(id: id, name: "Poulet \(id)", kind: "fast_food", address: nil, city: nil, lat: 0, lng: 0)
    place.openHours = hours
    return place
}

private let always = [[0, 10080]]
/// Monday noon in Paris; `mornings` is closed by then.
private let noon = try! Date("2026-12-21T12:00:00+01:00", strategy: .iso8601)
private let mornings = [[480, 600]]

struct RouletteTests {
    @Test func prefersOpenPlaces() {
        let draw = Roulette.draw(from: [place(1, hours: always), place(2), place(3, hours: mornings)], at: noon, previous: nil)
        #expect(draw?.restaurants.map(\.id) == [1])
        #expect(draw?.areOpen == true)
    }

    @Test func fallsBackToUnknownHoursNeverToClosed() {
        let draw = Roulette.draw(from: [place(2), place(3, hours: mornings)], at: noon, previous: nil)
        #expect(draw?.restaurants.map(\.id) == [2])
        #expect(draw?.areOpen == false)
        #expect(Roulette.draw(from: [place(3, hours: mornings)], at: noon, previous: nil) == nil)
    }

    @Test func avoidsThePreviousPickWhenItCan() {
        let two = [place(1, hours: always), place(2, hours: always)]
        #expect(Roulette.draw(from: two, at: noon, previous: 1)?.restaurants.map(\.id) == [2])
        #expect(Roulette.draw(from: [two[0]], at: noon, previous: 1)?.restaurants.map(\.id) == [1])
    }

    @Test func onlyAPickEarnsAGoldenStamp() throws {
        let name = "RouletteTests-\(UUID())"
        let store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        #expect(!Roulette.reward(7, in: store))
        Roulette.remember(7, in: store)
        #expect(!Roulette.isGolden(7, in: store))  // picked, not rated yet
        #expect(Roulette.reward(7, in: store))
        #expect(Roulette.isGolden(7, in: store))
        #expect(!Roulette.isGolden(8, in: store))
    }
}

struct CocotteTests {
    @Test func saysWhenToComeBack() throws {
        let hours = try #require(OpeningHours(mornings, timeZone: nil))
        #expect(CocotteLines.closed(hours, at: noon) == "Chut, ça dort ici. Reviens lundi à 8h.")
    }

    @Test(arguments: [CocotteNode.Gesture.blink, .look, .hello, .talk, .grimace, .cheer, .lay])
    func gesturesStartAndEndStandingStill(gesture: CocotteNode.Gesture) throws {
        let end = try #require(gesture.duration)
        #expect(CocotteNode.pose(gesture, at: end) == .rest)
        for moment in [0, end - 0.001] {
            let pose = CocotteNode.pose(gesture, at: moment)
            #expect(abs(pose.lift) < 0.02 && abs(pose.turn) < 0.02 && abs(pose.rightWing) < 0.02 && abs(pose.eyes - 1) < 0.1)
        }
    }
}

private struct FakeCarnet: CarnetRepository {
    let count: Int
    func tastings() async throws -> [Tasting] { (0..<count).map { Tasting(restaurant: place($0), stars: 4) } }
    func ranking(city: String) async throws -> [Ranking] { [] }
}

@MainActor struct CocotteCarnetTests {
    @Test(arguments: [(0, nil), (7, "Encore 3 restos et tu as ton badge « 10 poulets »."),
                      (9, "Encore 1 resto et tu as ton badge « 10 poulets »."),
                      (12, "Encore 5 villes et tu as ton badge « 5 villes ».")])
    func announcesTheClosestBadge(count: Int, line: String?) async {
        let model = CarnetViewModel(repository: FakeCarnet(count: count))
        await model.load()
        #expect(model.cocotteLine == line)
    }
}
