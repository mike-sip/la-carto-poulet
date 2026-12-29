import MapKit
import Observation

@Observable @MainActor
final class MapViewModel {
    /// Wider than this (in degrees of latitude, ~110 km) the map shows the "Zoome" pill instead of loading.
    static let maxLatitudeSpan = 1.0

    private(set) var restaurants: [Restaurant] = []
    /// All of them must match; none selected shows everything.
    private(set) var filters: Set<Filter> = []

    enum Filter: String, CaseIterable, Identifiable {
        case open = "Ouvert", halal = "Halal", takeaway = "À emporter", fastFood = "Fast food", restaurant = "Restaurant", topRated = "4+ pilons"
        var id: Self { self }

        func matches(_ restaurant: Restaurant) -> Bool {
            switch self {
            case .open: restaurant.hours?.isOpen(at: .now) ?? false  // unknown hours don't count as open
            case .halal: restaurant.halal != nil  // nor does unknown halal or takeaway
            case .takeaway: restaurant.takeaway == true
            case .fastFood: restaurant.kind == "fast_food"
            case .restaurant: restaurant.kind == "restaurant"
            case .topRated: (restaurant.avgStars ?? 0) >= 4
            }
        }
    }

    /// A place is a fast food or a restaurant: turning one on turns the other off.
    func toggle(_ filter: Filter) {
        guard filters.remove(filter) == nil else { return }
        if filter == .fastFood { filters.remove(.restaurant) }
        if filter == .restaurant { filters.remove(.fastFood) }
        filters.insert(filter)
    }

    func clearFilters() { filters = [] }

    /// "Ouvert + Halal", in the order of the chips.
    var filterNames: String { Filter.allCases.filter(filters.contains).map(\.rawValue).joined(separator: " + ") }

    /// What the map shows: the loaded restaurants that pass every filter.
    var shown: [Restaurant] { restaurants.filter { place in filters.allSatisfy { $0.matches(place) } } }
    /// The shown ones inside the current area: until a new area has loaded, the others belong to the previous one.
    var shownHere: [Restaurant] {
        guard let region else { return [] }
        return shown.filter {
            abs($0.lat - region.center.latitude) <= region.span.latitudeDelta / 2
                && abs($0.lng - region.center.longitude) <= region.span.longitudeDelta / 2
        }
    }
    private(set) var isTooFar = false
    private(set) var isEmptyArea = false
    private(set) var isLoading = false
    private(set) var failed = false
    private(set) var foundRestaurants: [Restaurant] = []
    private(set) var foundPlaces: [Place] = []
    /// The query the found results belong to, so "no results" never shows for a query still being typed.
    private(set) var searchedQuery = ""
    /// The last region the map asked for; place search favours places around its centre.
    private(set) var region: MKCoordinateRegion?

    private let repository: RestaurantRepository
    private let findPlaces: (String, CLLocationCoordinate2D?) async -> [Place]

    init(repository: RestaurantRepository = SupabaseRestaurantRepository(),
         findPlaces: @escaping (String, CLLocationCoordinate2D?) async -> [Place] = MapViewModel.applePlaces) {
        self.repository = repository
        self.findPlaces = findPlaces
    }

    struct Place: Identifiable {
        let id = UUID()
        let name: String
        let detail: String?
        let coordinate: CLLocationCoordinate2D
    }

    /// Restaurants by name and French towns or addresses, mainland or overseas. A failed half just shows no results.
    func search(_ query: String) async {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard query.count >= 2 else {
            foundRestaurants = []
            foundPlaces = []
            return
        }
        async let restaurants = try? repository.search(query)
        async let places = findPlaces(query, region?.center)
        let (r, p) = await (restaurants, places)
        guard !Task.isCancelled else { return }  // a newer query is on its way
        foundRestaurants = r ?? []
        foundPlaces = p
        searchedQuery = query
    }

    /// Mainland France plus overseas France: Apple reports overseas places under their own ISO country code.
    static let frenchCountryCodes: Set<String> = ["FR", "GP", "MQ", "GF", "RE", "YT", "MF", "BL", "PM", "PF", "NC", "WF"]

    /// A 10° hint around the map (so "Saint-Pierre" finds the one nearby), or around mainland France before the map loads.
    static func searchRegion(near center: CLLocationCoordinate2D?) -> MKCoordinateRegion {
        let center = center ?? CLLocationCoordinate2D(latitude: 46.6, longitude: 2.4)
        // Keeps the 10° box inside ±180 so it never crosses the antimeridian (Futuna is at -178).
        let longitude = min(max(center.longitude, -175), 175)
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: center.latitude, longitude: longitude),
                                  span: MKCoordinateSpan(latitudeDelta: 10, longitudeDelta: 10))
    }

    static func applePlaces(_ query: String, near center: CLLocationCoordinate2D?) async -> [Place] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = .address
        request.region = searchRegion(near: center)
        let items = (try? await MKLocalSearch(request: request).start().mapItems) ?? []
        return items.filter { frenchCountryCodes.contains($0.placemark.isoCountryCode ?? "") }.prefix(5).map {
            Place(name: $0.name ?? query, detail: $0.placemark.postalCode, coordinate: $0.placemark.coordinate)
        }
    }

    /// One attempt. Returns false on a network error so the caller can retry; old markers stay.
    func load(_ region: MKCoordinateRegion) async -> Bool {
        self.region = region
        isTooFar = region.span.latitudeDelta > Self.maxLatitudeSpan
        guard !isTooFar else { return true }
        isLoading = true
        defer { isLoading = false }
        do {
            restaurants = try await repository.restaurants(in: region)
            isEmptyArea = restaurants.isEmpty
            failed = false
            return true
        } catch {
            if Task.isCancelled { return true }  // the map moved on, a new load is running
            failed = true
            return false
        }
    }

    struct Cluster: Identifiable {
        let id: String
        let coordinate: CLLocationCoordinate2D
        let restaurants: [Restaurant]
    }

    /// Zooms at least 3 times, and enough for the nest's restaurants to land in different cells.
    static func span(opening cluster: Cluster, from span: MKCoordinateSpan) -> MKCoordinateSpan {
        func delta(_ values: [Double], _ current: Double) -> Double {
            let spread = (values.max() ?? 0) - (values.min() ?? 0)
            return min(current / 3, max(spread * 2.5, 0.0001))  // never 0: two places can share a point
        }
        return MKCoordinateSpan(latitudeDelta: delta(cluster.restaurants.map(\.lat), span.latitudeDelta),
                                longitudeDelta: delta(cluster.restaurants.map(\.lng), span.longitudeDelta))
    }

    /// Groups restaurants into a grid of about 4×6 cells over the visible region; one cell = one nest.
    static func clusters(_ restaurants: [Restaurant], in region: MKCoordinateRegion) -> [Cluster] {
        let cellLat = region.span.latitudeDelta / 6, cellLng = region.span.longitudeDelta / 4
        guard cellLat > 0, cellLng > 0 else { return [] }
        let cells = Dictionary(grouping: restaurants) {
            "\(Int((($0.lat) / cellLat).rounded(.down)))/\(Int(($0.lng / cellLng).rounded(.down)))"
        }
        return cells.map { key, members in
            let lat = members.map(\.lat).reduce(0, +) / Double(members.count)
            let lng = members.map(\.lng).reduce(0, +) / Double(members.count)
            return Cluster(id: members.count == 1 ? "r\(members[0].id)" : key,
                           coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                           restaurants: members)
        }
    }
}
