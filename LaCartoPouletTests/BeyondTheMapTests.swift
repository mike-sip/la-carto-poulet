import CoreLocation
import Foundation
import Testing
@testable import LaCartoPoulet

private func place(_ id: Int, lat: Double = 45.75, lng: Double = 4.84) -> Restaurant {
    Restaurant(id: id, name: "Poulet \(id)", kind: "fast_food", address: nil, city: "Lyon", lat: lat, lng: lng)
}

private func store() -> UserDefaults {
    let name = UUID().uuidString
    let store = UserDefaults(suiteName: name)!
    store.removePersistentDomain(forName: name)
    return store
}

struct CrunchTests {
    private let rate = 44_100.0

    /// Five seconds of faint noise with short, sharp bursts in it.
    private func sound(bursts: Int, strength: Float) -> [Float] {
        var random = SystemRandomNumberGenerator()
        var samples = (0..<Int(rate * 5)).map { _ in Float.random(in: -0.001...0.001, using: &random) }
        for burst in 0..<bursts {
            let start = Int(rate * 5) / max(bursts, 1) * burst + 500
            for i in start..<start + 400 { samples[i] += Float.random(in: -strength...strength, using: &random) }
        }
        return samples
    }

    @Test func silenceNoiseAndHumScoreNothing() {
        #expect(Crunch(samples: [], sampleRate: rate).score == 0)
        #expect(Crunch(samples: Array(repeating: 0, count: Int(rate * 5)), sampleRate: rate).score == 0)
        #expect(Crunch(samples: sound(bursts: 0, strength: 0), sampleRate: rate).score == 0)
        let hum = (0..<Int(rate * 5)).map { Float(sin(Double($0) / rate * 2 * .pi * 120)) * 0.5 }
        #expect(Crunch(samples: hum, sampleRate: rate).score == 0)
    }

    @Test func faintTapsInDeadSilenceScoreNothing() {
        var samples = [Float](repeating: 0, count: Int(rate * 5))
        for tap in 0..<8 { for i in 0..<400 { samples[tap * 25_000 + 500 + i] = i.isMultiple(of: 2) ? 0.0004 : -0.0004 } }
        #expect(Crunch(samples: samples, sampleRate: rate).score == 0)
    }

    @Test func moreAndLouderBurstsScoreHigher() {
        let shy = Crunch(samples: sound(bursts: 6, strength: 0.01), sampleRate: rate).score
        let good = Crunch(samples: sound(bursts: 20, strength: 0.05), sampleRate: rate).score
        let huge = Crunch(samples: sound(bursts: 40, strength: 0.6), sampleRate: rate).score
        #expect(0 < shy && shy < good && good < huge && huge <= 100)
        #expect(huge >= 95)
    }

    @Test func theScoreReplacesAnEarlierOneInTheComment() {
        #expect(Crunch(score: 80).added(to: "") == "Croustimètre : 80/100.")
        #expect(Crunch(score: 90).added(to: "Top ! Croustimètre : 80/100.") == "Top ! Croustimètre : 90/100.")
    }
}

struct CookingTests {
    @Test func timesFollowWeightAndNeverGoUnderHalfAnHour() {
        #expect(Cooking.oven.minutes(grams: 1500) == 75)
        #expect(Cooking.pot.minutes(grams: 1550) == 95)  // 93 rounded up
        #expect(Cooking.flat.minutes(grams: 500) == 30)
    }

    @Test func bastingStopsBeforeTheEnd() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let minutes = { (timer: CookingTimer) in timer.bastings.map { $0.timeIntervalSince(start) / 60 } }
        #expect(minutes(CookingTimer(.oven, grams: 1500, start: start)) == [20, 40, 60])
        #expect(minutes(CookingTimer(.flat, grams: 1600, start: start)) == [20, 40])  // 65 min: not at 60
        #expect(minutes(CookingTimer(.pot, grams: 1500, start: start)).isEmpty)
    }
}

