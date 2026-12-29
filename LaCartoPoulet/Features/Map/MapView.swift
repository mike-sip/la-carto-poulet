import CoreLocation
import MapKit
import SwiftUI
import WidgetKit

struct MapView: View {
    static let paris = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522),
        span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08))

    // Follows the user once allowed; stays on Paris if location is refused.
    @State private var position: MapCameraPosition = .userLocation(fallback: .region(MapView.paris))
    @State private var locationManager = CLLocationManager()
    @State private var model = MapViewModel()
    @State private var visibleRegion: MKCoordinateRegion?
    @State private var loadTask: Task<Void, Never>?
    @State private var selected: Restaurant?
    @State private var showsAccount = false
    @State private var showsList = false
    /// Picked in another sheet or a shared link; shown once that sheet is gone, since two sheets can't overlap.
    @State private var toShow: Restaurant?
    @State private var showsConclave = false
    @State private var showsYard = false
    /// Where the yard opens: an invitation goes straight to the band.
    @State private var yardStop: YardView.Stop?
    /// The app opened on a shared link: the first position fix must not pull the map away.
    @State private var openedLink = false
    @State private var centeredOnMe = false
    @State private var linkFailed = false
    @State private var query = ""
    /// The name to prefill when suggesting a missing restaurant; nil when the sheet is closed.
    @State private var suggestedName: String?
    @FocusState private var searching: Bool
    /// Hops per restaurant id; bumping one makes that marker hop twice.
    @State private var hops: [Int: Int] = [:]
    /// The nest being opened, and the restaurants about to jump out of it.
    @State private var openNest: String?
    @State private var hatching: Set<Int> = []
    /// Cocotte is running over the map, which must not move meanwhile.
    @State private var spinning = false
    @AppStorage(CocotteLines.mutedKey) private var isCocotteMuted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AccountViewModel.self) private var account

    var body: some View {
        MapReader { proxy in
            map
                .allowsHitTesting(!spinning)
                .overlay(alignment: .bottom) { bottomBar(proxy) }
        }
        .safeAreaInset(edge: .top) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    searchField
                    if !model.isTooFar {
                        roundButton("Liste des restos", icon: "list.bullet") { showsList = true }
                    }
                    Button { openYard(at: nil) } label: {
                        Image("badge-egg").resizable().scaledToFit().padding(8).modifier(RoundButton())
                            .environment(\.colorScheme, .light)  // the drawing has navy outlines
                    }
                    .accessibilityLabel("La basse-cour")
                    roundButton("Mon compte", icon: account.isSignedIn ? "person.fill" : "person") { showsAccount = true }
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)  // bigger hides the map and overflows the circle
                if searching && query.trimmingCharacters(in: .whitespaces).count >= 2 {
                    searchResults
                } else if !searching {
                    filterChips.dynamicTypeSize(...DynamicTypeSize.accessibility2)
                }
            }
            .padding(.horizontal, 16)
        }
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(300))  // waits for a pause in typing
            guard !Task.isCancelled else { return }
            await model.search(query)
        }
        .sheet(isPresented: $showsAccount, onDismiss: showPicked) {
            AccountView(model: account, onOpenRestaurant: pick)
        }
        .sheet(isPresented: $showsList, onDismiss: showPicked) {
            RestaurantList(restaurants: model.shown,
                           origin: locationManager.location ?? visibleRegion.map {
                               CLLocation(latitude: $0.center.latitude, longitude: $0.center.longitude)
                           }, onOpen: pick)
        }
        .onOpenURL { url in
            if url.scheme == "lacartopoulet", url.host() == "roulette" { return RouletteRequest.shared.isPending = true }
            if let code = Band.code(fromLink: url) { return openYard(at: .band(code: code)) }
            guard let id = Restaurant.id(fromLink: url) else { return }
            Task { await open(id) }
        }
        .alert("Impossible d'ouvrir ce resto", isPresented: $linkFailed) {
            Button("OK") {}
        } message: {
            Text("Vérifie ta connexion. Il a peut-être aussi disparu de la carte.")
        }
        .sheet(isPresented: Binding { suggestedName != nil } set: { if !$0 { suggestedName = nil } }, onDismiss: showPicked) {
            SuggestSheet(account: account, name: suggestedName ?? "")
        }
        .sheet(isPresented: $showsConclave, onDismiss: showPicked) {
            ConclaveSheet(account: account, model: ConclaveModel(candidates: model.shownHere)) { id in
                Task { await open(id) }
            }
        }
        .sheet(isPresented: $showsYard, onDismiss: showPicked) {
            YardView(account: account, candidates: model.shownHere, start: yardStop, onOpen: pick)
        }
        .onChange(of: RouletteRequest.shared.isPending, initial: true) { _, isPending in
            // Siri or the widget, maybe with a sheet or the search left open: like a link, it wins.
            guard isPending else { return }
            endSearch()
            closeSheets()
            selected = nil
        }
        .onChange(of: model.restaurants) {
            let known = model.restaurants.compactMap { place in
                place.openHours.map { NearbyPlaces.Place(name: place.name, openHours: $0, timezone: place.timezone) }
            }
            // An empty sea or a zoomed-out map must not make her forget the neighbourhood. The query sends the closest first.
            guard !known.isEmpty else { return }
            if NearbyPlaces(places: Array(known.prefix(30))).save() { WidgetCenter.shared.reloadAllTimelines() }
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            reload(context.region)
        }
        .overlay(alignment: .top) {
            if model.failed {
                Text("Pas de connexion. Les poulets déjà affichés restent là.")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color("Feather"))
                    .frame(maxWidth: .infinity)
                    .padding(12)
                    .background(Color("Comb"))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            OSMCredit()
                .font(.caption2)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)  // full size in Mon compte; here it would cover the map
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color("Feather").opacity(0.85), in: Capsule())
                .padding(8)
        }
        .sheet(item: $selected) { restaurant in
            RestaurantSheet(restaurant: restaurant) {
                if !reduceMotion { hops[restaurant.id, default: 0] += 1 }
            }
                .presentationDetents([.medium, .large])
        }
        .task {
            if locationManager.authorizationStatus == .notDetermined {
                locationManager.requestWhenInUseAuthorization()
            }
            await centerOnMe()
        }
    }

    private var map: some View {
        Map(position: $position) {
            UserAnnotation()
            if let visibleRegion, !model.isTooFar {
                ForEach(MapViewModel.clusters(model.shown, in: visibleRegion)) { cluster in
                    if cluster.restaurants.count == 1 {
                        Annotation(cluster.restaurants[0].name, coordinate: cluster.coordinate, anchor: .bottom) {
                            let restaurant = cluster.restaurants[0]
                            ChickenMarker(restaurant: restaurant, hops: hops[restaurant.id, default: 0],
                                          hatches: hatching.contains(restaurant.id))
                                .onTapGesture { selected = restaurant }
                        }
                        .annotationTitles(.hidden)
                    } else {
                        Annotation("", coordinate: cluster.coordinate) {
                            NestMarker(count: cluster.restaurants.count, isHatched: openNest == cluster.id)
                                .onTapGesture { hatch(cluster, from: visibleRegion) }
                        }
                        .annotationTitles(.hidden)
                    }
                }
            }
        }
        .mapControls {
            MapUserLocationButton()
        }
    }

    /// The map's state in a pill, and Cocotte under it, above Apple's legal link.
    private func bottomBar(_ proxy: MapProxy) -> some View {
        VStack(spacing: 8) {
            if model.isTooFar {
                pill("Zoome pour voir les restos")
            } else if model.shown.isEmpty && !model.restaurants.isEmpty {
                pill("Aucun resto connu ici pour : \(model.filterNames)")
            } else if model.isEmptyArea && !model.failed && isCocotteMuted {
                pill("Aucun resto poulet ici. Déplace la carte !")  // otherwise Cocotte says it
            } else if model.isLoading {
                ProgressView()
                    .padding(10)
                    .background(Color("Feather"), in: Circle())
            }
            if !searching {
                MapCocotte(model: model, isCovered: hasSheet,
                           locate: { proxy.convert($0.coordinate, to: .global) },
                           isRunning: $spinning,
                           onPick: { restaurant in
                               // Something else was opened during the run: it wins.
                               if !hasSheet && !searching { show(restaurant) }
                           },
                           onConclave: { showsConclave = true })
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 32)
    }

    private var hasSheet: Bool { showsAccount || showsList || showsConclave || showsYard || selected != nil || suggestedName != nil }

    /// Moves the map to the first position fix, once.
    private func centerOnMe() async {
        guard !centeredOnMe else { return }
        // .userLocation(fallback:) stays on the fallback when the first fix arrives after launch.
        do {
            for try await update in CLLocationUpdate.liveUpdates() {
                if openedLink || centeredOnMe { break }
                guard let location = update.location else { continue }
                centeredOnMe = true
                position = .region(MKCoordinateRegion(center: location.coordinate, span: MapView.paris.span))
                break
            }
        } catch {}
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color("Feet"))
                .accessibilityHidden(true)
            TextField("Ville ou resto", text: $query, prompt: .hint("Ville ou resto"))
                .focused($searching)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit {
                    if let first = model.foundRestaurants.first { show(first) }
                    else if let first = model.foundPlaces.first { go(to: first) }
                }
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color("Feet"))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Effacer la recherche")
                .padding(.trailing, -12)  // the 44-pt target reaches into the margin
            }
        }
        .foregroundStyle(Color("Ink"))
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(Color("Feather"), in: Capsule())
        .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("Tous", isOn: model.filters.isEmpty, action: model.clearFilters)
                ForEach(MapViewModel.Filter.allCases) { filter in
                    chip(filter.rawValue, isOn: model.filters.contains(filter)) { model.toggle(filter) }
                }
            }
        }
        .scrollClipDisabled()
    }

    private func chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color(isOn ? "Feather" : "Ink"))
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .background(Color(isOn ? "Ink" : "Feather"), in: Capsule())
                .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                .frame(minHeight: 44)  // taller than the chip, for the tap target
                .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var searchResults: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(model.foundRestaurants) { restaurant in
                    resultRow(restaurant.name, detail: detail(for: restaurant)) {
                        Image("chicken-pin").resizable().frame(width: 28, height: 28)
                    } action: { show(restaurant) }
                }
                ForEach(model.foundPlaces) { place in
                    resultRow(place.name, detail: place.detail) {
                        Image(systemName: "mappin.circle.fill").font(.title2).foregroundStyle(Color("Comb"))
                    } action: { go(to: place) }
                }
                if model.foundRestaurants.isEmpty && model.foundPlaces.isEmpty
                    && model.searchedQuery == query.trimmingCharacters(in: .whitespaces) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Aucun resto ni ville à ce nom.")
                            .font(.subheadline)
                            .foregroundStyle(Color("Feet"))
                        Button("Il manque un resto ? Suggère-le") {
                            suggestedName = query.trimmingCharacters(in: .whitespaces)
                            endSearch()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color("Comb"))
                        .buttonStyle(LinkButtonStyle())
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                }
            }
        }
        .frame(maxHeight: 360)
        .fixedSize(horizontal: false, vertical: true)  // as tall as the results, up to 360
        .background(Color("Feather"), in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
    }

    /// Most restaurants have no city in OSM, so the distance is what tells same-named ones apart.
    private func detail(for restaurant: Restaurant) -> String? {
        guard let center = visibleRegion?.center else { return restaurant.city }
        let meters = CLLocation(latitude: center.latitude, longitude: center.longitude)
            .distance(from: CLLocation(latitude: restaurant.lat, longitude: restaurant.lng))
        return [restaurant.city, RestaurantList.distance(meters)].compactMap { $0 }.joined(separator: ", ")
    }

    private func resultRow(_ title: String, detail: String?, @ViewBuilder icon: () -> some View,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                icon().frame(width: 32).dynamicTypeSize(...DynamicTypeSize.xxxLarge).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(Color("Ink"))
                    if let detail { Text(detail).font(.caption).foregroundStyle(Color("Feet")) }
                }
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
    }

    /// Fetches a restaurant known by its id only, from a link or a conclave, then shows it.
    private func open(_ id: Int) async {
        openedLink = true
        guard let restaurant = try? await SupabaseRestaurantRepository().restaurant(id: id) else {
            // The map can't show an alert under a sheet: close it and wait for the animation.
            closeSheets()
            selected = nil
            try? await Task.sleep(for: .seconds(0.7))
            linkFailed = true
            openedLink = false
            await centerOnMe()
            return
        }
        centeredOnMe = true  // the link decides where the map is, a later dead link must not move it
        pick(restaurant)
    }

    /// Closes whatever sheet is open, then shows the restaurant.
    private func pick(_ restaurant: Restaurant) {
        guard showsAccount || showsList || showsConclave || showsYard || suggestedName != nil else { return show(restaurant) }
        toShow = restaurant
        closeSheets()
    }

    private func closeSheets() {
        showsAccount = false
        showsList = false
        showsConclave = false
        showsYard = false
        suggestedName = nil
    }

    /// Opens the yard, once whatever covered the map is gone.
    private func openYard(at stop: YardView.Stop?) {
        endSearch()
        let wasCovered = hasSheet
        closeSheets()
        selected = nil
        yardStop = stop
        Task {
            if wasCovered { try? await Task.sleep(for: .seconds(0.7)) }
            showsYard = true
        }
    }

    private func showPicked() {
        if let toShow { show(toShow) }
        toShow = nil
    }

    private func roundButton(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color("Ink"))
                .modifier(RoundButton())
        }
        .accessibilityLabel(label)
    }

    /// Flies to the restaurant and opens its sheet.
    private func show(_ restaurant: Restaurant) {
        endSearch()
        withAnimation {
            position = .region(MKCoordinateRegion(center: restaurant.coordinate,
                                                  span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)))
        }
        selected = restaurant
    }

    private func go(to place: MapViewModel.Place) {
        endSearch()
        withAnimation { position = .region(MKCoordinateRegion(center: place.coordinate, span: MapView.paris.span)) }
    }

    private func endSearch() {
        searching = false
        query = ""
    }

    private func pill(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color("Ink"))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color("Feather"), in: Capsule())
    }

    /// Loads the area once the map stops moving; on a network error retries every 5 s until the map moves again.
    private func reload(_ region: MKCoordinateRegion) {
        visibleRegion = region
        loadTask?.cancel()
        loadTask = Task {
            while await !model.load(region) {
                try? await Task.sleep(for: .seconds(5))
                if Task.isCancelled { return }
            }
        }
    }

    /// The eggs crack, then the map zooms and the chickens jump out. Just the zoom with Reduce Motion.
    private func hatch(_ cluster: MapViewModel.Cluster, from region: MKCoordinateRegion) {
        guard !reduceMotion else { return zoom(into: cluster, from: region) }
        guard openNest == nil else { return }
        openNest = cluster.id
        hatching = Set(cluster.restaurants.map(\.id))
        Task {
            try? await Task.sleep(for: .seconds(0.25))
            zoom(into: cluster, from: region)
            try? await Task.sleep(for: .seconds(1.5))  // the zoom, then the jump
            openNest = nil
            hatching = []
        }
    }

    private func zoom(into cluster: MapViewModel.Cluster, from region: MKCoordinateRegion) {
        let span = MapViewModel.span(opening: cluster, from: region.span)
        withAnimation { position = .region(MKCoordinateRegion(center: cluster.coordinate, span: span)) }
    }
}

/// The white disc of the buttons over the map.
private struct RoundButton: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(width: 44, height: 44)
            .background(Color("Feather"), in: Circle())
            .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
    }
}

/// Restaurant data comes from OpenStreetMap (ODbL): the credit must stay visible.
struct OSMCredit: View {
    var body: some View {
        Link(destination: URL(string: "https://www.openstreetmap.org/copyright")!) {
            Text("© OpenStreetMap contributors").multilineTextAlignment(.leading)  // set outside, the link ignores it
        }
        .foregroundStyle(Color("Feet"))
    }
}

#Preview {
    MapView().environment(AccountViewModel()).environment(FavoritesViewModel())
}
