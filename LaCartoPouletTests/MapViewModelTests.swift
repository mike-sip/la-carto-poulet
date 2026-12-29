import MapKit
import Testing
@testable import LaCartoPoulet

private struct Offline: Error {}

private final class FakeRepository: RestaurantRepository, @unchecked Sendable {
    var result: Result<[Restaurant], Error>
    var calls = 0
    init(_ result: Result<[Restaurant], Error>) { self.result = result }

    func restaurants(in region: MKCoordinateRegion) async throws -> [Restaurant] {
        calls += 1
        return try result.get()
    }

    func search(_ query: String) async throws -> [Restaurant] {
        calls += 1
        return try result.get()
    }

    func restaurant(id: Int) async throws -> Restaurant? { try result.get().first { $0.id == id } }

    func suggest(name: String, address: String, note: String?) async throws {}
    func report(restaurantID: Int, problem: PlaceProblem) async throws {}
}

private func restaurant(_ id: Int, _ lat: Double, _ lng: Double) -> Restaurant {
    Restaurant(id: id, name: "Poulet \(id)", kind: "fast_food", address: nil, city: nil, lat: lat, lng: lng)
}

private let lyon = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 45.76, longitude: 4.84),
                                      span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08))

@MainActor
struct MapViewModelTests {
    @Test func loadShowsRestaurants() async {
        let model = MapViewModel(repository: FakeRepository(.success([restaurant(1, 45.76, 4.84)])))
        #expect(await model.load(lyon))
        #expect(model.restaurants.map(\.id) == [1])
        #expect(!model.failed && !model.isEmptyArea)
    }

    @Test func errorKeepsOldMarkers() async {
        let repository = FakeRepository(.success([restaurant(1, 45.76, 4.84)]))
        let model = MapViewModel(repository: repository)
        _ = await model.load(lyon)
        repository.result = .failure(Offline())
        #expect(await model.load(lyon) == false)
        #expect(model.failed)
        #expect(model.restaurants.map(\.id) == [1])
    }

    @Test func shownHereForgetsThePreviousAreaWhenOffline() async {
        let repository = FakeRepository(.success([restaurant(1, 45.76, 4.84)]))
        let model = MapViewModel(repository: repository)
        _ = await model.load(lyon)
        #expect(model.shownHere.map(\.id) == [1])
        repository.result = .failure(Offline())
        _ = await model.load(MapView.paris)
        #expect(model.shown.map(\.id) == [1] && model.shownHere.isEmpty)
    }

    @Test func zoomedOutDoesNotLoad() async {
        let repository = FakeRepository(.success([]))
        let model = MapViewModel(repository: repository)
        let france = MKCoordinateRegion(center: lyon.center, span: MKCoordinateSpan(latitudeDelta: 8, longitudeDelta: 8))
        #expect(await model.load(france))
        #expect(model.isTooFar)
        #expect(repository.calls == 0)
    }

    @Test func emptyArea() async {
        let model = MapViewModel(repository: FakeRepository(.success([])))
        _ = await model.load(lyon)
        #expect(model.isEmptyArea)
    }

    @Test func closeRestaurantsShareANest() {
        let clusters = MapViewModel.clusters(
            [restaurant(1, 45.7601, 4.8401), restaurant(2, 45.7602, 4.8402), restaurant(3, 45.79, 4.87)], in: lyon)
        #expect(clusters.map(\.restaurants.count).sorted() == [1, 2])
    }

    @Test func openedNestSplits() throws {
        let neighbours = [restaurant(1, 45.7601, 4.8401), restaurant(2, 45.7606, 4.8407)]
        let nest = try #require(MapViewModel.clusters(neighbours, in: lyon).first { $0.restaurants.count == 2 })
        let opened = MKCoordinateRegion(center: nest.coordinate, span: MapViewModel.span(opening: nest, from: lyon.span))
        #expect(MapViewModel.clusters(neighbours, in: opened).count == 2)
    }

    @Test func searchFindsRestaurants() async {
        let model = MapViewModel(repository: FakeRepository(.success([restaurant(1, 45.76, 4.84)])), findPlaces: { _, _ in [] })
        await model.search("poulet")
        #expect(model.foundRestaurants.map(\.id) == [1])
    }

