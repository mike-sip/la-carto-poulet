import MapKit
import SwiftUI

/// Bottom sheet for one restaurant: the yolk header shows at once from map data, ratings load below it.
struct RestaurantSheet: View {
    let restaurant: Restaurant
    var repository: RatingRepository = SupabaseRatingRepository()
    var restaurants: RestaurantRepository = SupabaseRestaurantRepository()
    /// Called after I publish my rating, so the map can make the marker hop.
    var onPublished: () -> Void = {}

    @Environment(AccountViewModel.self) private var account
    @Environment(FavoritesViewModel.self) private var favorites
    @State private var ratings: [Rating]?
    @State private var stats: RatingStats?
    @State private var failed = false
    @State private var form: FormRequest?
    /// Hours, phone and so on. Search results and favorites come without them.
    @State private var details: Restaurant?
    @State private var signsIn = false
    @State private var invitesCocotte = false
    @State private var reporting: Rating?
    @State private var reportsPlace = false
    @State private var blocking: Rating?
    /// What I just published, for Cocotte's reaction.
    @State private var published: (stars: Int, isGolden: Bool)?

    /// The rating form to open, with the drumstick tapped on this sheet (0 for the button).
    private struct FormRequest: Identifiable {
        let id = UUID()
        let stars: Int
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                cocotte
                VStack(spacing: 8) {
                    let mine = ratings?.first(where: \.isMine)
                    VStack(spacing: 4) {
                        Text(mine == nil ? "Tu l'as goûté ? Touche un pilon" : "Ta note")
                            .font(.subheadline)
                            .foregroundStyle(Color("InkSoft"))
                        TappableDrumsticks(value: mine?.stars ?? 0) { form = FormRequest(stars: $0) }
                    }
                    .accessibilityHidden(true)  // the button below does the same
                    Button(mine == nil ? "Donner mon avis" : "Modifier mon avis") { form = FormRequest(stars: 0) }
                        .buttonStyle(PrimaryButtonStyle())
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { directionsButton; shareButton }
                        VStack(spacing: 8) { directionsButton; shareButton }
                    }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color("Feet"))
                    .buttonStyle(LinkButtonStyle(isOutlined: true))
                    if let stats, WindowSticker.isEarned(stats) {
                        ShareLink(item: WindowSticker(restaurant: restaurant, stats: stats),
                                  preview: SharePreview("Autocollant vitrine", image: Image("chicken-crowned"))) { Text("Autocollant vitrine") }
                            .foregroundStyle(Color("Feet"))
                            .buttonStyle(LinkButtonStyle())
                    }
                    if let error = favorites.toggleError, error.restaurantID == restaurant.id {
                        Text(error.message)
                            .font(.subheadline)
                            .foregroundStyle(Color("Comb"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(16)
                if Roulette.isPick(restaurant.id) { EggCard(restaurant: details ?? restaurant).padding([.horizontal, .bottom], 16) }
                if TableCocotte.isSupported {
                    Button("Inviter Cocotte à table") { invitesCocotte = true }
                        .foregroundStyle(Color("Feet"))
                        .buttonStyle(LinkButtonStyle())
                        .padding(.horizontal, 16)
                }
                PracticalInfo(restaurant: details ?? restaurant).padding(.horizontal, 16)
                Button("Une info est fausse ?") { reportsPlace = true }
                    .font(.subheadline)
                    .foregroundStyle(Color("Feet"))
                    .buttonStyle(LinkButtonStyle())
                    .padding(.horizontal, 16)
                list.padding(.horizontal, 16)
            }
        }
        .background(Color("Feather"))
        .task { await load() }
        .task { details = try? await restaurants.restaurant(id: restaurant.id) }
        .sheet(item: $form) { request in
            // Signed out too: the form asks to sign in when publishing.
            RatingForm(restaurant: restaurant,
                       model: RatingFormModel(restaurantID: restaurant.id, repository: repository,
                                              stars: request.stars)) { stars in
                published = stars.map { ($0, Roulette.reward(restaurant.id)) }
                if stars != nil { onPublished() }
                Task { await load() }
            }
        }
        .fullScreenCover(isPresented: $invitesCocotte) { TableCocotte() }
        .sheet(isPresented: $reportsPlace) {
            PlaceReportSheet(restaurant: restaurant, account: account, repository: restaurants)
        }
        .sheet(isPresented: $signsIn) { AccountView(model: account) }
        .sheet(item: $reporting, onDismiss: { Task { await load() } }) { rating in
            if account.isSignedIn {
                ReportSheet(rating: rating, repository: repository).presentationDetents([.medium, .large])
            } else {
                AccountView(model: account)
            }
        }
        .confirmationDialog("Bloquer \(blocking?.nickname ?? "") ?", isPresented: Binding(
            get: { blocking != nil }, set: { if !$0 { blocking = nil } }), titleVisibility: .visible, presenting: blocking) { rating in
            Button("Bloquer", role: .destructive) {
                Task { if await account.block(rating.userID) { await load() } }
            }
        } message: { _ in
            Text("Tu ne verras plus ses avis. Tu pourras le débloquer dans Mon compte.")
        }
        // "is_mine" depends on who is signed in.
        .onChange(of: account.isSignedIn) { Task { await load() } }
    }