struct TourTests {
    @Test func plansThreeCloseDistinctPlaces() throws {
        let near = [place(1), place(2, lat: 45.754), place(3, lat: 45.758)], far = place(4, lat: 48.85)
        for _ in 0..<20 {
            #expect(try #require(Tour.plan(among: near + [far])).map(\.id).sorted() == [1, 2, 3])
        }
        #expect(Tour.plan(among: Array(near.prefix(2)) + [far]) == nil)
        #expect(Tour.plan(among: []) == nil)
    }

    @Test func everyStopNeedsAVisit() {
        var tour = Tour()
        tour.begin([place(1), place(2, lat: 45.754), place(3, lat: 45.758)])
        func fix(_ lat: Double, accuracy: Double = 10) -> CLLocation {
            CLLocation(coordinate: .init(latitude: lat, longitude: 4.84), altitude: 0, horizontalAccuracy: accuracy, verticalAccuracy: 0, timestamp: .now)
        }
        #expect(tour.visit(1, from: fix(45.75, accuracy: 900)) == .unsure)
        if case .tooFar(let meters)? = tour.visit(2, from: fix(45.75)) { #expect(abs(meters - 445) < 10) } else { Issue.record("should be too far") }
        #expect(tour.visit(1, from: fix(45.75)) == .checked)
        #expect(tour.visit(1, from: fix(45.75)) == nil)
        #expect(tour.visit(2, from: fix(45.754)) == .checked)
        #expect(tour.visit(3, from: fix(45.758)) == .finished)
        #expect(tour.isDone && tour.finished == 1)
        let store = store()
        tour.save(in: store)
        #expect(Tour.load(from: store) == tour)
    }
}

struct FlockTests {
    @Test func earlierBirdsEatMore() {
        let tastings = (0..<8).map { Tasting(restaurant: place($0), stars: 4, date: Date(timeIntervalSinceReferenceDate: Double($0)), cuisine: $0 == 1 ? "korean" : nil) }
        let birds = Bird.flock([.night, .sunday, .classic], tastings: tastings.reversed())
        #expect(birds.map(\.meals) == [8, 7, 6])
        #expect(birds.map(\.stage) == [.hen, .pullet, .pullet])
        #expect(birds.map(\.plumage) == [.classic, .korean, .classic])
        #expect(birds[0].description == "Poule de nuit, plumage classique, 8 repas")
        #expect(Bird.flock([.night], tastings: [])[0].stage == .chick)
    }

    @Test func chicksSavedBeforeTheYardKeepTheirPlace() throws {
        let saved = Data(#"{"chicks": {"night": 2, "classic": 1}, "hatchedAt": [1, 2, 3]}"#.utf8)
        var hatchery = try JSONDecoder().decode(Hatchery.self, from: saved)
        #expect(hatchery.flock == [.night, .night, .classic])
        hatchery.keep(place(9))
        let noon = ISO8601DateFormatter().date(from: "2026-03-29T12:00:00Z")!  // a Sunday
        #expect(hatchery.visit(from: CLLocation(latitude: 45.75, longitude: 4.84), on: noon) == .hatched(.sunday))
        #expect(hatchery.flock == [.night, .night, .classic, .sunday])
    }
}

@MainActor struct BandTests {
    private final class FakeBands: BandRepository, @unchecked Sendable {
        var band: Band?
        var failure: Error?
        func mine() async throws -> Band? { band }
        func create(name: Int) async throws { band = Band(name: name, code: "0123456789", members: [], places: []) }
        func join(_ code: String) async throws { if let failure { throw failure } }
        func leave() async throws { band = nil }
    }

