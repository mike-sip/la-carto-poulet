import Foundation
import Supabase

/// A group's vote between a few restaurants. Friends vote on docs/conclave.html, without the app.
struct Conclave: Decodable, Equatable {
    struct Choice: Decodable, Equatable, Identifiable {
        let id: Int
        let name: String
        let address: String?
        let city: String?
        let votes: Int
    }

    let closesAt: Date
    let isClosed: Bool
    let isMine: Bool
    let choices: [Choice]

    enum CodingKeys: String, CodingKey {
        case choices, closesAt = "closes_at", isClosed = "is_closed", isMine = "is_mine"
    }

    /// The most votes; a tie goes to the first place drawn, as on the web page.
    var winner: Choice? {
        choices.reduce(nil) { best, choice in choice.votes > (best?.votes ?? -1) ? choice : best }
    }

    static func shareURL(_ id: UUID) -> URL {
        URL(string: "https://mike-sip.github.io/la-carto-poulet/conclave?id=\(id.uuidString.lowercased())")!
    }
}

protocol ConclaveRepository: Sendable {
    /// Signed-in users only.
    func create(_ restaurantIDs: [Int]) async throws -> UUID
    /// Nil once erased, after 7 days.
    func conclave(_ id: UUID) async throws -> Conclave?
    func vote(_ choice: Int, in id: UUID, as voter: UUID) async throws
    /// Does nothing unless I created it.
    func close(_ id: UUID) async throws
}

struct SupabaseConclaveRepository: ConclaveRepository {
    func create(_ restaurantIDs: [Int]) async throws -> UUID {
        try await supabase.rpc("create_conclave", params: ["restaurant_ids": restaurantIDs]).execute().value
    }

    func conclave(_ id: UUID) async throws -> Conclave? {
        try await supabase.rpc("get_conclave", params: ["conclave": id.uuidString]).execute().value
    }

    func vote(_ choice: Int, in id: UUID, as voter: UUID) async throws {
        try await supabase.rpc("vote_conclave", params: ["conclave": AnyJSON.string(id.uuidString),
                                                         "voter_id": .string(voter.uuidString), "choice": .integer(choice)]).execute()
    }

    func close(_ id: UUID) async throws {
        try await supabase.rpc("close_conclave", params: ["conclave": id.uuidString]).execute()
    }
}
