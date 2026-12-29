import CoreLocation
import SwiftUI
import Testing
import UIKit
@testable import LaCartoPoulet

/// Pictures of the main screens for `make shots`: light, dark and the largest text. Skipped in normal test runs.
/// Fixed data and no network, so two runs of the same code give the same picture.
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SHOTS_DIR"] != nil))
struct ScreenshotTests {
    private static let always = [[0, 10080]]
    private static let place = Restaurant(id: 1, name: "Le Poulet Doré", kind: "fast_food", address: "12 rue de la Ré", city: "Lyon",
                                          lat: 45.75, lng: 4.84, avgStars: 4.5, ratingCount: 12, openHours: always,
                                          phone: "+33 4 72 00 00 00", website: "https://example.com", takeaway: true, halal: .only)
    private static let other = Restaurant(id: 2, name: "Rôtisserie de la Croix-Rousse", kind: "restaurant", address: nil, city: nil,
                                          lat: 45.76, lng: 4.85)

    @Test func list() async throws {
        let origin = CLLocation(latitude: 45.757, longitude: 4.832)
        try await shoot("liste") { RestaurantList(restaurants: [Self.place, Self.other], origin: origin) { _ in } }
        try await shoot("liste-vide") { RestaurantList(restaurants: [], origin: nil) { _ in } }
    }

    @Test func practicalInfo() async throws {
        try await shoot("infos-pratiques") { ScrollView { PracticalInfo(restaurant: Self.place).padding(16) } }
    }

    @Test func ratingForm() async throws {
        try await shoot("note") {
            let repository = FakeRatingRepository()
            repository.mine = MyRating(id: 1, stars: 4, comment: "Peau croustillante, frites maison.")
            return RatingForm(restaurant: Self.place, model: RatingFormModel(restaurantID: 1, repository: repository))
                .environment(Self.signedIn())
        }
    }

    @Test func placeReport() async throws {
        try await shoot("info-fausse") {
            PlaceReportSheet(restaurant: Self.place, account: Self.signedIn(), repository: SupabaseRestaurantRepository())
        }
    }

    private static func signedIn() -> AccountViewModel {
        let auth = FakeAuthService()
        auth.signedInEmail = "poulette@example.com"
        return AccountViewModel(auth: auth)
    }

    @Test func carnet() async throws {
        try await shoot("carnet") { NavigationStack { CarnetView(model: CarnetViewModel(repository: FixedCarnet())) } }
    }

    private func shoot<Content: View>(_ name: String, @ViewBuilder _ content: () -> Content) async throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["SHOTS_DIR"]))
        let looks: [(String, UIUserInterfaceStyle, DynamicTypeSize)] = [
            ("clair", .light, .large), ("sombre", .dark, .large), ("grand-texte", .light, .accessibility5)]
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        for (look, style, size) in looks {
            let window = UIWindow(windowScene: scene)
            window.overrideUserInterfaceStyle = style
            window.rootViewController = UIHostingController(rootView: content().dynamicTypeSize(size))
            window.isHidden = false
            defer { window.isHidden = true }
            try await Task.sleep(for: .seconds(1))  // the screens load their data in `.task`
            let picture = UIGraphicsImageRenderer(bounds: window.bounds).pngData { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            try picture.write(to: folder.appendingPathComponent("\(name)-\(look).png"))
        }
    }
}

private struct FixedCarnet: CarnetRepository {
    func tastings() async throws -> [Tasting] {
        (1...11).map { id in
            Tasting(restaurant: Restaurant(id: id, name: "Poulet \(id)", kind: id % 3 == 0 ? "restaurant" : "fast_food", address: nil,
                                           city: id < 8 ? "Lyon" : "Paris", lat: 45.75, lng: 4.84),
                    stars: id % 5 + 1, date: Date(timeIntervalSince1970: 1_766_000_000))
        }
    }
    func ranking(city: String) async throws -> [Ranking] {
        [Ranking(place: 1, nickname: "Poulette", tastings: 12, isMe: false), Ranking(place: 2, nickname: "Mike", tastings: 7, isMe: true)]
    }
}
