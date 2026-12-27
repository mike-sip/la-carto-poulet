import SwiftUI

struct CupView: View {
    @State var model = CupModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let error = model.error { Text(error).font(.subheadline).foregroundStyle(Color("Comb")) }
                if let cup = model.cup { content(cup) } else if model.isLoaded {
                    Text("Pas de coupe ce mois-ci.")
                } else if model.error != nil {
                    Button("Réessayer") { Task { await model.load() } }.foregroundStyle(Color("Feet")).buttonStyle(LinkButtonStyle())
                } else { ProgressView().frame(maxWidth: .infinity, minHeight: 88) }
            }
            .foregroundStyle(Color("Ink"))
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color("Feather"))
        .navigationTitle("La Coupe de France")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .refreshable { await model.load() }
    }

    @ViewBuilder private func content(_ cup: Cup) -> some View {
        let day = Date.FormatStyle.dateTime.day().month(.wide).locale(Locale(identifier: "fr_FR"))
        if cup.round == 4 {
            CocotteSays(text: cup.champion.map { "\($0.city) est la capitale du poulet ce mois-ci !" } ?? "Personne n'a voté en finale. J'ai dansé toute seule.",
                        gesture: .cheer)
            Text("Prochaine coupe le \(cup.endsAt.formatted(day)).")
        } else {
            CocotteSays(text: "Touche ta ville. Si elle perd, venge-toi au tour suivant.")
            Text(cup.roundName).font(.display(28, relativeTo: .title)).dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .accessibilityAddTraits(.isHeader)
            Text("Vote jusqu'au \(cup.endsAt.addingTimeInterval(-1).formatted(day)) inclus.").font(.subheadline).foregroundStyle(Color("InkSoft"))
            ForEach(cup.current) { match in
                VStack(alignment: .leading, spacing: 8) {
                    Text(match.teams.map(\.city).joined(separator: " contre ")).font(.headline).accessibilityAddTraits(.isHeader)
                    ForEach(match.teams) { team in row(team, isMine: model.mine[cup.slot(match)] == team.seed) { await model.vote(team, in: match) } }
                }
            }
            ShareLink(item: Cup.shareURL, message: Text("Vote pour la capitale du poulet.")) { Text("Appeler des renforts") }
                .buttonStyle(PrimaryButtonStyle())
        }
    }

    private func row(_ team: Cup.Team, isMine: Bool, vote: @escaping () async -> Void) -> some View {
        Button { Task { await vote() } } label: {
            HStack(spacing: 12) {
                Text(team.city).font(.body.weight(.semibold))
                Spacer(minLength: 0)
                Text(team.votes == 1 ? "1 vote" : "\(team.votes) votes").font(.subheadline)
                if isMine { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color("Comb")).accessibilityHidden(true) }
            }
            .multilineTextAlignment(.leading)
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(Color(isMine ? "Comb" : "Ink"), lineWidth: 2) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.isWorking)
        .accessibilityAddTraits(isMine ? .isSelected : [])
    }
}
