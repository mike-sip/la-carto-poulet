import SwiftUI

/// What can be wrong about a place. The raw values are the ones `place_reports` accepts.
enum PlaceProblem: String, CaseIterable, Identifiable {
    case closed, hours, address, contact, noChicken = "no_chicken"
    var id: Self { self }

    var label: String {
        switch self {
        case .closed: "Fermé pour de bon"
        case .hours: "Mauvais horaires"
        case .address: "Mauvaise adresse"
        case .contact: "Mauvais téléphone ou site web"
        case .noChicken: "Pas de poulet ici"
        }
    }
}

/// "Une info est fausse ?": pick what is wrong, then a thank-you. The admin checks it and fixes OpenStreetMap.
struct PlaceReportSheet: View {
    let restaurant: Restaurant
    let account: AccountViewModel
    let repository: RestaurantRepository

    @Environment(\.dismiss) private var dismiss
    @State private var isWorking = false
    @State private var isDone = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if isDone {
                        Text("Merci, c'est noté !")
                            .font(.display(26, relativeTo: .title2))
                            .accessibilityAddTraits(.isHeader)
                        Text("On vérifie, puis on corrige OpenStreetMap. La carte sera à jour d'ici un mois environ.")
                        Button("Fermer") { dismiss() }.buttonStyle(PrimaryButtonStyle())
                    } else if !account.isSignedIn {
                        Text("Il faut un compte pour signaler une info fausse.").font(.headline)
                        SignInView(model: account)
                    } else {
                        Text("Qu'est-ce qui cloche chez \(restaurant.name) ?").font(.headline)
                        ForEach(PlaceProblem.allCases) { problem in
                            Button(problem.label) { Task { await send(problem) } }
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color("Feet"))
                                .buttonStyle(LinkButtonStyle(isOutlined: true))
                                .disabled(isWorking)
                        }
                        if let error {
                            Label(error, systemImage: "exclamationmark.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(Color("Comb"))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .foregroundStyle(Color("Ink"))
            .background(Color("Feather"))
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Une info est fausse ?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isDone {
                    ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                }
            }
        }
    }

    private func send(_ problem: PlaceProblem) async {
        isWorking = true
        error = nil
        defer { isWorking = false }
        do {
            try await repository.report(restaurantID: restaurant.id, problem: problem)
            isDone = true
        } catch is URLError {
            error = "Pas de connexion. Réessaie quand tu as du réseau."
        } catch {
            self.error = "Ça n'a pas marché. Réessaie."
        }
    }
}
