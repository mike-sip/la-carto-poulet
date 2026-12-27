import SwiftUI

/// "La basse-cour": my birds, then everything around chicken besides the map.
struct YardView: View {
    enum Stop: Hashable { case crunch, kitchen, tour, band(code: String?), cup }

    let account: AccountViewModel
    let candidates: [Restaurant]
    let onOpen: (Restaurant) -> Void
    @State private var path: [Stop]
    @State private var birds: [Bird] = []
    @State private var tapped: Bird?
    @Environment(\.dismiss) private var dismiss
    private static let shown = 12  // more would crowd the yard

    init(account: AccountViewModel, candidates: [Restaurant], start: Stop? = nil, onOpen: @escaping (Restaurant) -> Void) {
        (self.account, self.candidates, self.onOpen) = (account, candidates, onOpen)
        _path = State(initialValue: start.map { [$0] } ?? [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    yard
                    VStack(spacing: 8) {
                        row("Croustimètre", "Croque près du micro, Cocotte note", "waveform", .crunch)
                        row("Cocotte en cuisine", "Le minuteur du poulet maison", "flame.fill", .kitchen)
                        row("La Tournée", "Trois restos à pied, une étape à la fois", "figure.walk", .tour)
                        row("La Bande", "Un carnet commun avec tes amis", "person.3.fill", .band(code: nil))
                        row("La Coupe de France", "Vote pour la capitale du poulet", "trophy.fill", .cup)
                    }
                }
                .foregroundStyle(Color("Ink"))
                .padding(16)
            }
            .background(Color("Feather"))
            .navigationTitle("La basse-cour")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
            .navigationDestination(for: Stop.self) { stop in
                switch stop {
                case .crunch: CrunchView()
                case .kitchen: KitchenView()
                case .tour: TourView(candidates: candidates, onOpen: onOpen)
                case .band(let code): BandView(account: account, code: code ?? "", onOpen: onOpen)
                case .cup: CupView()
                }
            }
        }
        .task(id: account.isSignedIn) { await load() }
    }

    @ViewBuilder private var yard: some View {
        YardScene(birds: Array(birds.suffix(Self.shown))) { tapped = $0 }
            .frame(height: 240)
            .accessibilityElement()
            .accessibilityLabel(birds.isEmpty ? "Ta basse-cour est vide" : "Ta basse-cour : " + birds.map(\.description).joined(separator: ". "))
        Text(tapped?.description ?? caption)
            .font(.subheadline)
            .foregroundStyle(Color("InkSoft"))
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
            .accessibilityHidden(!birds.isEmpty)  // already read with the yard
    }

    private var caption: String {
        birds.isEmpty ? "Cocotte est toute seule. Fais éclore un œuf de la roulette pour lui trouver de la compagnie."
            : "Chaque resto que tu notes nourrit tes oiseaux. Touche-les !"
    }

    private func row(_ title: String, _ detail: String, _ symbol: String, _ stop: Stop) -> some View {
        NavigationLink(value: stop) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.title3).foregroundStyle(Color("Comb")).frame(width: 36)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.body.weight(.semibold))
                    Text(detail).font(.subheadline).foregroundStyle(Color("InkSoft"))
                }
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(Color("Ink"), lineWidth: 2) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func load() async {
        let chicks = Hatchery.load().flock
        if birds.isEmpty { birds = Bird.flock(chicks, tastings: []) }
        guard !chicks.isEmpty, account.isSignedIn else { return }
        // Offline, the birds stay as they are: hungry, not gone.
        if let tastings = try? await SupabaseCarnetRepository().tastings() { birds = Bird.flock(chicks, tastings: tastings) }
    }
}
