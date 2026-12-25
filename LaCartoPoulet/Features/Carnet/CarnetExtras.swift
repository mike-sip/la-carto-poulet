import SwiftUI

/// The carnet's games: weekly challenge, world tour, egg and chicks, my year.
struct CarnetExtras: View {
    let tastings: [Tasting]
    let onOpen: ((Restaurant) -> Void)?
    @State private var hatchery = Hatchery.load()
    @ScaledMetric private var tileWidth = 140.0

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            let challenge = WeeklyChallenge(tastings: tastings, now: .now)
            section("Le défi de la semaine") {
                Label(challenge.text, systemImage: challenge.isDone ? "checkmark.circle.fill" : "circle")
                    .accessibilityValue(challenge.isDone ? "Réussi" : "À faire")
                if challenge.isDone { Text("Réussi ! Prochain défi lundi.").font(.subheadline).foregroundStyle(Color("InkSoft")) }
            }
            section("Le tour du monde en poulet") {
                let counts = Dictionary(grouping: tastings, by: \.style).mapValues(\.count)
                Text("\(counts.count) \(counts.count > 1 ? "styles goûtés" : "style goûté") sur \(ChickenStyle.allCases.count)")
                    .font(.subheadline)
                    .foregroundStyle(Color("InkSoft"))
                grid {
                    ForEach(ChickenStyle.allCases) { style in
                        let count = counts[style] ?? 0
                        tile(style.rawValue, detail: count == 0 ? "À goûter" : count == 1 ? "1 resto" : "\(count) restos",
                             symbol: count == 0 ? "lock.fill" : "checkmark.seal.fill", isEarned: count > 0)
                    }
                }
            }
            section("Mes poussins") {
                if let egg = hatchery.egg {
                    Text("Un œuf t'attend à \(egg.name).")
                    if let onOpen {
                        Button("Voir le resto") { onOpen(egg.restaurant) }.foregroundStyle(Color("Feet")).buttonStyle(LinkButtonStyle())
                    }
                } else {
                    Text("Pas d'œuf en cours. Demande à Cocotte de choisir un resto pour toi.")
                        .font(.subheadline)
                        .foregroundStyle(Color("InkSoft"))
                }
                grid {
                    ForEach(Hatchery.Chick.allCases) { chick in
                        let count = hatchery.count(chick)
                        tile(count > 1 ? "\(chick.name) ×\(count)" : chick.name, detail: chick.hint, symbol: chick.symbol, isEarned: count > 0)
                    }
                }
            }
            if let year = YearInChicken(tastings: tastings, now: .now) {
                section("Ma rétro du poulet") {
                    YearCardView(year: year)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .scaleEffect(0.75, anchor: .topLeading)
                        .frame(width: 270, height: 270, alignment: .topLeading)
                        .accessibilityElement(children: .combine)
                    ShareLink(item: YearCard(year: year), preview: SharePreview("Ma rétro du poulet \(String(year.year))", image: Image("chicken-crowned"))) {
                        Text("Partager ma rétro")
                    }
                    .foregroundStyle(Color("Feet"))
                    .buttonStyle(LinkButtonStyle(isOutlined: true))
                }
            }
        }
        .onAppear { hatchery = .load() }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func grid(@ViewBuilder content: () -> some View) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: min(tileWidth, 280)), spacing: 8, alignment: .top)], spacing: 8, content: content)
    }

    private func tile(_ title: String, detail: String, symbol: String, isEarned: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Color(isEarned ? "Comb" : "InkSoft")).accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.semibold))
            Text(detail).font(.caption).foregroundStyle(Color("InkSoft"))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(Color(isEarned ? "Ink" : "InkSoft"), lineWidth: isEarned ? 2 : 1) }
        .accessibilityElement(children: .combine)
        .accessibilityValue(isEarned ? "Gagné" : "Pas encore gagné")
    }
}
