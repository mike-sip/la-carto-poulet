import CoreTransferable
import SwiftUI

/// The square picture sent with a shared link. Drawn only once a share target asks for it.
struct RestaurantCard: Transferable {
    let restaurant: Restaurant
    let stats: RatingStats?

    var message: String {
        let place = restaurant.city.map { "\(restaurant.name), \($0)" } ?? restaurant.name
        return "\(place) : \(restaurant.shareURL.absoluteString)"
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { card in try await card.png() }
            .suggestedFileName("resto-poulet.png")
    }

    @MainActor func png() throws -> Data {
        let renderer = ImageRenderer(content: RestaurantCardView(card: self))
        renderer.scale = 3
        guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}

/// 360 pt square, fixed sizes: it is a picture, not a screen.
struct RestaurantCardView: View {
    let card: RestaurantCard

    var body: some View {
        VStack(spacing: 12) {
            Image("chicken-pin").resizable().frame(width: 104, height: 104)
            Text(card.restaurant.name)
                .font(.display(34, relativeTo: .title))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.5)
            if let city = card.restaurant.city { Text(city).font(.title3.weight(.semibold)) }
            if let stats = card.stats {
                HStack(spacing: 8) {
                    Text(DrumstickRating.formatted(stats.avgStars)).font(.display(28, relativeTo: .title2))
                    DrumstickRating(value: stats.avgStars, size: 28, emptyColor: Color("Crispy").opacity(0.28))
                }
            }
            Spacer(minLength: 0)
            Text("La Carto'Poulet").font(.display(20, relativeTo: .title3)).foregroundStyle(Color("Comb"))
        }
        .foregroundStyle(Color("Ink"))
        .padding(24)
        .frame(width: 360, height: 360)
        .background(Color("Yolk"))
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }
}

#Preview {
    RestaurantCardView(card: RestaurantCard(
        restaurant: Restaurant(id: 1, name: "Le Poulet Doré", kind: "fast_food", address: nil, city: "Lyon", lat: 45.75, lng: 4.84),
        stats: RatingStats(avgStars: 4.5, ratingCount: 12)))
}
