import CoreLocation
import Foundation
import Testing
import UIKit
@testable import LaCartoPoulet

private func paris(_ text: String) -> Date { try! Date("\(text):00+01:00", strategy: .iso8601) }

struct OpeningHoursTests {
    // Monday 11:30–14:00 and 18:00–23:00, Sunday 18:00–02:00. 2026-12-21 is a Monday.
    private let hours = OpeningHours([[690, 840], [1080, 1380], [9720, 10200]], timeZone: "Europe/Paris")!

    @Test(arguments: [("2026-12-21T12:00", "Ouvert jusqu'à 14h"), ("2026-12-21T14:00", "Fermé, ouvre à 18h"),
                      ("2026-12-21T01:30", "Ouvert jusqu'à 2h"), ("2026-12-21T02:00", "Fermé, ouvre à 11h30"),
                      ("2026-12-22T10:00", "Fermé, ouvre dimanche à 18h"), ("2026-12-26T10:00", "Fermé, ouvre demain à 18h"),
                      ("2026-12-27T23:00", "Ouvert jusqu'à 2h")])
    func status(date: String, expected: String) { #expect(hours.status(at: paris(date)) == expected) }

    @Test func usesThePlacesOwnTime() {
        let reunion = OpeningHours([[690, 840]], timeZone: "Indian/Reunion")!
        #expect(reunion.isOpen(at: paris("2026-12-21T09:00")))  // noon there
        #expect(!reunion.isOpen(at: paris("2026-12-21T12:00")))
    }

    @Test func aroundTheClock() {
        #expect(OpeningHours([[0, 10080]], timeZone: nil)!.status(at: .now) == "Ouvert 24h/24")
        let everyDay = OpeningHours((0..<7).map { [$0 * 1440, ($0 + 1) * 1440] }, timeZone: nil)!
        #expect(everyDay.status(at: .now) == "Ouvert 24h/24")
    }

    @Test func daysAndBadData() {
        #expect(hours.text(forDay: 0) == "11h30 – 14h, 18h – 23h")
        #expect(hours.text(forDay: 1) == "Fermé")
        #expect(OpeningHours([[660, 1440]], timeZone: nil)!.text(forDay: 0) == "11h – minuit")
        #expect(OpeningHours(nil, timeZone: nil) == nil && OpeningHours([[5], [9, 3]], timeZone: nil) == nil)
    }
}

struct RestaurantInfoTests {
    private func place(_ id: Int, lat: Double, stars: Double? = nil) -> Restaurant {
        Restaurant(id: id, name: "Poulet \(id)", kind: "fast_food", address: nil, city: "Lyon", lat: lat, lng: 4.84, avgStars: stars)
    }

    @Test func listOrder() {
        let places = [place(1, lat: 45.80), place(2, lat: 45.78, stars: 3), place(3, lat: 45.79, stars: 5)]
        let origin = CLLocation(latitude: 45.77, longitude: 4.84)
        #expect(RestaurantList.sorted(places, by: .distance, from: origin).map(\.restaurant.id) == [2, 3, 1])
        #expect(RestaurantList.sorted(places, by: .rating, from: origin).map(\.restaurant.id) == [3, 2, 1])
    }

    @Test func chickenMood() {
        let noon = paris("2026-12-21T12:00"), night = paris("2026-12-21T23:30")
        var resto = place(1, lat: 45, stars: 4.6)
        resto.ratingCount = 2
        #expect(resto.mood(at: noon) == .awake)  // too few ratings, unknown hours
        resto.ratingCount = 3
        #expect(resto.mood(at: noon) == .crowned)
        resto.openHours = [[690, 840]]
        #expect(resto.mood(at: noon) == .crowned && resto.mood(at: night) == .asleep)
        resto.avgStars = 3.9
        #expect(resto.mood(at: noon) == .awake)
    }

    @Test func links() {
        #expect(Restaurant.id(fromLink: URL(string: "lacartopoulet://resto/123")!) == 123)
        #expect(Restaurant.id(fromLink: URL(string: "lacartopoulet://resto/abc")!) == nil)
        #expect(Restaurant.id(fromLink: URL(string: "https://resto/123")!) == nil)
        var resto = place(1, lat: 45)
        resto.phone = "+33 4 72 71 76 47"
        #expect(resto.phoneURL?.absoluteString == "tel:+33472717647")
    }

    @MainActor @Test func sharedPictureIsSquare() throws {
        let data = try RestaurantCard(restaurant: place(1, lat: 45), stats: RatingStats(avgStars: 4.5, ratingCount: 2)).png()
        #expect(UIImage(data: data)?.size == CGSize(width: 1080, height: 1080))
    }

    @MainActor @Test func tappedDrumstickBeatsMyOldRating() async {
        let repository = FakeRatingRepository()
        repository.mine = MyRating(id: 7, stars: 2, comment: "Bof")
        let model = RatingFormModel(restaurantID: 1, repository: repository, stars: 5)
        await model.load()
        #expect(model.stars == 5 && model.comment == "Bof" && model.existing?.id == 7)
    }
}

private final class FakeCarnet: CarnetRepository, @unchecked Sendable {
    var cities: [String?] = []
    func tastings() async throws -> [Tasting] {
        cities.enumerated().map { Tasting(restaurant: Restaurant(id: $0, name: "P", kind: "fast_food", address: nil, city: $1,
                                                                 lat: 0, lng: 0), stars: 3) }
    }
    func ranking(city: String) async throws -> [Ranking] { [Ranking(place: 1, nickname: city, tastings: 1, isMe: true)] }
}

@MainActor struct CarnetTests {
    @Test func badgesAndCities() async {
        let repository = FakeCarnet()
        repository.cities = ["Paris", "Lyon", "Lyon", nil]
        let model = CarnetViewModel(repository: repository)
        await model.load()
        #expect(model.cities == ["Lyon", "Paris"] && model.city == "Lyon")
        #expect(model.badges.map(\.isEarned) == [true, false, false, false])
        #expect(model.badges.map(\.count) == [4, 4, 4, 2])
        #expect(model.pages.map(\.city) == ["Lyon", "Paris", nil] && model.pages.map(\.tastings.count) == [2, 1, 1])
        await model.loadRanking()
        #expect(model.ranking?.first?.nickname == "Lyon")
    }

    @Test func tastingDecodesAFlatRow() throws {
        let row = #"{"id":1,"name":"P","kind":"fast_food","address":null,"city":"Lyon","lat":45.7,"lng":4.8,"stars":4,"created_at":"2026-12-12T10:00:00Z"}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let tasting = try decoder.decode(Tasting.self, from: Data(row.utf8))
        #expect(tasting.stars == 4 && tasting.restaurant.city == "Lyon")
        let date = try #require(tasting.date)
        #expect(TastingStamp.short(date, now: paris("2026-12-23T12:00")) == "12 déc.")
        #expect(TastingStamp.short(date, now: paris("2027-01-05T12:00")) == "déc. 2026")
    }
}