    @Test func searchNeedsTwoLetters() async {
        let repository = FakeRepository(.success([restaurant(1, 45.76, 4.84)]))
        let model = MapViewModel(repository: repository, findPlaces: { _, _ in [] })
        await model.search(" p ")
        #expect(model.foundRestaurants.isEmpty)
        #expect(repository.calls == 0)
    }

    @Test func placeSearchFavoursTheVisibleMap() async {
        let reunion = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: -21.1, longitude: 55.5),
                                         span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08))
        var near: CLLocationCoordinate2D?
        let model = MapViewModel(repository: FakeRepository(.success([])), findPlaces: { _, center in
            near = center
            return []
        })
        _ = await model.load(reunion)
        await model.search("Saint-Pierre")
        #expect(near?.latitude == -21.1 && near?.longitude == 55.5)
        #expect(MapViewModel.searchRegion(near: near).center.latitude == -21.1)
        #expect(MapViewModel.searchRegion(near: nil).center.latitude == 46.6)  // mainland before the map loads
        let futuna = MapViewModel.searchRegion(near: CLLocationCoordinate2D(latitude: -14.3, longitude: -178.1))
        #expect(futuna.center.longitude - futuna.span.longitudeDelta / 2 >= -180)  // no antimeridian crossing
    }

    @Test func overseasPlacesCountAsFrench() {
        for code in ["FR", "GP", "MQ", "GF", "RE", "YT", "MF", "BL", "PM", "PF", "NC", "WF"] {
            #expect(MapViewModel.frenchCountryCodes.contains(code))
        }
        #expect(!MapViewModel.frenchCountryCodes.contains("BE"))
        #expect(!MapViewModel.frenchCountryCodes.contains("SX"))  // Dutch Sint Maarten
    }

    @Test func loadsFarFromMainland() async {
        let tahiti = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: -17.54, longitude: -149.57),
                                        span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08))
        let model = MapViewModel(repository: FakeRepository(.success([restaurant(1, -17.54, -149.57)])))
        #expect(await model.load(tahiti))
        #expect(!model.isTooFar && model.restaurants.map(\.id) == [1])
        #expect(MapViewModel.clusters(model.restaurants, in: tahiti).count == 1)
    }

    @Test func offlineSearchFindsNothing() async {
        let model = MapViewModel(repository: FakeRepository(.failure(Offline())), findPlaces: { _, _ in [] })
        await model.search("poulet")
        #expect(model.foundRestaurants.isEmpty)
    }

    @Test func filterKeepsMatchingRestaurants() async {
        var rated = restaurant(2, 45.76, 4.84)
        rated.avgStars = 4.5
        let restaurants = [restaurant(1, 45.76, 4.84), rated,
                           Restaurant(id: 3, name: "Rôtisserie", kind: "restaurant", address: nil, city: nil, lat: 45.76, lng: 4.84,
                                      avgStars: 3.9)]
        let model = MapViewModel(repository: FakeRepository(.success(restaurants)))
        _ = await model.load(lyon)
        #expect(model.shown.map(\.id) == [1, 2, 3])
        model.toggle(.fastFood)
        #expect(model.shown.map(\.id) == [1, 2])
        model.toggle(.restaurant)  // replaces fast food
        #expect(model.shown.map(\.id) == [3])
        model.toggle(.restaurant)
        #expect(model.shown.map(\.id) == [1, 2, 3])
        model.toggle(.topRated)
        #expect(model.shown.map(\.id) == [2])
        model.clearFilters()
        model.toggle(.open)
        #expect(model.shown.isEmpty)  // unknown hours
    }

    @Test func filtersAddUp() async {
        func place(_ id: Int, halal: Restaurant.Halal? = nil, takeaway: Bool? = nil) -> Restaurant {
            var place = restaurant(id, 45.76, 4.84)
            place.halal = halal
            place.takeaway = takeaway
            return place
        }
        let places = [place(1, halal: .yes), place(2, halal: .only, takeaway: true), place(3, takeaway: true),
                      place(4, takeaway: false), place(5)]
        let model = MapViewModel(repository: FakeRepository(.success(places)))
        _ = await model.load(lyon)
        model.toggle(.takeaway)
        #expect(model.shown.map(\.id) == [2, 3])
        model.toggle(.halal)
        #expect(model.shown.map(\.id) == [2])
        #expect(model.filterNames == "Halal + À emporter")
        model.toggle(.takeaway)
        #expect(model.shown.map(\.id) == [1, 2])
    }
}