    @Test func decodesAndFindsBeaksAndDisputes() throws {
        let json = #"""
        {"name": 6, "code": "0123456789",
         "members": [{"nickname": "A", "is_me": true, "total": 3, "month": 2}, {"nickname": "B", "is_me": false, "total": 9, "month": 2},
                     {"nickname": "C", "is_me": false, "total": 1, "month": 0}],
         "places": [{"id": 1, "name": "X", "kind": "fast_food", "address": null, "city": null, "lat": 45.7, "lng": 4.8,
                     "ratings": [{"nickname": "A", "stars": 5}, {"nickname": "B", "stars": 3}]}]}
        """#
        let band = try JSONDecoder().decode(Band.self, from: Data(json.utf8))
        #expect(band.title == "Les Fous du Pilon")
        #expect(band.goldenBeaks.map(\.nickname) == ["A", "B"])
        #expect(band.places[0].isDisputed)
        #expect(!Band.Place(restaurant: place(1), ratings: [.init(nickname: "A", stars: 1)]).isDisputed)
        #expect(Band(name: 0, code: "", members: [], places: []).goldenBeaks.isEmpty)
    }

    @Test func readsOnlyWellFormedLinks() {
        #expect(Band.code(fromLink: URL(string: "lacartopoulet://bande/0a1b2c3d4e")!) == "0A1B2C3D4E")
        #expect(Band.code(fromLink: URL(string: "lacartopoulet://bande/12")!) == nil)
        #expect(Band.code(fromLink: URL(string: "lacartopoulet://resto/0A1B2C3D4E")!) == nil)
    }

    @Test func explainsAWrongCodeAndLeaves() async {
        let bands = FakeBands(), model = BandModel(repository: bands)
        bands.failure = BandFailure.unknownCode
        await model.join("X")
        #expect(model.error?.contains("n'ouvre aucune bande") == true && model.isLoaded && !model.isWorking)
        await model.create(name: 2)
        #expect(model.band?.title == "Les Plumes Folles" && model.error == nil)
        await model.leave()
        #expect(model.band == nil)
    }
}

@MainActor struct CupTests {
    private final class FakeCup: CupRepository, @unchecked Sendable {
        var voters: [UUID] = []
        var fails = false
        func cup() async throws -> Cup? { CupTests.cup(round: 1, votes: (0, 0)) }
        func vote(match: Int, seed: Int, as voter: UUID) async throws {
            if fails { throw URLError(.notConnectedToInternet) }
            voters.append(voter)
        }
    }

    nonisolated private static func cup(round: Int, votes: (Int, Int)) -> Cup {
        Cup(month: "2026-12-01", round: round, endsAt: .now, matches: [
            .init(round: min(round, 3), match: 1, teams: [.init(seed: 3, city: "Lyon", votes: votes.0), .init(seed: 1, city: "Paris", votes: votes.1)])])
    }

    @Test func crownsLikeTheDatabase() {
        #expect(Self.cup(round: 4, votes: (2, 1)).champion?.city == "Lyon")
        #expect(Self.cup(round: 4, votes: (2, 2)).champion?.city == "Paris")
        #expect(Self.cup(round: 4, votes: (0, 0)).champion == nil)
        #expect(Self.cup(round: 3, votes: (2, 1)).champion == nil)
    }

    @Test func remembersMyVoteAndMyNumber() async throws {
        let store = store(), repository = FakeCup(), model = CupModel(repository: repository, store: store)
        await model.load()
        let match = try #require(model.cup?.current.first)
        await model.vote(match.teams[0], in: match)
        await model.vote(match.teams[1], in: match)
        #expect(Set(repository.voters).count == 1 && repository.voters.count == 2)
        #expect(CupModel(repository: repository, store: store).mine == ["cup-2026-12-01-1-1": 1])
        repository.fails = true
        await model.vote(match.teams[0], in: match)
        #expect(model.mine == ["cup-2026-12-01-1-1": 1] && model.error != nil)
    }
}

struct WindowStickerTests {
    @Test func needsTheCrown() {
        #expect(WindowSticker.isEarned(RatingStats(avgStars: 4, ratingCount: 3)))
        #expect(!WindowSticker.isEarned(RatingStats(avgStars: 5, ratingCount: 2)))
        #expect(!WindowSticker.isEarned(nil))
        #expect(WindowSticker.qrCode(place(1).shareURL) != nil)
    }
}
