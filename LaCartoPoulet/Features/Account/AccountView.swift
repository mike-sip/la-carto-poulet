import SwiftUI

/// "Mon compte": the sign-in steps when signed out, nickname, email, favorites and sign-out when signed in.
struct AccountView: View {
    @Bindable var model: AccountViewModel
    /// Opens a favorite or a rated restaurant on the map. Nil where there is no map behind (sign-in from a restaurant sheet).
    var onOpenRestaurant: ((Restaurant) -> Void)?
    @Environment(FavoritesViewModel.self) private var favorites
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsDelete = false
    @State private var suggests = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.isSignedIn {
                        LabeledContent("Pseudo") { Text(model.nickname).foregroundStyle(Color("InkSoft")) }
                        LabeledContent("Email") { Text(model.email).foregroundStyle(Color("InkSoft")) }
                        Text("Ton email n'est jamais montré aux autres.")
                            .font(.footnote)
                            .foregroundStyle(Color("InkSoft"))
                        Button("Suggérer un resto manquant") { suggests = true }
                            .foregroundStyle(Color("Feet"))
                            .buttonStyle(LinkButtonStyle())
                        NavigationLink("Mon carnet du poulet") { CarnetView(onOpen: onOpenRestaurant) }
                            .foregroundStyle(Color("Feet"))
                            .buttonStyle(LinkButtonStyle())
                        favoriteList
                        blockedList
                        if let error = model.error {
                            Text(error).font(.subheadline).foregroundStyle(Color("Comb"))
                        }
                        Button("Se déconnecter") { Task { await model.signOut() } }
                            .foregroundStyle(Color("Feet"))
                            .buttonStyle(LinkButtonStyle())
                        Button("Supprimer mon compte", role: .destructive) { confirmsDelete = true }
                            .foregroundStyle(Color("Comb"))
                            .buttonStyle(LinkButtonStyle())
                            .disabled(model.isWorking)
                    } else {
                        SignInView(model: model)
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 4) { Text("Données"); OSMCredit() }
                        VStack(alignment: .leading, spacing: 4) { Text("Données"); OSMCredit() }
                    }
                    .font(.footnote)
                    .padding(.top, 16)
                }
                .padding(16)
            }
            .background(Color("Feather"))
            .confirmationDialog("Supprimer ton compte ?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Supprimer mon compte", role: .destructive) { Task { await model.deleteAccount() } }
            } message: {
                Text("Ton pseudo, tes avis, tes signalements, tes blocages, tes suggestions et tes favoris seront effacés. C'est définitif.")
            }
            .sheet(isPresented: $suggests) { SuggestSheet(account: model) }
            .scrollDismissesKeyboard(.interactively)
            .task(id: model.isSignedIn) { await model.loadBlocks() }
            .navigationTitle("Mon compte")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("OK") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                }
            }
        }
    }

    private var favoriteList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Mes favoris").font(.headline).accessibilityAddTraits(.isHeader)
            if favorites.favorites.isEmpty {
                if favorites.isLoading {
                    ProgressView().frame(minHeight: 44)
                } else if let error = favorites.loadError {
                    ViewThatFits {
                        HStack { loadError(error); Spacer(); retryButton }
                        VStack(alignment: .leading, spacing: 4) { loadError(error); retryButton }
                    }
                } else {
                    Text("Pas encore de favori. Touche le cœur d'un resto pour le retrouver ici.")
                        .font(.subheadline)
                        .foregroundStyle(Color("InkSoft"))
                }
            }
            ForEach(favorites.favorites) { restaurant in
                Button { onOpenRestaurant?(restaurant) } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(restaurant.name).font(.body.weight(.semibold)).foregroundStyle(Color("Ink"))
                            if let city = restaurant.city {
                                Text(city).font(.subheadline).foregroundStyle(Color("InkSoft"))
                            }
                        }
                        Spacer(minLength: 0)
                        if onOpenRestaurant != nil {
                            Image(systemName: "map").foregroundStyle(Color("Feet")).accessibilityHidden(true)
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .disabled(onOpenRestaurant == nil)
                .accessibilityHint(onOpenRestaurant == nil ? "" : "Ouvre ce resto sur la carte")
            }
        }
        .padding(.top, 8)
    }

    private func loadError(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Color("Comb"))
    }

    private var retryButton: some View {
        Button("Réessayer") { Task { await favorites.load(signedIn: model.isSignedIn) } }
            .foregroundStyle(Color("Feet"))
            .buttonStyle(LinkButtonStyle())
    }

    private var blockedList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Utilisateurs bloqués").font(.headline).accessibilityAddTraits(.isHeader)
            if model.blocked.isEmpty {
                Text("Aucun utilisateur bloqué").font(.subheadline).foregroundStyle(Color("InkSoft"))
            }
            ForEach(model.blocked) { user in
                HStack {
                    Text(user.nickname)
                    Spacer()
                    Button("Débloquer") { Task { await model.unblock(user) } }
                        .foregroundStyle(Color("Feet"))
                        .buttonStyle(LinkButtonStyle())
                        .accessibilityLabel("Débloquer \(user.nickname)")
                }
            }
        }
        .padding(.top, 8)
    }
}
