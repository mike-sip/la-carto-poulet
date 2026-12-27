import Observation

@Observable @MainActor final class BandModel {
    /// Nil without a band, once `isLoaded`.
    private(set) var band: Band?
    private(set) var isLoaded = false
    private(set) var isWorking = false
    private(set) var error: String?
    private let repository: BandRepository

    init(repository: BandRepository = SupabaseBandRepository()) { self.repository = repository }

    func load() async {
        error = nil
        do {
            band = try await repository.mine()
            isLoaded = true
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled { self.error = "Impossible de charger ta bande. Vérifie ta connexion." }
        }
    }

    func create(name: Int) async { await work { try await self.repository.create(name: name) } }
    func join(_ code: String) async { await work { try await self.repository.join(code) } }
    func leave() async { await work { try await self.repository.leave() } }

    private func work(_ action: () async throws -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        var problem: String?
        do { try await action() } catch BandFailure.unknownCode {
            problem = "Ce code n'ouvre aucune bande. Demande à tes amis de renvoyer le lien."
        } catch BandFailure.full {
            problem = "Cette bande est complète : 12 membres au maximum."
        } catch BandFailure.alreadyInOne {
            problem = "Tu as déjà une bande. Quitte-la d'abord."
        } catch {
            problem = "Ça n'a pas marché. Vérifie ta connexion et réessaie."
        }
        await load()
        if let problem { error = problem }
    }
}
