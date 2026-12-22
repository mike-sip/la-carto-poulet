import CoreLocation
import SwiftUI

/// The restaurants on the map as a list, nearest or best rated first.
struct RestaurantList: View {
    enum Order: String, CaseIterable, Identifiable {
        case distance = "Distance", rating = "Note"
        var id: Self { self }
    }

    let restaurants: [Restaurant]
    /// My position, or the map's centre when it isn't known.
    let origin: CLLocation?
    let onOpen: (Restaurant) -> Void
    @State private var order = Order.distance
    @Environment(\.dismiss) private var dismiss

    /// Best rated: unrated places last, the nearest first among equals.
    static func sorted(_ restaurants: [Restaurant], by order: Order, from origin: CLLocation?)
        -> [(restaurant: Restaurant, meters: Double?)] {
        restaurants.map { place in
            (place, origin?.distance(from: CLLocation(latitude: place.lat, longitude: place.lng)))
        }
        .sorted { a, b in
            let (ratingA, ratingB) = (a.0.avgStars ?? 0, b.0.avgStars ?? 0)
            if order == .rating, ratingA != ratingB { return ratingA > ratingB }
            return (a.1 ?? 0, a.0.id) < (b.1 ?? 0, b.0.id)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Picker("Trier par", selection: $order) {
                        ForEach(Order.allCases) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.bottom, 8)
                    if restaurants.isEmpty {
                        Text("Aucun resto poulet ici. Déplace la carte !")
                            .font(.subheadline)
                            .foregroundStyle(Color("InkSoft"))
                            .padding(.vertical, 12)
                    }
                    ForEach(Self.sorted(restaurants, by: order, from: origin), id: \.restaurant.id) { item in
                        Button { onOpen(item.restaurant) } label: { row(item.restaurant, meters: item.meters) }
                            .buttonStyle(.plain)
                            .accessibilityHint("Ouvre ce resto sur la carte")
                        Divider()
                    }
                }
                .padding(16)
            }
            .background(Color("Feather"))
            .navigationTitle("Restos autour")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
    }

    private func row(_ restaurant: Restaurant, meters: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(restaurant.name).font(.body.weight(.semibold)).foregroundStyle(Color("Ink"))
            Text([meters.map(Self.distance), restaurant.city].compactMap { $0 }.joined(separator: ", "))
                .foregroundStyle(Color("InkSoft"))
            if let hours = restaurant.hours {
                Text(hours.status(at: .now)).foregroundStyle(Color(hours.isOpen(at: .now) ? "Ink" : "InkSoft"))
            }
            if let average = restaurant.avgStars { DrumstickRating(value: average) }
        }
        .font(.subheadline)
        .multilineTextAlignment(.leading)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// "à 350 m", "à 2,4 km".
    static func distance(_ meters: Double) -> String {
        "à " + Measurement(value: meters, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road).locale(Locale(identifier: "fr_FR")))
    }
}

private let samples = [Restaurant(id: 1, name: "Le Poulet Doré", kind: "fast_food", address: nil, city: "Lyon", lat: 45.75, lng: 4.84,
                                  avgStars: 4.5, openHours: [[0, 10080]]),
                       Restaurant(id: 2, name: "Chez Marcel", kind: "restaurant", address: nil, city: nil, lat: 45.76, lng: 4.85)]
private let bellecour = CLLocation(latitude: 45.757, longitude: 4.832)

#Preview("Light") { RestaurantList(restaurants: samples, origin: bellecour) { _ in } }
#Preview("Dark") { RestaurantList(restaurants: samples, origin: bellecour) { _ in }.environment(\.colorScheme, .dark) }
#Preview("AX5") { RestaurantList(restaurants: samples, origin: bellecour) { _ in }.environment(\.dynamicTypeSize, .accessibility5) }
