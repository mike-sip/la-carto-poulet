import Foundation
import Observation

/// My favorites, shared by the restaurant sheet's heart and "Mes favoris" in Mon compte.
@Observable @MainActor final class FavoritesViewModel {
    struct ToggleError: Equatable {
        let restaurantID: Int
        let message: String
    }

    private(set) var favorites: [Restaurant] = []
    private(set) var isLoading = false
    /// Shown in Mon compte only.
    private(set) var loadError: String?
    /// Shown only on the sheet of the restaurant whose heart failed.
    private(set) var toggleError: ToggleError?
    /// Restaurants whose toggle is waiting for the server; their heart is disabled so requests can't cross.
    private(set) var pending: Set<Int> = []
    /// Hearts tapped while a load runs: the local state wins over the server's answer, which may predate them.
    private var touchedDuringLoad: Set<Int>?
    private var loadGeneration = 0  // a newer load or a sign-out makes an older load's result stale

    private let repository: FavoriteRepository

    init(repository: FavoriteRepository = SupabaseFavoriteRepository()) {
        self.repository = repository
    }

    func isFavorite(_ restaurantID: Int) -> Bool {
        favorites.contains { $0.id == restaurantID }
    }

    /// Loads my list when signed in; empties it when signed out.
    func load(signedIn: Bool) async {
        loadError = nil
        toggleError = nil
        loadGeneration += 1
        let generation = loadGeneration
        guard signedIn else {
            favorites = []
            isLoading = false
            touchedDuringLoad = nil
            return
        }
        isLoading = true
        touchedDuringLoad = pending  // a request already in flight may land after the server read the list
        defer {
            if generation == loadGeneration {
                isLoading = false
                touchedDuringLoad = nil
            }
        }
        do {
            var fresh = try await repository.favorites()
            guard generation == loadGeneration else { return }
            for id in touchedDuringLoad ?? [] {
                fresh.removeAll { $0.id == id }
                if let local = favorites.first(where: { $0.id == id }) { fresh.insert(local, at: 0) }
            }
            favorites = fresh
        } catch is CancellationError {
        } catch {
            guard generation == loadGeneration else { return }
            loadError = "Impossible de charger tes favoris."
        }
    }

    /// Updates the heart at once, then puts it back with an error if the server refuses.
    func toggle(_ restaurant: Restaurant) async {
        guard !pending.contains(restaurant.id) else { return }
        pending.insert(restaurant.id)
        touchedDuringLoad?.insert(restaurant.id)
        defer { pending.remove(restaurant.id) }
        toggleError = nil
        if let index = favorites.firstIndex(where: { $0.id == restaurant.id }) {
            let removed = favorites.remove(at: index)
            do {
                try await repository.remove(restaurantID: restaurant.id)
            } catch {
                favorites.insert(removed, at: min(index, favorites.count))
                toggleError = ToggleError(restaurantID: restaurant.id, message: "Impossible de retirer ce favori. Réessaie.")
            }
        } else {
            favorites.insert(restaurant, at: 0)
            do {
                try await repository.add(restaurantID: restaurant.id)
            } catch {
                favorites.removeAll { $0.id == restaurant.id }
                toggleError = ToggleError(restaurantID: restaurant.id, message: "Impossible d'ajouter ce favori. Réessaie.")
            }
        }
    }
}
