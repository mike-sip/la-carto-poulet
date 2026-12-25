import Foundation

/// A way of cooking chicken: one stop of the world tour.
enum ChickenStyle: String, CaseIterable, Identifiable {
    case classic = "Classique", fried = "Frit", roasted = "Rôti", portuguese = "Portugais", korean = "Coréen"
    case african = "Africain", indian = "Indien", peruvian = "Péruvien"
    var id: String { rawValue }

    /// From the place's OpenStreetMap cuisine, else its name. Most only say "chicken": those are classics.
    init(cuisine: String?, name: String) {
        let text = "\(cuisine ?? "") \(name)".folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .lowercased()
        let clues: [(ChickenStyle, [String])] = [
            (.korean, ["korean", "coreen"]), (.portuguese, ["portug", "frango", "churrasc"]), (.peruvian, ["peru", "pollo a la brasa"]),
            (.african, ["african", "africain", "braise"]), (.indian, ["indian", "indien", "tandoori", "tikka"]),
            (.roasted, ["rotisserie", "roti "]), (.fried, ["fried", "crousty", "krousty", "tenders", "wings", "kfc", "popeyes"]),
        ]
        self = clues.first { $0.1.contains { (text + " ").contains($0) } }?.0 ?? .classic
    }
}

/// One challenge a week, the same for everyone, won with this week's ratings.
struct WeeklyChallenge: Equatable {
    let text: String
    let isDone: Bool

    init(tastings: [Tasting], now: Date) {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let week = calendar.dateInterval(of: .weekOfYear, for: now)!
        let fresh = tastings.filter { $0.date.map { week.start <= $0 && $0 < week.end } ?? false }
        let before = tastings.filter { $0.date.map { $0 < week.start } ?? true }
        let cities = Set(before.compactMap(\.restaurant.city)), styles = Set(before.map(\.style))
        let all: [(String, Bool)] = [
            ("Note un resto cette semaine.", !fresh.isEmpty),
            ("Goûte un poulet dans une ville nouvelle pour toi.", fresh.contains { $0.restaurant.city.map { !cities.contains($0) } ?? false }),
            ("Note deux restos cette semaine.", fresh.count >= 2),
            ("Goûte un style de poulet nouveau pour toi.", fresh.contains { !styles.contains($0.style) }),
            ("Assieds-toi : note un vrai restaurant, pas un fast food.", fresh.contains { $0.restaurant.kind == "restaurant" }),
            ("Trouve un poulet à 5 pilons.", fresh.contains { $0.stars == 5 }),
        ]
        // Weeks counted from a fixed Monday, so the order never jumps at New Year.
        let monday = calendar.date(from: DateComponents(year: 2026, month: 1, day: 5))!
        let index = calendar.dateComponents([.weekOfYear], from: monday, to: week.start).weekOfYear!
        (text, isDone) = all[((index % all.count) + all.count) % all.count]
    }
}

/// My year of chicken, for the picture to share. Nil without a rating that year.
struct YearInChicken: Equatable {
    let year: Int
    let count: Int
    let cities: Int
    let style: ChickenStyle
    let best: String

    init?(tastings: [Tasting], now: Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        year = calendar.component(.year, from: now)
        let mine = tastings.filter { [year] in $0.date.map { calendar.component(.year, from: $0) == year } ?? false }
        guard let top = mine.max(by: { $0.stars < $1.stars }) else { return nil }
        count = mine.count
        cities = Set(mine.compactMap(\.restaurant.city)).count
        best = top.restaurant.name
        let styles = Dictionary(grouping: mine, by: \.style)
        style = ChickenStyle.allCases.max { (styles[$0]?.count ?? 0) < (styles[$1]?.count ?? 0) }!
    }
}
