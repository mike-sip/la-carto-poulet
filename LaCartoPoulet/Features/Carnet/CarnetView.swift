import Observation
import SwiftUI

@Observable @MainActor final class CarnetViewModel {
    struct Badge: Identifiable, Equatable {
        let title: String
        let goal: Int
        let count: Int
        var id: String { title }
        var isEarned: Bool { count >= goal }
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

    var badges: [Badge] {
        let count = tastings?.count ?? 0
        return [Badge(title: "Premier poulet", goal: 1, count: count),
                Badge(title: "10 poulets", goal: 10, count: count),
                Badge(title: "50 poulets", goal: 50, count: count),
                Badge(title: "5 villes", goal: 5, count: cities.count)]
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

/// "Mon carnet": badges, city ranking and every restaurant I rated.
struct CarnetView: View {
    @State var model = CarnetViewModel()
    /// Opens a restaurant on the map. Nil where there is no map behind.
    var onOpen: ((Restaurant) -> Void)?
    /// Grows with the text: one badge per line at the largest sizes.
    @ScaledMetric private var badgeWidth = 140.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if model.failed {
                    retry("Impossible de charger ton carnet.") { await model.load() }
                } else if let tastings = model.tastings {
                    if tastings.isEmpty {
                        Text("Ton carnet est vide. Note un resto pour gagner ton premier badge !")
                            .font(.subheadline)
                            .foregroundStyle(Color("InkSoft"))
                    }
                    badges
                    if !model.cities.isEmpty { ranking }
                    if !tastings.isEmpty { list(tastings) }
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
        .task(id: model.city) { await model.loadRanking() }
    }

    private var badges: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Mes badges")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: min(badgeWidth, 280)), spacing: 8, alignment: .top)], spacing: 8) {
                ForEach(model.badges) { badge in
                    VStack(spacing: 4) {
                        Image("drumstick").resizable().frame(width: 40, height: 40)
                            .foregroundStyle(Color(badge.isEarned ? "Crispy" : "Bone"))
                        Text(badge.title).font(.subheadline.weight(.semibold))
                        Text(badge.isEarned ? "Gagné !" : "\(badge.count) sur \(badge.goal)")
                            .font(.footnote)
                            .foregroundStyle(Color(badge.isEarned ? "Ink" : "InkSoft"))
                    }
                    .multilineTextAlignment(.center)
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(badge.isEarned ? Color("Yolk") : .clear, in: RoundedRectangle(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).stroke(Color(badge.isEarned ? "Yolk" : "Bone"), lineWidth: 2) }
                    .transformEnvironment(\.colorScheme) { if badge.isEarned { $0 = .light } }  // navy text on yolk
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var ranking: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Classement par ville")
            Picker("Ville", selection: $model.city) {
                ForEach(model.cities, id: \.self) { Text($0).tag(Optional($0)) }
            }
            .tint(Color("Feet"))
            .frame(minHeight: 44)
            .padding(.leading, -12)  // the menu's own margin
            if model.rankingFailed {
                retry("Impossible de charger le classement.") { await model.loadRanking() }
            } else if let lines = model.ranking {
                ForEach(lines, id: \.nickname) { line in
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(line.place).").monospacedDigit()
                        Text(line.isMe ? "\(line.nickname) (toi)" : line.nickname)
                        Spacer()
                        Text(line.tastings == 1 ? "1 resto" : "\(line.tastings) restos")
                    }
                    .font(.subheadline.weight(line.isMe ? .bold : .regular))
                    .accessibilityElement(children: .combine)
                }
            } else {
                ProgressView().frame(minHeight: 44)
            }
        }
    }

    private func list(_ tastings: [Tasting]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("Restos goûtés (\(tastings.count))")
            ForEach(tastings) { tasting in
                Button { onOpen?(tasting.restaurant) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tasting.restaurant.name).font(.body.weight(.semibold))
                        if let city = tasting.restaurant.city {
                            Text(city).font(.subheadline).foregroundStyle(Color("InkSoft"))
                        }
                        DrumstickRating(value: Double(tasting.stars))
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(onOpen == nil)
                .accessibilityHint(onOpen == nil ? "" : "Ouvre ce resto sur la carte")
                Divider()
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.headline).accessibilityAddTraits(.isHeader)
    }

    private func retry(_ text: String, action: @escaping () async -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text).font(.subheadline).foregroundStyle(Color("Comb"))
            Button("Réessayer") { Task { await action() } }.foregroundStyle(Color("Feet")).buttonStyle(LinkButtonStyle())
        }
    }
}

private struct PreviewCarnet: CarnetRepository {
    func tastings() async throws -> [Tasting] {
        (1...11).map { Tasting(restaurant: Restaurant(id: $0, name: "Poulet \($0)", kind: "fast_food", address: nil,
                                                      city: $0 < 8 ? "Lyon" : "Paris", lat: 45.75, lng: 4.84), stars: $0 % 5 + 1) }
    }
    func ranking(city: String) async throws -> [Ranking] {
        [Ranking(place: 1, nickname: "Poulette", tastings: 12, isMe: false), Ranking(place: 2, nickname: "Mike", tastings: 7, isMe: true)]
    }
}

#Preview("Light") { NavigationStack { CarnetView(model: CarnetViewModel(repository: PreviewCarnet())) } }
#Preview("Dark") { NavigationStack { CarnetView(model: CarnetViewModel(repository: PreviewCarnet())) }.environment(\.colorScheme, .dark) }
#Preview("AX5") { NavigationStack { CarnetView(model: CarnetViewModel(repository: PreviewCarnet())) }.environment(\.dynamicTypeSize, .accessibility5) }
