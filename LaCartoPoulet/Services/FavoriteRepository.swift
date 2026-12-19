import Supabase

protocol FavoriteRepository: Sendable {
    /// My saved restaurants, newest first. Signed-in users only.
    func favorites() async throws -> [Restaurant]
    /// Saving twice counts as done.
    func add(restaurantID: Int) async throws
    func remove(restaurantID: Int) async throws
}

struct SupabaseFavoriteRepository: FavoriteRepository {
    func favorites() async throws -> [Restaurant] {
        try await supabase.from("my_favorites")
            .select("id, name, kind, address, city, lat, lng")
            .order("created_at", ascending: false)
            .execute().value
    }

    func add(restaurantID: Int) async throws {
        do {
            let userID = try await supabase.auth.session.user.id
            try await supabase.from("favorites")
                .insert(["user_id": AnyJSON.string(userID.uuidString), "restaurant_id": .integer(restaurantID)])
                .execute()
        } catch let error as PostgrestError where error.code == "23505" {}
    }

    func remove(restaurantID: Int) async throws {
        // RLS limits the delete to my own row.
        try await supabase.from("favorites").delete().eq("restaurant_id", value: restaurantID).execute()
    }
}
