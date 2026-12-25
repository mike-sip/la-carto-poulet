import Foundation

/// "Choisis pour moi": which restaurants Cocotte may pick, and the golden stamps her picks earn.
enum Roulette {
    struct Draw: Equatable {
        let restaurants: [Restaurant]
        /// False when nothing is known to be open and the restaurants' hours are unknown.
        let areOpen: Bool
    }

    /// The open ones; failing that, those with unknown hours. Never the previous pick twice in a row if there is a choice.
    static func draw(from restaurants: [Restaurant], at date: Date, previous: Int?) -> Draw? {
        let open = restaurants.filter { $0.hours?.isOpen(at: date) == true }
        let pool = open.isEmpty ? restaurants.filter { $0.hours == nil } : open
        guard !pool.isEmpty else { return nil }
        let others = pool.filter { $0.id != previous }
        return Draw(restaurants: others.isEmpty ? pool : others, areOpen: !open.isEmpty)
    }

    // shortcut: kept on this phone and shared by its accounts, move to a ratings column if golden stamps must follow the user.
    private static let picksKey = "roulettePicks", goldenKey = "goldenStamps"

    static func remember(_ id: Int, in store: UserDefaults = .standard) { insert(id, picksKey, store) }

    /// Call after a rating is published: true if Cocotte had picked the place, whose stamp turns golden.
    static func reward(_ id: Int, in store: UserDefaults = .standard) -> Bool {
        guard ids(picksKey, store).contains(id) else { return false }
        insert(id, goldenKey, store)
        return true
    }

    static func isPick(_ id: Int, in store: UserDefaults = .standard) -> Bool { ids(picksKey, store).contains(id) }

    static func isGolden(_ id: Int, in store: UserDefaults = .standard) -> Bool { ids(goldenKey, store).contains(id) }

    private static func ids(_ key: String, _ store: UserDefaults) -> [Int] { store.array(forKey: key) as? [Int] ?? [] }

    private static func insert(_ id: Int, _ key: String, _ store: UserDefaults) {
        let known = ids(key, store)
        if !known.contains(id) { store.set(known + [id], forKey: key) }
    }
}
