import SwiftUI

/// One restaurant on the map: asleep in a nightcap when closed, crowned when well rated.
struct ChickenMarker: View {
    let restaurant: Restaurant
    /// Bumping it makes the chicken hop twice.
    var hops = 0
    /// True right after its nest was opened: the chicken jumps out instead of just appearing.
    var hatches = false
    @State private var isOut = false

    var body: some View {
        let mood = restaurant.mood(at: .now)
        image(mood)
            .scaleEffect(hatches && !isOut ? 0.2 : 1, anchor: .bottom)
            .onAppear { withAnimation(.spring(duration: 0.45, bounce: 0.45)) { isOut = true } }
            .accessibilityElement()
            .accessibilityLabel(label(mood))
            .accessibilityAddTraits(.isButton)
            .keyframeAnimator(initialValue: 0.0, trigger: hops) { pin, lift in
                pin.offset(y: lift)
            } keyframes: { _ in
                KeyframeTrack {
                    SpringKeyframe(-18, duration: 0.2)
                    SpringKeyframe(0, duration: 0.25)
                    SpringKeyframe(-18, duration: 0.2)
                    SpringKeyframe(0, duration: 0.25)
                }
            }
    }

    /// The hat needs room: those drawings are larger, so that every chicken has the same body size.
    @ViewBuilder private func image(_ mood: Restaurant.Mood) -> some View {
        switch mood {
        case .awake: Image("chicken-pin").resizable().frame(width: 56, height: 56)
        case .asleep: Image("chicken-asleep").resizable().frame(width: 64, height: 64)
        case .crowned: Image("chicken-crowned").resizable().frame(width: 64, height: 64)
        }
    }

    private func label(_ mood: Restaurant.Mood) -> String {
        switch mood {
        case .awake: restaurant.name
        case .asleep: "\(restaurant.name), fermé"
        case .crowned: "\(restaurant.name), \(DrumstickRating.formatted(restaurant.avgStars ?? 0)) sur 5"
        }
    }
}

#Preview {
    let place = Restaurant(id: 1, name: "Poulet", kind: "fast_food", address: nil, city: nil, lat: 0, lng: 0)
    var closed = place, loved = place
    closed.openHours = [[0, 1]]
    (loved.avgStars, loved.ratingCount) = (4.6, 12)
    return HStack(alignment: .bottom) {
        ChickenMarker(restaurant: place)
        ChickenMarker(restaurant: closed)
        ChickenMarker(restaurant: loved)
    }
}
