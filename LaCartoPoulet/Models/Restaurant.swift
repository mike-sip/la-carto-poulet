import CoreLocation

struct Restaurant: Decodable, Identifiable, Equatable {
    let id: Int
    let name: String
    let kind: String
    let address: String?
    let city: String?
    let lat: Double
    let lng: Double
    /// Only the map query sends it; nil when nobody rated the place.
    var avgStars: Double?
    /// Only the map query sends it.
    var ratingCount: Int?
    /// Weekly [start, end] minutes, see `OpeningHours`. The map and the sheet's own query send them.
    var openHours: [[Int]]?
    var timezone: String?
    // Only the sheet's own query sends these two; nil when OpenStreetMap doesn't know.
    var phone: String?
    var website: String?
    // The map and the sheet's own query send them; nil when OpenStreetMap doesn't know.
    var takeaway: Bool?
    var halal: Halal?

    enum Halal: String, Decodable {
        case yes, only
        var label: String { self == .only ? "100 % halal" : "Propose du halal" }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, kind, address, city, lat, lng, timezone, phone, website, takeaway, halal
        case avgStars = "avg_stars", ratingCount = "rating_count"
        case openHours = "open_hours"
    }

    var hours: OpeningHours? { OpeningHours(openHours, timeZone: timezone) }

    /// How the chicken looks on the map.
    enum Mood: Equatable { case awake, asleep, crowned }

    /// Asleep when closed, crowned from 4 drumsticks with at least 3 ratings, so one fan isn't enough.
    /// Unknown hours leave it awake.
    func mood(at date: Date) -> Mood {
        if let hours, !hours.isOpen(at: date) { return .asleep }
        return (avgStars ?? 0) >= 4 && (ratingCount ?? 0) >= 3 ? .crowned : .awake
    }

    /// "+33 4 72 71 76 47" → tel:+33472717647.
    var phoneURL: URL? {
        let digits = phone?.filter { $0.isASCII && $0.isNumber || $0 == "+" } ?? ""
        return digits.isEmpty ? nil : URL(string: "tel:\(digits)")
    }

    // Universal links need the domain's root, which GitHub Pages doesn't give a project: the page opens the app instead.
    var shareURL: URL { URL(string: "https://mike-sip.github.io/la-carto-poulet/resto?id=\(id)")! }

    /// 123 for lacartopoulet://resto/123, nil for anything else.
    static func id(fromLink url: URL) -> Int? {
        guard url.scheme == "lacartopoulet", url.host() == "resto" else { return nil }
        return Int(url.lastPathComponent)
    }

    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lng) }
}
