import Foundation
import Observation

@Observable @MainActor final class CupModel {
    private(set) var cup: Cup?
    private(set) var isLoaded = false
    private(set) var isWorking = false
    private(set) var error: String?
    /// My votes this month, by slot.
    private(set) var mine: [String: Int]
    private let repository: CupRepository
    private let store: UserDefaults
    private static let votesKey = "cupVotes", voterKey = "cupVoter"

    init(repository: CupRepository = SupabaseCupRepository(), store: UserDefaults = .standard) {
        (self.repository, self.store) = (repository, store)
        mine = store.dictionary(forKey: Self.votesKey) as? [String: Int] ?? [:]
    }

    func load() async {
        error = nil
        do {
            cup = try await repository.cup()
            isLoaded = true
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled { self.error = "Impossible de charger la coupe. Vérifie ta connexion." }
        }
    }

    func vote(_ team: Cup.Team, in match: Cup.Match) async {
        guard !isWorking, let cup else { return }
        isWorking = true
        defer { isWorking = false }
        var failed = false
        do {
            try await repository.vote(match: match.match, seed: team.seed, as: voter)
            mine = mine.filter { $0.key.hasPrefix("cup-\(cup.month)") }  // older cups are over
            mine[cup.slot(match)] = team.seed
            store.set(mine, forKey: Self.votesKey)
        } catch { failed = true }
        await load()  // also shows the next round if this one just ended
        if failed, error == nil { error = "Ton vote n'est pas parti. Réessaie." }
    }

    private var voter: UUID {
        if let known = store.string(forKey: Self.voterKey).flatMap(UUID.init) { return known }
        let new = UUID()
        store.set(new.uuidString, forKey: Self.voterKey)
        return new
    }
}
