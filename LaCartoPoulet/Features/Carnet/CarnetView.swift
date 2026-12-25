import Observation
import SwiftUI

@Observable @MainActor final class CarnetViewModel {
    struct Badge: Identifiable, Equatable {
        let title: String
        let image: String
        let goal: Int
        let count: Int
        var id: String { title }
        var isEarned: Bool { count >= goal }
    }

    /// The stamps of one city; a nil city holds the places without one.
    struct Page: Identifiable {
        let city: String?
        let tastings: [Tasting]
        var id: String { city ?? "" }
    }

    private(set) var tastings: [Tasting]?
    private(set) var failed = false
    /// The city whose ranking shows; my most tasted one at first.
    var city: String?
    /// Nil while loading.
    private(set) var ranking: [Ranking]?
    private(set) var rankingFailed = false

    private let repository: CarnetRepository

    init(repository: CarnetRepository = SupabaseCarnetRepository()) { self.repository = repository }

    /// My cities, most tasted first.
    var cities: [String] {
        Dictionary(grouping: (tastings ?? []).compactMap(\.restaurant.city)) { $0 }
            .sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }
            .map(\.key)
    }

    var pages: [Page] {
        let byCity = Dictionary(grouping: tastings ?? [], by: \.restaurant.city)
        return (cities.map(Optional.init) + [nil]).compactMap { city in byCity[city].map { Page(city: city, tastings: $0) } }
    }

    var badges: [Badge] {
        let count = tastings?.count ?? 0
        return [Badge(title: "Premier poulet", image: "badge-egg", goal: 1, count: count),
                Badge(title: "10 poulets", image: "chicken-pin", goal: 10, count: count),
                Badge(title: "50 poulets", image: "chicken-crowned", goal: 50, count: count),
                Badge(title: "5 villes", image: "badge-vane", goal: 5, count: cities.count)]
    }

    /// What Cocotte says about the closest badge still to earn; nil while the carnet is empty.
    var cocotteLine: String? {
        guard let tastings, !tastings.isEmpty else { return nil }
        guard let next = badges.filter({ !$0.isEarned }).min(by: { $0.goal - $0.count < $1.goal - $1.count }) else {
            return "Tous les badges ! Je n'ai plus rien à t'apprendre."
        }
        let missing = next.goal - next.count
        let unit = next.title == "5 villes" ? "ville" : "resto"
        return "Encore \(missing) \(unit)\(missing > 1 ? "s" : "") et tu as ton badge « \(next.title) »."
    }

    func load() async {
        failed = false
        do {
            tastings = try await repository.tastings()
            if city == nil { city = cities.first }
        } catch is CancellationError {
        } catch {
            failed = true
        }
    }

    func loadRanking() async {
        guard let city else { return }
        ranking = nil
        rankingFailed = false
        do {
            let fresh = try await repository.ranking(city: city)
            if city == self.city { ranking = fresh }  // another city may have been picked meanwhile
        } catch {
            if city == self.city, !Task.isCancelled { rankingFailed = true }
        }
    }
}

/// "Mon carnet": badges, then a stamp for every restaurant I rated, city by city.
struct CarnetView: View {
    @State var model = CarnetViewModel()
    /// Opens a restaurant on the map. Nil where there is no map behind.
    var onOpen: ((Restaurant) -> Void)?
    /// Grow with the text: fewer badges and stamps per line at the largest sizes.
    @ScaledMetric private var badgeWidth = 76.0
    @ScaledMetric private var stampWidth = 140.0

