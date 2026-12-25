import SwiftUI

/// "On mange où ?": three places, a link for the group, and white smoke at the end.
struct ConclaveSheet: View {
    let account: AccountViewModel
    @State var model: ConclaveModel
    /// Opens the elected restaurant on the map.
    let onOpen: (Int) -> Void

    var body: some View {
        if account.isSignedIn { vote } else { AccountView(model: account) }
    }

    private var vote: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.id == nil {
                        proposal
                    } else if let conclave = model.conclave {
                        ballot(conclave)
                    } else if model.isLoading || model.isWorking {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 88)
                    }
                    if let error = model.error { Text(error).font(.subheadline).foregroundStyle(Color("Comb")) }
                }
                .foregroundStyle(Color("Ink"))
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color("Feather"))
            .navigationTitle("Conclave du poulet")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task(id: model.id) {
            while await model.refresh() {
                try? await Task.sleep(for: .seconds(5))
                if Task.isCancelled { return }
            }
        }
    }

    @ViewBuilder private var proposal: some View {
        if model.canStart {
            CocotteSays(text: "Vous n'arrivez pas à choisir ? Votez. Moi, je m'occupe de la fumée.")
            ForEach(model.drawn) { place in
                row(place.name, detail: Self.where(place.address, place.city), votes: nil, isChosen: false)
            }
            Button("Ouvrir le conclave") { Task { await model.start() } }
                .buttonStyle(PrimaryButtonStyle(isWorking: model.isWorking))
                .disabled(model.isWorking)
            Button("D'autres restos") { model.draw() }
                .foregroundStyle(Color("Feet"))
                .buttonStyle(LinkButtonStyle())
                .disabled(model.isWorking)
        } else {
            Text("Il faut au moins deux restos ouverts sur la carte. Déplace-la ou dézoome un peu, puis reviens.")
        }
    }

    @ViewBuilder private func ballot(_ conclave: Conclave) -> some View {
        if conclave.isClosed, let winner = conclave.winner {
            CocotteSays(text: "Habemus pouletum ! Ce sera \(winner.name).", gesture: .cheer)
        } else {
            Text("Envoie le lien au groupe. Chacun vote sans installer l'app, jusqu'à \(conclave.closesAt.formatted(date: .omitted, time: .shortened)).")
            if let id = model.id {
                ShareLink(item: Conclave.shareURL(id), message: Text("On mange où ? Vote au conclave du poulet.")) { Text("Envoyer le lien") }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
        ForEach(conclave.choices) { choice in
            let isChosen = conclave.isClosed ? choice == conclave.winner : choice.id == model.myVote
            let place = row(choice.name, detail: Self.where(choice.address, choice.city), votes: choice.votes, isChosen: isChosen)
            Group {
                // A disabled button would grey out the result.
                if conclave.isClosed { place } else {
                    Button { Task { await model.vote(choice.id) } } label: { place }.buttonStyle(.plain).disabled(model.isWorking)
                }
            }
            .accessibilityAddTraits(isChosen ? .isSelected : [])
        }
        if conclave.isClosed {
            if let winner = conclave.winner {
                Button("Voir le resto") { onOpen(winner.id) }.buttonStyle(PrimaryButtonStyle())
            }
            Button("Nouveau conclave") { model.restart() }
                .foregroundStyle(Color("Feet"))
                .buttonStyle(LinkButtonStyle())
        } else if conclave.isMine {
            Button("Fumée blanche : fermer le vote") { Task { await model.close() } }
                .foregroundStyle(Color("Feet"))
                .buttonStyle(LinkButtonStyle())
                .disabled(model.isWorking)
        }
    }

    private static func `where`(_ address: String?, _ city: String?) -> String? {
        let parts = [address, city].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private func row(_ name: String, detail: String?, votes: Int?, isChosen: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body.weight(.semibold))
                if let detail { Text(detail).font(.subheadline).foregroundStyle(Color("InkSoft")) }
            }
            Spacer(minLength: 0)
            if let votes { Text(votes == 1 ? "1 vote" : "\(votes) votes").font(.subheadline.weight(.semibold)) }
            if isChosen { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color("Comb")).accessibilityHidden(true) }
        }
        .multilineTextAlignment(.leading)
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(Color(isChosen ? "Comb" : "Ink"), lineWidth: 2) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
