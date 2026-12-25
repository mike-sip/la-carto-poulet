import Foundation
import Observation

@Observable @MainActor final class ConclaveModel {
    /// Drawn, not shared yet.
    private(set) var drawn: [Restaurant] = []
    /// The vote under way, or just finished.
    private(set) var conclave: Conclave?
    private(set) var id: UUID?
    private(set) var myVote: Int?
    private(set) var isWorking = false
    private(set) var isLoading = true
    private(set) var error: String?

    private let candidates: [Restaurant]
    private let repository: ConclaveRepository
    private let store: UserDefaults
    // Kept so that closing the sheet doesn't lose the vote under way.
    private static let idKey = "conclave", voteKey = "conclaveVote", voterKey = "conclaveVoter"

    init(candidates: [Restaurant], repository: ConclaveRepository = SupabaseConclaveRepository(), store: UserDefaults = .standard) {
        self.candidates = candidates
        self.repository = repository
        self.store = store
        id = store.string(forKey: Self.idKey).flatMap(UUID.init)
        myVote = store.object(forKey: Self.voteKey) as? Int
        draw()
    }

    var canStart: Bool { drawn.count >= 2 }

    /// Three places Cocotte could pick right now: open ones, or those with unknown hours.
    func draw(at date: Date = .now) {
        let pool = Roulette.draw(from: candidates, at: date, previous: nil)?.restaurants ?? []
        drawn = Array(pool.shuffled().prefix(3))
    }

    /// Fetches the vote under way. False when there is nothing more to wait for.
    @discardableResult func refresh() async -> Bool {
        defer { isLoading = false }
        guard let id, !isWorking else { return id != nil }
        do {
            let fresh = try await repository.conclave(id)
            guard id == self.id, !isWorking else { return self.id != nil }  // changed meanwhile: that answer is older
            guard let fresh else { forget(); return false }
            conclave = fresh
            error = nil
            return !fresh.isClosed
        } catch {
            if !Task.isCancelled { self.error = "Pas de réseau. Nouvel essai dans quelques secondes." }
            return true
        }
    }

    func start() async {
        await work(failure: "Le conclave n'a pas pu s'ouvrir. Vérifie ta connexion ; c'est 10 par jour au maximum.") {
            let new = try await self.repository.create(self.drawn.map(\.id))
            self.forget()
            self.id = new
            self.store.set(new.uuidString, forKey: Self.idKey)
        }
    }

    func vote(_ choice: Int) async {
        guard let id else { return }
        await work(failure: "Ton vote n'est pas parti. Réessaie.") {
            try await self.repository.vote(choice, in: id, as: self.voter)
            self.myVote = choice
            self.store.set(choice, forKey: Self.voteKey)
        }
    }

    func close() async {
        guard let id else { return }
        await work(failure: "Le conclave n'a pas pu se fermer. Réessaie.") { try await self.repository.close(id) }
    }

    /// Back to a fresh draw.
    func restart() {
        forget()
        draw()
    }

    private func work(failure: String, _ action: () async throws -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        error = nil
        var problem: String?
        do { try await action() } catch { problem = failure }
        isWorking = false
        await refresh()
        if let problem { error = problem }
    }

    private func forget() {
        id = nil
        conclave = nil
        myVote = nil
        store.removeObject(forKey: Self.idKey)
        store.removeObject(forKey: Self.voteKey)
    }

    private var voter: UUID {
        if let known = store.string(forKey: Self.voterKey).flatMap(UUID.init) { return known }
        let new = UUID()
        store.set(new.uuidString, forKey: Self.voterKey)
        return new
    }
}