    var body: some View {
        ScrollView {
            if let tastings = model.tastings, !tastings.isEmpty { header(tastings.count) }
            VStack(alignment: .leading, spacing: 24) {
                if model.failed {
                    Retry(text: "Impossible de charger ton carnet.") { await model.load() }
                } else if let tastings = model.tastings {
                    if tastings.isEmpty {
                        Text("Ton carnet est vide. Note un resto pour gagner ton premier badge !")
                            .font(.subheadline)
                            .foregroundStyle(Color("InkSoft"))
                    }
                    if let line = model.cocotteLine { CocotteSays(text: line) }
                    badges
                    CarnetExtras(tastings: tastings, onOpen: onOpen)
                    ForEach(model.pages) { stamps($0) }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .foregroundStyle(Color("Ink"))
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color("Feather"))
        .navigationTitle("Mon carnet")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    private func header(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(count == 1 ? "1 resto goûté" : "\(count) restos goûtés")
                .font(.display(28, relativeTo: .title))
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .accessibilityAddTraits(.isHeader)
            let cities = model.cities.count
            if cities > 0 { Text(cities == 1 ? "dans 1 ville" : "dans \(cities) villes").font(.subheadline) }
        }
        .foregroundStyle(Color("Ink"))
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color("Yolk"))
        .environment(\.colorScheme, .light)  // yolk stays yellow in dark mode, so its text stays navy
    }

    private var badges: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Mes badges")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: min(badgeWidth, 280)), spacing: 8, alignment: .top)], spacing: 8) {
                ForEach(model.badges) { badge in
                    VStack(spacing: 4) {
                        Image(badge.image).resizable().scaledToFit()
                            .padding(12)
                            .frame(width: 68, height: 68)
                            .saturation(badge.isEarned ? 1 : 0)
                            .opacity(badge.isEarned ? 1 : 0.4)
                            .background(Color(badge.isEarned ? "Yolk" : "Bone"), in: Circle())
                            .environment(\.colorScheme, .light)  // the drawings have navy outlines
                        Text(badge.title).font(.footnote.weight(.semibold))
                        Text(badge.isEarned ? "Gagné !" : "\(badge.count) sur \(badge.goal)")
                            .font(.footnote)
                            .foregroundStyle(Color(badge.isEarned ? "Ink" : "InkSoft"))
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func stamps(_ page: CarnetViewModel.Page) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack { cityTitle(page); Spacer(); rankingLink(page) }
                VStack(alignment: .leading, spacing: 0) { cityTitle(page); rankingLink(page) }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: min(stampWidth, 280)), spacing: 16)], spacing: 16) {
                ForEach(page.tastings) { tasting in
                    Button { onOpen?(tasting.restaurant) } label: {
                        TastingStamp(tasting: tasting, isGolden: Roulette.isGolden(tasting.id)).frame(maxWidth: 280).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(onOpen == nil)
                    .accessibilityHint(onOpen == nil ? "" : "Ouvre ce resto sur la carte")
                }
            }
        }
    }

    private func cityTitle(_ page: CarnetViewModel.Page) -> some View {
        Text(page.city ?? "Ailleurs")
            .font(.display(22, relativeTo: .title2))
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func rankingLink(_ page: CarnetViewModel.Page) -> some View {
        if let city = page.city {
            NavigationLink("Classement") { CityRankingView(model: model, city: city) }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color("Feet"))
                .buttonStyle(LinkButtonStyle())
                .accessibilityLabel("Classement de \(city)")
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.headline).accessibilityAddTraits(.isHeader)
    }
}

/// Who rated the most restaurants in one city.
private struct CityRankingView: View {
    let model: CarnetViewModel
    let city: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if model.rankingFailed {
                    Retry(text: "Impossible de charger le classement.") { await model.loadRanking() }
                } else if let lines = model.ranking {
                    ForEach(lines, id: \.nickname) { line in
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(line.place).").monospacedDigit()
                            Text(line.isMe ? "\(line.nickname) (toi)" : line.nickname)
                            Spacer()
                            Text(line.tastings == 1 ? "1 resto" : "\(line.tastings) restos")
                        }
                        .font(.body.weight(line.isMe ? .bold : .regular))
                        .accessibilityElement(children: .combine)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .foregroundStyle(Color("Ink"))
            .padding(16)
        }
        .background(Color("Feather"))
        .navigationTitle("Classement, \(city)")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            model.city = city
            await model.loadRanking()
        }
    }
}

private struct Retry: View {
    let text: String
    let action: () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text).font(.subheadline).foregroundStyle(Color("Comb"))
            Button("Réessayer") { Task { await action() } }.foregroundStyle(Color("Feet")).buttonStyle(LinkButtonStyle())
        }
    }
}

private struct PreviewCarnet: CarnetRepository {
    func tastings() async throws -> [Tasting] {
        (1...11).map { Tasting(restaurant: Restaurant(id: $0, name: "Poulet \($0)", kind: "fast_food", address: nil,
                                                      city: $0 < 8 ? "Lyon" : "Paris", lat: 45.75, lng: 4.84), stars: $0 % 5 + 1, date: .now) }
    }
    func ranking(city: String) async throws -> [Ranking] {
        [Ranking(place: 1, nickname: "Poulette", tastings: 12, isMe: false), Ranking(place: 2, nickname: "Mike", tastings: 7, isMe: true)]
    }
}

#Preview("Light") { NavigationStack { CarnetView(model: CarnetViewModel(repository: PreviewCarnet())) } }
#Preview("Dark") { NavigationStack { CarnetView(model: CarnetViewModel(repository: PreviewCarnet())) }.environment(\.colorScheme, .dark) }
#Preview("AX5") { NavigationStack { CarnetView(model: CarnetViewModel(repository: PreviewCarnet())) }.environment(\.dynamicTypeSize, .accessibility5) }
