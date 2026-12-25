import CoreLocation
import SwiftUI

/// On a roulette pick's sheet: keep its egg, then hatch it once there.
struct EggCard: View {
    let restaurant: Restaurant
    @State private var hatchery = Hatchery.load()
    @State private var hatched: Hatchery.Chick?
    @State private var message: String?
    @State private var isLocating = false

    var body: some View {
        if hatched != nil || !hatchery.hasHatched(at: restaurant.id) { card }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let hatched {
                CocotteSays(text: "Il a éclos ! Voici ton \(hatched.name.lowercased()). Il t'attend dans ton carnet.", gesture: .cheer)
                    .id(hatched)
                Label(hatched.name, systemImage: hatched.symbol).font(.headline)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    Image("badge-egg").resizable().scaledToFit().frame(width: 44, height: 44).accessibilityHidden(true)
                    Text(isMine ? "Ton œuf éclot ici. Touche le bouton une fois au resto." : text)
                        .font(.subheadline)
                }
                if isMine {
                    Button("J'y suis !") { Task { await visit() } }
                        .buttonStyle(PrimaryButtonStyle(isWorking: isLocating))
                        .disabled(isLocating)
                } else {
                    Button("Garder l'œuf") {
                        hatchery = .load()
                        hatchery.keep(restaurant)
                        hatchery.save()
                    }
                    .foregroundStyle(Color("Feet"))
                    .buttonStyle(LinkButtonStyle(isOutlined: true))
                }
                if let message { Text(message).font(.subheadline).foregroundStyle(Color("InkSoft")) }
            }
        }
        .foregroundStyle(Color("Ink"))
    }

    private var isMine: Bool { hatchery.egg?.id == restaurant.id }

    private var text: String {
        let start = "Cocotte a pondu un œuf pour toi. Garde-le : il éclora quand tu viendras."
        return hatchery.egg.map { "\(start) Il remplacera celui de \($0.name)." } ?? start
    }

    /// The position is compared here, on the phone, and forgotten.
    private func visit() async {
        isLocating = true
        defer { isLocating = false }
        message = nil
        guard let location = await Self.location() else {
            message = "Je ne te trouve pas. Autorise la position dans Réglages, puis réessaie."
            return
        }
        hatchery = .load()
        switch hatchery.visit(from: location, on: .now) {
        case .hatched(let chick):
            hatchery.save()
            hatched = chick
            AccessibilityNotification.Announcement("L'œuf a éclos : \(chick.name)").post()
        case .tooFar(let meters):
            message = "Pas encore ! Tu es \(RestaurantList.distance(meters)) du resto."
        case .unsure:
            message = "Ta position est trop vague. Sors un instant ou active la position exacte, puis réessaie."
        case nil: break
        }
    }

    /// The first precise fix, or the best one after 10 seconds.
    private static func location() async -> CLLocation? {
        let status = CLLocationManager().authorizationStatus
        guard status == .authorizedWhenInUse || status == .authorizedAlways else { return nil }
        return await withTaskGroup(of: CLLocation?.self) { group in
            group.addTask {
                var best: CLLocation?
                do {
                    for try await update in CLLocationUpdate.liveUpdates() {
                        if let fix = update.location { best = fix }
                        if Task.isCancelled || best.map({ $0.horizontalAccuracy <= 50 }) == true { break }
                    }
                } catch {}
                return best
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(10))
                return CLLocationManager().location
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}
