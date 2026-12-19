import Foundation
import Testing
@testable import LaCartoPoulet

final class FakeFavoriteRepository: FavoriteRepository, @unchecked Sendable {
    var saved: [Restaurant] = []
    var failure: Error?

    func favorites() async throws -> [Restaurant] {
        if let failure { throw failure }
        return saved
    }
    func add(restaurantID: Int) async throws {
        if let failure { throw failure }
        saved.insert(FavoritesViewModelTests.restaurant(restaurantID), at: 0)
    }
    func remove(restaurantID: Int) async throws {
        if let failure { throw failure }
        saved.removeAll { $0.id == restaurantID }
    }
}

@MainActor struct FavoritesViewModelTests {
    nonisolated static func restaurant(_ id: Int) -> Restaurant {
        Restaurant(id: id, name: "Poulet \(id)", kind: "fast_food", address: nil, city: "Lyon", lat: 45.75, lng: 4.84)
    }

    @Test func toggleAddsThenRemoves() async {
        let repo = FakeFavoriteRepository()
        let model = FavoritesViewModel(repository: repo)
        await model.load(signedIn: true)
        await model.toggle(Self.restaurant(1))
        #expect(model.isFavorite(1) && repo.saved.map(\.id) == [1])
        await model.toggle(Self.restaurant(2))
        #expect(model.favorites.map(\.id) == [2, 1])
        await model.toggle(Self.restaurant(1))
        #expect(!model.isFavorite(1) && repo.saved.map(\.id) == [2])
        #expect(model.toggleError == nil && model.pending.isEmpty)
    }

    @Test func failedAddRollsBack() async {
        let repo = FakeFavoriteRepository()
        let model = FavoritesViewModel(repository: repo)
        repo.failure = URLError(.notConnectedToInternet)
        await model.toggle(Self.restaurant(1))
        #expect(!model.isFavorite(1))
        #expect(model.toggleError == .init(restaurantID: 1, message: "Impossible d'ajouter ce favori. Réessaie."))
        #expect(model.loadError == nil)
    }

    @Test func failedRemoveRestoresTheSamePlace() async {
        let repo = FakeFavoriteRepository()
        repo.saved = [1, 2, 3].map(Self.restaurant)
        let model = FavoritesViewModel(repository: repo)
        await model.load(signedIn: true)
        repo.failure = URLError(.timedOut)
        await model.toggle(Self.restaurant(2))
        #expect(model.favorites.map(\.id) == [1, 2, 3])
        #expect(model.toggleError == .init(restaurantID: 2, message: "Impossible de retirer ce favori. Réessaie."))
        repo.failure = nil
        await model.toggle(Self.restaurant(2))
        #expect(model.favorites.map(\.id) == [1, 3] && model.toggleError == nil)
    }

    @Test func heartUpdatesBeforeTheServerAnswers() async {
        let repo = SlowFavoriteRepository()
        let model = FavoritesViewModel(repository: repo)
        let task = Task { await model.toggle(Self.restaurant(1)) }
        await repo.started()
        #expect(model.isFavorite(1) && model.pending == [1])
        await model.toggle(Self.restaurant(1))  // ignored while the first one is in flight
        #expect(model.isFavorite(1))
        repo.finish()
        await task.value
        #expect(model.isFavorite(1) && model.pending.isEmpty)
    }

    @Test func heartTappedDuringALoadSurvivesIt() async {
        let repo = SlowLoadFavoriteRepository()
        repo.saved = [Self.restaurant(1), Self.restaurant(2)]
        let model = FavoritesViewModel(repository: repo)
        let load = Task { await model.load(signedIn: true) }
        await repo.started()
        await model.toggle(Self.restaurant(3))  // add lands after the server read the list
        repo.finish()  // returns the list without 3
        await load.value
        #expect(model.favorites.map(\.id) == [3, 1, 2])
    }

    @Test func signOutDuringALoadWins() async {
        let repo = SlowLoadFavoriteRepository()
        repo.saved = [Self.restaurant(1)]
        let model = FavoritesViewModel(repository: repo)
        let load = Task { await model.load(signedIn: true) }
        await repo.started()
        await model.load(signedIn: false)
        repo.finish()  // the stale load returns the old user's list
        await load.value
        #expect(model.favorites.isEmpty && !model.isLoading)
    }

    @Test func signOutEmptiesTheList() async {
        let repo = FakeFavoriteRepository()
        repo.saved = [Self.restaurant(1)]
        let model = FavoritesViewModel(repository: repo)
        await model.load(signedIn: true)
        #expect(model.isFavorite(1))
        await model.load(signedIn: false)
        #expect(model.favorites.isEmpty)
    }

    @Test func loadFailureKeepsTheList() async {
        let repo = FakeFavoriteRepository()
        repo.saved = [Self.restaurant(1)]
        let model = FavoritesViewModel(repository: repo)
        await model.load(signedIn: true)
        repo.failure = URLError(.notConnectedToInternet)
        await model.load(signedIn: true)
        #expect(model.isFavorite(1) && model.loadError == "Impossible de charger tes favoris.")
        #expect(model.toggleError == nil)
    }
}

/// Holds `favorites()` until the test calls `finish()`, returning the list as it was when the read started.
@MainActor final class SlowLoadFavoriteRepository: FavoriteRepository, @unchecked Sendable {
    var saved: [Restaurant] = []
    private var startedContinuation: CheckedContinuation<Void, Never>?
    private var finishContinuation: CheckedContinuation<Void, Never>?
    private var hasStarted = false

    func favorites() async throws -> [Restaurant] {
        let snapshot = saved
        hasStarted = true
        startedContinuation?.resume()
        await withCheckedContinuation { finishContinuation = $0 }
        return snapshot
    }
    func add(restaurantID: Int) async throws { saved.insert(FavoritesViewModelTests.restaurant(restaurantID), at: 0) }
    func remove(restaurantID: Int) async throws { saved.removeAll { $0.id == restaurantID } }

    func started() async {
        if hasStarted { return }
        await withCheckedContinuation { startedContinuation = $0 }
    }
    func finish() { finishContinuation?.resume() }
}

/// Holds `add` until the test calls `finish()`, to look at the state mid-request.
@MainActor final class SlowFavoriteRepository: FavoriteRepository, @unchecked Sendable {
    private var startedContinuation: CheckedContinuation<Void, Never>?
    private var finishContinuation: CheckedContinuation<Void, Never>?
    private var hasStarted = false

    nonisolated func favorites() async throws -> [Restaurant] { [] }
    func add(restaurantID: Int) async throws {
        hasStarted = true
        startedContinuation?.resume()
        await withCheckedContinuation { finishContinuation = $0 }
    }
    nonisolated func remove(restaurantID: Int) async throws {}

    func started() async {
        if hasStarted { return }
        await withCheckedContinuation { startedContinuation = $0 }
    }
    func finish() { finishContinuation?.resume() }
}
