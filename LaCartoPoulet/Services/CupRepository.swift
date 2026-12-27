import Foundation
import Supabase

/// This month's cup between cities. Also played on docs/coupe.html, without the app.
struct Cup: Decodable, Equatable {
    struct Team: Decodable, Equatable, Identifiable {
        let seed: Int
        let city: String
        let votes: Int
        var id: Int { seed }
    }
    struct Match: Decodable, Equatable, Identifiable {
        let round: Int
        let match: Int
        let teams: [Team]
        var id: Int { round * 10 + match }
    }

    let month: String
    /// 1 quarter-finals, 2 semi-finals, 3 final, 4 over.
    let round: Int
    let endsAt: Date
    let matches: [Match]
    enum CodingKeys: String, CodingKey { case month, round, matches, endsAt = "ends_at" }

    var current: [Match] { matches.filter { $0.round == round } }
    var roundName: String { ["Quarts de finale", "Demi-finales", "Finale"][min(max(round, 1), 3) - 1] }

    /// Once over; nil when nobody voted in the final. A tie goes to the better seed, as in the database.
    var champion: Team? {
        guard round == 4, let final = matches.first(where: { $0.round == 3 }), final.teams.contains(where: { $0.votes > 0 }) else { return nil }
        return final.teams.max { ($0.votes, $1.seed) < ($1.votes, $0.seed) }
    }

    /// Where my vote for a match is remembered.
    func slot(_ match: Match) -> String { "cup-\(month)-\(match.round)-\(match.match)" }

    static let shareURL = URL(string: "https://mike-sip.github.io/la-carto-poulet/coupe")!
}

protocol CupRepository: Sendable {
    /// Nil while the database knows too few cities.
    func cup() async throws -> Cup?
    func vote(match: Int, seed: Int, as voter: UUID) async throws
}

struct SupabaseCupRepository: CupRepository {
    func cup() async throws -> Cup? { try await supabase.rpc("get_cup").execute().value }

    func vote(match: Int, seed: Int, as voter: UUID) async throws {
        try await supabase.rpc("vote_cup", params: ["p_match": AnyJSON.integer(match), "p_voter": .string(voter.uuidString),
                                                    "p_seed": .integer(seed)]).execute()
    }
}
