import MapKit
import SwiftUI

struct TourView: View {
    /// What the map shows.
    let candidates: [Restaurant]
    let onOpen: (Restaurant) -> Void
    @State private var tour = Tour.load()
    @State private var draft: [Restaurant]?
    @State private var locating: Int?
    @State private var message: String?
    @State private var confirmsStop = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if tour.finished > 0 { finishedStamp }
                if tour.stops.isEmpty { proposal } else { walk }
            }
            .foregroundStyle(Color("Ink"))
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color("Feather"))
        .navigationTitle("La Tournée")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if draft == nil { draw() } }
        .confirmationDialog("Abandonner la tournée ?", isPresented: $confirmsStop, titleVisibility: .visible) {
            Button("Abandonner", role: .destructive) { update { $0.clear() } }
        }
    }

    private var finishedStamp: some View {
        HStack(spacing: 12) {
            Image("badge-vane").resizable().scaledToFit().padding(8).frame(width: 60, height: 60)
                .background(Color("Yolk"), in: Circle())
                .environment(\.colorScheme, .light)
                .accessibilityHidden(true)
            Text(tour.finished == 1 ? "1 tournée finie" : "\(tour.finished) tournées finies").font(.headline)
        }
    }

    @ViewBuilder private var proposal: some View {
        if let draft {
            CocotteSays(text: "Trois restos, une petite portion à chaque étape. On marche entre les deux, ça creuse.")
            ForEach(Array(draft.enumerated()), id: \.element.id) { index, place in row(index, place, isVisited: false) }
            Button("C'est parti") { update { $0.begin(draft) } }.buttonStyle(PrimaryButtonStyle())
            Button("Une autre tournée", action: draw).foregroundStyle(Color("Feet")).buttonStyle(LinkButtonStyle())
        } else {
            Text("Il faut trois restos proches et ouverts sur la carte. Va sur un quartier animé, puis reviens.")
        }
    }

    @ViewBuilder private var walk: some View {
        CocotteSays(text: tour.isDone ? "Tournée finie ! Je suis fière de toi, et un peu inquiète pour ton ventre."
                    : "Garde de la place pour la suite.", gesture: tour.isDone ? .cheer : .talk)
        ForEach(Array(tour.stops.enumerated()), id: \.element.id) { index, stop in
            let isVisited = tour.visited.contains(stop.id)
            VStack(alignment: .leading, spacing: 0) {
                row(index, stop.restaurant, isVisited: isVisited)
                if !isVisited {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 24) { actions(stop) }
                        VStack(alignment: .leading, spacing: 0) { actions(stop) }
                    }
                    .foregroundStyle(Color("Feet"))
                    .buttonStyle(LinkButtonStyle())
                }
            }
        }
        if let message { Text(message).font(.subheadline).foregroundStyle(Color("InkSoft")) }
        if tour.isDone {
            Button("Nouvelle tournée") { update { $0.clear() }; draw() }.buttonStyle(PrimaryButtonStyle())
        } else {
            Button("Abandonner") { confirmsStop = true }.foregroundStyle(Color("Comb")).buttonStyle(LinkButtonStyle())
        }
    }

    @ViewBuilder private func actions(_ stop: Hatchery.Egg) -> some View {
        Button(locating == stop.id ? "Je te cherche…" : "J'y suis !") { Task { await visit(stop) } }
            .disabled(locating != nil)
            .accessibilityLabel("J'y suis, à \(stop.name)")
        Button("Y aller") { directions(to: stop.restaurant) }.accessibilityLabel("Itinéraire à pied vers \(stop.name)")
    }

    private func row(_ index: Int, _ place: Restaurant, isVisited: Bool) -> some View {
        Button { onOpen(place) } label: {
            HStack(spacing: 12) {
                Text("\(index + 1)").font(.display(24, relativeTo: .title2)).foregroundStyle(Color("Comb"))
                VStack(alignment: .leading, spacing: 4) {
                    Text(place.name).font(.body.weight(.semibold))
                    if let detail = place.address ?? place.city { Text(detail).font(.subheadline).foregroundStyle(Color("InkSoft")) }
                }
                Spacer(minLength: 0)
                if isVisited { Image(systemName: "checkmark.seal.fill").font(.title3).foregroundStyle(Color("Comb")).accessibilityLabel("Fait") }
            }
            .multilineTextAlignment(.leading)
            .padding(12)
            .frame(minHeight: 44)
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(Color(isVisited ? "Comb" : "Ink"), lineWidth: 2) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Ouvre ce resto sur la carte")
    }

    private func draw() {
        draft = Tour.plan(among: Roulette.draw(from: candidates, at: .now, previous: nil)?.restaurants ?? [])
    }

    private func update(_ change: (inout Tour) -> Void) {
        change(&tour)
        tour.save()
        message = nil
    }

    private func visit(_ stop: Hatchery.Egg) async {
        locating = stop.id
        defer { locating = nil }
        message = nil
        guard let location = await EggCard.location() else {
            message = "Je ne te trouve pas. Autorise la position dans Réglages, puis réessaie."
            return
        }
        let result = tour.visit(stop.id, from: location)
        tour.save()
        switch result {
        case .checked: AccessibilityNotification.Announcement("Étape validée : \(stop.name)").post()
        case .finished: AccessibilityNotification.Announcement("Tournée finie").post()
        case .tooFar(let meters): message = "Pas encore ! Tu es \(RestaurantList.distance(meters)) de \(stop.name)."
        case .unsure: message = "Ta position est trop vague. Sors un instant ou active la position exacte, puis réessaie."
        case nil: break
        }
    }

    private func directions(to place: Restaurant) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate))
        item.name = place.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }
}