    @ViewBuilder private var cocotte: some View {
        Group {
            if let published {
                CocotteSays(text: CocotteLines.rated(published.stars, isGolden: published.isGolden),
                            gesture: CocotteLines.gesture(rated: published.stars))
            } else if let hours = (details ?? restaurant).hours, !hours.isOpen(at: .now) {
                CocotteSays(text: CocotteLines.closed(hours, at: .now), isAsleep: true)
            }
        }
        .padding([.horizontal, .top], 16)
    }

    private var directionsButton: some View { Button("Itinéraire", action: openDirections) }

    private var shareButton: some View {
        let card = RestaurantCard(restaurant: restaurant, stats: stats)
        return ShareLink(item: card, message: Text(card.message),
                         preview: SharePreview(restaurant.name, image: Image("chicken-pin"))) { Text("Partager") }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                Text(restaurant.name)
                    .font(.display(26, relativeTo: .title2))
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)  // bigger splits names mid-word
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                FavoriteButton(isOn: favorites.isFavorite(restaurant.id)) {
                    // Signed out, the heart opens sign-in.
                    if account.isSignedIn { Task { await favorites.toggle(restaurant) } } else { signsIn = true }
                }
                .disabled(favorites.pending.contains(restaurant.id))
                .padding(.top, -8)
                .padding(.trailing, -12)  // the 44-pt target reaches into the margin, the heart lines up with it
            }
            Text(subtitle).font(.subheadline)
            if let address = restaurant.address {
                Text(address).font(.subheadline)
            }
            if let stats {
                let average = stats.avgStars
                let score = HStack(spacing: 8) {
                    Text(DrumstickRating.formatted(average)).font(.display(28, relativeTo: .title2)).fixedSize()
                    DrumstickRating(value: average, size: 24, emptyColor: Color("Crispy").opacity(0.28))
                }
                let count = Text("\(stats.ratingCount) avis").font(.subheadline)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { score; count }
                    VStack(alignment: .leading, spacing: 4) { score; count }
                }
                .accessibilityElement()
                .accessibilityLabel("\(DrumstickRating.formatted(average)) sur 5, \(stats.ratingCount) avis")
            }
        }
        .foregroundStyle(Color("Ink"))
        .padding(.horizontal, 16)
        .padding(.top, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color("Yolk"))
        .environment(\.colorScheme, .light)  // yolk stays yellow in dark mode, so its text stays navy
    }

    private var subtitle: String {
        let kind = restaurant.kind == "fast_food" ? "Fast food" : "Restaurant"
        return restaurant.city.map { "\(kind) à \($0)" } ?? kind
    }

    @ViewBuilder private var list: some View {
        if failed {
            HStack {
                Text("Impossible de charger les avis").font(.subheadline)
                Spacer()
                Button("Réessayer") { Task { await load() } }.foregroundStyle(Color("Feet")).buttonStyle(LinkButtonStyle())
            }
            .padding(.vertical, 12)
        } else if let ratings, ratings.isEmpty {
            Text("Pas encore d'avis. Sois le premier !")
                .font(.subheadline)
                .foregroundStyle(Color("InkSoft"))
                .padding(.vertical, 12)
        } else {
            let placeholders = (1...3).map { Rating(id: -$0, stars: 4, comment: "Les tenders sont croustillants, la sauce vaut le détour.", createdAt: .now, nickname: "Poulette", userID: UUID(), isMine: true) }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(ratings ?? placeholders) { rating in
                    RatingRow(rating: rating, photoURL: rating.photoPath.flatMap(repository.photoURL), onReport: rating.isMine ? nil : { reporting = rating },
                              onBlock: rating.isMine || !account.isSignedIn ? nil : { blocking = rating })
                }
            }
            .redacted(reason: ratings == nil ? .placeholder : [])
        }
    }

    private func load() async {
        failed = false
        do {
            async let list = repository.ratings(for: restaurant.id)
            async let totals = repository.stats(for: restaurant.id)
            (ratings, stats) = try await (list, totals)
        } catch is CancellationError {
        } catch {
            failed = true
        }
    }

    private func openDirections() {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: restaurant.coordinate))
        item.name = restaurant.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
    }
}

