import SwiftUI

struct BandView: View {
    let account: AccountViewModel
    /// From an invitation link; empty otherwise.
    @State var code: String
    let onOpen: (Restaurant) -> Void
    @State private var model = BandModel()
    @State private var name = 0
    @State private var confirmsLeave = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !account.isSignedIn {
                    Text("Connecte-toi pour partager un carnet avec tes amis.")
                    SignInView(model: account)
                } else {
                    if let error = model.error {
                        Text(error).font(.subheadline).foregroundStyle(Color("Comb"))
                    }
                    if let band = model.band { carnet(band) } else if model.isLoaded { entrance } else if model.error != nil {
                        Button("Réessayer") { Task { await model.load() } }.foregroundStyle(Color("Feet")).buttonStyle(LinkButtonStyle())
                    } else { ProgressView().frame(maxWidth: .infinity, minHeight: 88) }
                }
            }
            .foregroundStyle(Color("Ink"))
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color("Feather"))
        .navigationTitle("La Bande")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: account.isSignedIn) { if account.isSignedIn { await model.load() } }
        .refreshable { if account.isSignedIn { await model.load() } }
        .confirmationDialog("Quitter ta bande ?", isPresented: $confirmsLeave, titleVisibility: .visible) {
            Button("Quitter la bande", role: .destructive) { Task { await model.leave() } }
        } message: { Text("Tes avis restent à toi. Il te faudra le lien pour revenir.") }
    }

    @ViewBuilder private var entrance: some View {
        CocotteSays(text: "Tout seul ? Même les poules vivent en bande.")
        heading("Rejoindre une bande")
        TextField("Code de la bande", text: $code, prompt: .hint("Code de la bande"))
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .modifier(FieldStyle())
        Text("Tes amis verront ton pseudo, tes restos et tes notes.").font(.subheadline).foregroundStyle(Color("InkSoft"))
        Button("Rejoindre") { Task { await model.join(code) } }
            .buttonStyle(PrimaryButtonStyle(isWorking: model.isWorking))
            .disabled(model.isWorking || code.trimmingCharacters(in: .whitespaces).isEmpty)
        heading("Ou créer la tienne")
        Picker("Nom de la bande", selection: $name) {
            ForEach(Band.names.indices, id: \.self) { Text(Band.names[$0]).tag($0) }
        }
        .pickerStyle(.menu)
        .tint(Color("Feet"))
        Button("Créer la bande") { Task { await model.create(name: name) } }
            .foregroundStyle(Color("Feet"))
            .buttonStyle(LinkButtonStyle(isOutlined: true))
            .disabled(model.isWorking)
    }

    @ViewBuilder private func carnet(_ band: Band) -> some View {
        Text(band.title).font(.display(28, relativeTo: .title)).dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .accessibilityAddTraits(.isHeader)
        if !band.goldenBeaks.isEmpty {
            CocotteSays(text: "Bec d'or du mois : \(band.goldenBeaks.map(\.nickname).formatted(.list(type: .and).locale(Locale(identifier: "fr_FR")))).",
                        gesture: .cheer)
        }
        ShareLink(item: band.shareURL, message: Text("Rejoins ma bande de mangeurs de poulet.")) { Text("Inviter un ami") }
            .buttonStyle(PrimaryButtonStyle())
        heading("Les membres")
        ForEach(band.members) { member in
            HStack(alignment: .firstTextBaseline) {
                Text(member.isMe ? "\(member.nickname) (toi)" : member.nickname).fontWeight(member.isMe ? .bold : .regular)
                if band.goldenBeaks.contains(member) {
                    Image(systemName: "crown.fill").foregroundStyle(Color("Crispy")).accessibilityLabel("Bec d'or")
                }
                Spacer()
                Text(member.total == 1 ? "1 resto" : "\(member.total) restos")
            }
            .accessibilityElement(children: .combine)
        }
        let disputed = band.places.filter(\.isDisputed), others = band.places.filter { !$0.isDisputed }
        if !disputed.isEmpty {
            heading("Vos désaccords")
            ForEach(disputed) { place($0) }
        }
        heading("Vos restos")
        if band.places.isEmpty {
            Text("Rien encore. Le premier resto noté par l'un de vous s'affichera ici.").font(.subheadline).foregroundStyle(Color("InkSoft"))
        }
        ForEach(others) { place($0) }
        Button("Quitter la bande") { confirmsLeave = true }
            .foregroundStyle(Color("Comb"))
            .buttonStyle(LinkButtonStyle())
            .disabled(model.isWorking)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.headline).padding(.top, 8).accessibilityAddTraits(.isHeader)
    }

    private func place(_ place: Band.Place) -> some View {
        Button { onOpen(place.restaurant) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(place.restaurant.name).font(.body.weight(.semibold))
                if let city = place.restaurant.city { Text(city).font(.subheadline).foregroundStyle(Color("InkSoft")) }
                Text(place.ratings.map { "\($0.nickname) : \($0.stars)" }.joined(separator: ", ")).font(.subheadline)
                    .accessibilityLabel(place.ratings.map { "\($0.nickname), \($0.stars) sur 5" }.joined(separator: ", "))
            }
            .multilineTextAlignment(.leading)
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(Color(place.isDisputed ? "Comb" : "Ink"), lineWidth: 2) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Ouvre ce resto sur la carte")
    }
}
