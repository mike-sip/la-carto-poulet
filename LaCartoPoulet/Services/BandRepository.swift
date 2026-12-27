import Foundation
import Supabase

/// Friends who share a carnet.
struct Band: Decodable, Equatable {
    struct Member: Decodable, Equatable, Identifiable {
        let nickname: String
        let isMe: Bool
        let total: Int
        /// Places rated this month.
        let month: Int
        var id: String { nickname }
        enum CodingKeys: String, CodingKey { case nickname, total, month, isMe = "is_me" }
    }

    struct Place: Decodable, Equatable, Identifiable {
        struct Score: Decodable, Equatable { let nickname: String; let stars: Int }
        let restaurant: Restaurant
        let ratings: [Score]
        var id: Int { restaurant.id }

        /// Two drumsticks apart or more.
        var isDisputed: Bool { (ratings.map(\.stars).max() ?? 0) - (ratings.map(\.stars).min() ?? 0) >= 2 }

        enum CodingKeys: String, CodingKey { case ratings }
        init(restaurant: Restaurant, ratings: [Score]) { (self.restaurant, self.ratings) = (restaurant, ratings) }
        init(from decoder: Decoder) throws {
            restaurant = try Restaurant(from: decoder)
            ratings = try decoder.container(keyedBy: CodingKeys.self).decode([Score].self, forKey: .ratings)
        }
    }

    let name: Int
    let code: String
    let members: [Member]
    let places: [Place]

    /// The database keeps the index: only ever add at the end, and raise its limit with it.
    static let names = ["Les Crêtes Rouges", "Les Becs Fins", "Les Plumes Folles", "Les Ailes de Nuit",
                        "Les Cuisses d'Or", "Les Cocottes Minute", "Les Fous du Pilon", "Les Œufs Brouillés"]

    var title: String { Self.names.indices.contains(name) ? Self.names[name] : "Ma bande" }

    /// The most places rated this month; several on a tie, nobody on an empty month.
    var goldenBeaks: [Member] {
        let best = members.map(\.month).max() ?? 0
        return best == 0 ? [] : members.filter { $0.month == best }
    }

    var shareURL: URL { URL(string: "https://mike-sip.github.io/la-carto-poulet/bande?code=\(code)")! }

    /// The code in lacartopoulet://bande/<code>, nil for anything else.
    static func code(fromLink url: URL) -> String? {
        guard url.scheme == "lacartopoulet", url.host() == "bande",
              url.lastPathComponent.wholeMatch(of: /[0-9A-Fa-f]{10}/) != nil else { return nil }
        return url.lastPathComponent.uppercased()
    }
}

enum BandFailure: Error { case unknownCode, full, alreadyInOne }

/// Signed-in users only.
protocol BandRepository: Sendable {
    func mine() async throws -> Band?
    func create(name: Int) async throws
    func join(_ code: String) async throws
    func leave() async throws
}

struct SupabaseBandRepository: BandRepository {
    func mine() async throws -> Band? { try await supabase.rpc("my_band").execute().value }

    func create(name: Int) async throws { try await explained { try await supabase.rpc("create_band", params: ["p_name": name]).execute() } }

    func join(_ code: String) async throws { try await explained { try await supabase.rpc("join_band", params: ["p_code": code]).execute() } }

    func leave() async throws { try await supabase.rpc("leave_band").execute() }

    private func explained(_ work: () async throws -> Void) async throws {
        do { try await work() } catch let error as PostgrestError {
            switch error.code {
            case "P0002": throw BandFailure.unknownCode
            case "54000": throw BandFailure.full
            case "23505": throw BandFailure.alreadyInOne
            default: throw error
            }
        }
    }
}
