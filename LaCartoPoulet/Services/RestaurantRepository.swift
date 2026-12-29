import MapKit
import Supabase

protocol RestaurantRepository: Sendable {
    func restaurants(in region: MKCoordinateRegion) async throws -> [Restaurant]
    /// Everything the sheet shows; nil when the place is gone from the map.
    func restaurant(id: Int) async throws -> Restaurant?
    /// Name contains the query, ignoring case and accents; at most 20.
    func search(_ query: String) async throws -> [Restaurant]
    /// Sends a missing restaurant to the admin. Signed-in users only.
    func suggest(name: String, address: String, note: String?) async throws
    /// Tells the admin about wrong information. Signed-in users only; reporting twice counts as done.
    func report(restaurantID: Int, problem: PlaceProblem) async throws
}

struct SupabaseRestaurantRepository: RestaurantRepository {
    func restaurants(in region: MKCoordinateRegion) async throws -> [Restaurant] {
        let center = region.center, span = region.span
        return try await supabase.rpc("restaurants_in_bbox", params: [
            "min_lat": center.latitude - span.latitudeDelta / 2,
            "max_lat": center.latitude + span.latitudeDelta / 2,
            "min_lng": center.longitude - span.longitudeDelta / 2,
            "max_lng": center.longitude + span.longitudeDelta / 2,
        ]).execute().value
    }

    func restaurant(id: Int) async throws -> Restaurant? {
        let rows: [Restaurant] = try await supabase.from("restaurant_info").select().eq("id", value: id).execute().value
        return rows.first
    }

    func search(_ query: String) async throws -> [Restaurant] {
        try await supabase.rpc("search_restaurants", params: ["q": query]).execute().value
    }

    func suggest(name: String, address: String, note: String?) async throws {
        let userID = try await supabase.auth.session.user.id
        try await supabase.from("suggestions")
            .insert(["user_id": AnyJSON.string(userID.uuidString), "name": .string(name), "address": .string(address),
                     "note": note.map(AnyJSON.string) ?? .null])
            .execute()
    }

    func report(restaurantID: Int, problem: PlaceProblem) async throws {
        do {
            let userID = try await supabase.auth.session.user.id
            try await supabase.from("place_reports")
                .insert(["restaurant_id": AnyJSON.integer(restaurantID), "user_id": .string(userID.uuidString),
                         "reason": .string(problem.rawValue)])
                .execute()
        } catch let error as PostgrestError where error.code == "23505" {}
    }
}

protocol RatingRepository: Sendable {
    /// Visible ratings, newest first.
    func ratings(for restaurantID: Int) async throws -> [Rating]
    /// Nil when nobody rated it yet.
    func stats(for restaurantID: Int) async throws -> RatingStats?
    /// The signed-in user's rating here, nil if they haven't rated it.
    func myRating(for restaurantID: Int) async throws -> MyRating?
    /// Adds my rating, or updates it when `id` is given. A nil `photoPath` removes the photo.
    func save(id: Int?, restaurantID: Int, stars: Int, comment: String?, photoPath: String?) async throws
    func delete(id: Int) async throws
    /// Uploads a compressed JPEG into my own folder and returns its storage path.
    func uploadPhoto(_ jpeg: Data) async throws -> String
    func deletePhoto(path: String) async throws
    /// Public URL of a rating photo, for `AsyncImage`.
    func photoURL(path: String) -> URL?
    /// Reporting twice counts as done.
    func report(ratingID: Int, reason: ReportReason) async throws
}

struct SupabaseRatingRepository: RatingRepository {
    func ratings(for restaurantID: Int) async throws -> [Rating] {
        try await supabase.from("rating_list")
            .select("id, stars, comment, created_at, nickname, user_id, is_mine, photo_path")
            .eq("restaurant_id", value: restaurantID)
            .order("created_at", ascending: false)
            .execute().value
    }

    func stats(for restaurantID: Int) async throws -> RatingStats? {
        let rows: [RatingStats] = try await supabase.from("restaurant_stats")
            .select("avg_stars, rating_count")
            .eq("restaurant_id", value: restaurantID)
            .execute().value
        return rows.first
    }

    func myRating(for restaurantID: Int) async throws -> MyRating? {
        let userID = try await supabase.auth.session.user.id
        let mine: [MyRating] = try await supabase.from("ratings")
            .select("id, stars, comment, hidden, photo_path")
            .eq("restaurant_id", value: restaurantID)
            .eq("user_id", value: userID)
            .execute().value
        return mine.first
    }

    func save(id: Int?, restaurantID: Int, stars: Int, comment: String?, photoPath: String?) async throws {
        // AnyJSON so a removed comment or photo is sent as null instead of being left out.
        var fields: [String: AnyJSON] = ["stars": .integer(stars), "comment": comment.map(AnyJSON.string) ?? .null,
                                         "photo_path": photoPath.map(AnyJSON.string) ?? .null]
        if let id {
            try await supabase.from("ratings").update(fields).eq("id", value: id).execute()
        } else {
            fields["restaurant_id"] = .integer(restaurantID)
            fields["user_id"] = .string(try await supabase.auth.session.user.id.uuidString)
            try await supabase.from("ratings").insert(fields).execute()
        }
    }

    func delete(id: Int) async throws {
        try await supabase.from("ratings").delete().eq("id", value: id).execute()
    }

    func uploadPhoto(_ jpeg: Data) async throws -> String {
        // Lowercased: Postgres prints UUIDs in lowercase, and the folder must match auth.uid()::text.
        let folder = try await supabase.auth.session.user.id.uuidString.lowercased()
        let path = "\(folder)/\(UUID().uuidString.lowercased()).jpg"
        try await Self.photos.upload(path, data: jpeg, options: FileOptions(contentType: "image/jpeg"))
        return path
    }

    func deletePhoto(path: String) async throws {
        _ = try await Self.photos.remove(paths: [path])
    }

    func photoURL(path: String) -> URL? {
        try? Self.photos.getPublicURL(path: path)
    }

    /// Frees every photo file of mine before the account goes: SQL alone only drops their rows.
    static func deleteAllMyPhotos() async {
        guard let folder = try? await supabase.auth.session.user.id.uuidString.lowercased(),
              // shortcut: one page of 1000 photos (one per rated restaurant); page through if anyone gets near it.
              let files = try? await photos.list(path: folder, options: SearchOptions(limit: 1000)),
              !files.isEmpty else { return }
        _ = try? await photos.remove(paths: files.map { "\(folder)/\($0.name)" })
    }

    private static var photos: StorageFileApi { supabase.storage.from("rating-photos") }

    func report(ratingID: Int, reason: ReportReason) async throws {
        do {
            let userID = try await supabase.auth.session.user.id
            try await supabase.from("reports")
                .insert(["rating_id": AnyJSON.integer(ratingID), "reporter_id": .string(userID.uuidString),
                         "reason": .string(reason.rawValue)])
                .execute()
        } catch let error as PostgrestError where error.code == "23505" {}
    }
}