/// One comment: nickname, drumsticks, "il y a 2 jours", text.
struct RatingRow: View {
    let rating: Rating
    var photoURL: URL?
    /// Nil on my own rating.
    var onReport: (() -> Void)?
    /// Nil on my own rating and when signed out.
    var onBlock: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            HStack(alignment: .top) {
                ViewThatFits {
                    HStack { nickname; Spacer(); DrumstickRating(value: Double(rating.stars)) }
                    VStack(alignment: .leading) { nickname; DrumstickRating(value: Double(rating.stars)) }
                }
                if let onReport {
                    Menu {
                        Button("Signaler", systemImage: "flag", action: onReport)
                        if let onBlock {
                            Button("Bloquer cet utilisateur", systemImage: "hand.raised", role: .destructive, action: onBlock)
                        }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 44, height: 44)
                    }
                    .accessibilityHidden(true)  // reachable through the row's own action below
                    .padding(.vertical, -12)
                }
            }
            .padding(.top, 8)
            Text(rating.createdAt.formatted(Date.RelativeFormatStyle(presentation: .named, locale: Locale(identifier: "fr_FR"))))
                .font(.footnote)
                .foregroundStyle(Color("InkSoft"))
            if let comment = rating.comment {
                Text(comment).font(.subheadline)
            }
            if let photoURL {
                RatingPhotoView(url: photoURL, label: "Photo de \(rating.nickname)").padding(.top, 4)
            }
        }
        .foregroundStyle(Color("Ink"))
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
        .accessibilityActions {
            if let onReport { Button("Signaler", action: onReport) }
            if let onBlock { Button("Bloquer cet utilisateur", action: onBlock) }
        }
    }

    private var nickname: some View {
        Text(rating.nickname).font(.subheadline.weight(.bold))
    }
}

#Preview {
    Text("Carte").sheet(isPresented: .constant(true)) {
        RestaurantSheet(restaurant: Restaurant(id: 1, name: "Le Poulet Doré", kind: "fast_food", address: nil,
                                               city: "Lyon 7e", lat: 45.75, lng: 4.84))
            .presentationDetents([.medium, .large])
            .environment(AccountViewModel())
            .environment(FavoritesViewModel())
    }
}
