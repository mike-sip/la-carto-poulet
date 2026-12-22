import Foundation
import Supabase

/// One restaurant I rated (`my_tastings` view).
struct Tasting: Decodable, Identifiable, Equatable {
    let restaurant: Restaurant
    let stars: Int
    var id: Int { restaurant.id }

    enum CodingKeys: String, CodingKey { case stars }

    init(restaurant: Restaurant, stars: Int) {
        self.restaurant = restaurant
        self.stars = stars
    }

    /// The row is flat: the restaurant's own columns plus my drumsticks.
    init(from decoder: Decoder) throws {
        restaurant = try Restaurant(from: decoder)
        stars = try decoder.container(keyedBy: CodingKeys.self).decode(Int.self, forKey: .stars)
    }
}

/// One line of a city's ranking.
struct Ranking: Decodable, Equatable {
    let place: Int
    let nickname: String
    let tastings: Int
    let isMe: Bool

    enum CodingKeys: String, CodingKey {
        case place, nickname, tastings
        case isMe = "is_me"
    }
}

protocol CarnetRepository: Sendable {
    /// Restaurants I rated, newest first. Signed-in users only.
    func tastings() async throws -> [Tasting]
    /// Top 10 of a city, plus me.
    func ranking(city: String) async throws -> [Ranking]
}

struct SupabaseCarnetRepository: CarnetRepository {
    func tastings() async throws -> [Tasting] {
        try await supabase.from("my_tastings").select().order("created_at", ascending: false).execute().value
    }

    func ranking(city: String) async throws -> [Ranking] {
        try await supabase.rpc("city_ranking", params: ["p_city": city]).execute().value
    }
}
