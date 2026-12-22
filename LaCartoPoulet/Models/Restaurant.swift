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
    /// Weekly [start, end] minutes, see `OpeningHours`. The map and the sheet's own query send them.
    var openHours: [[Int]]?
    var timezone: String?
    // Only the sheet's own query sends these; nil when OpenStreetMap doesn't know.
    var phone: String?
    var website: String?
    var takeaway: Bool?
    var halal: Halal?

    enum Halal: String, Decodable {
        case yes, only
        var label: String { self == .only ? "100 % halal" : "Propose du halal" }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, kind, address, city, lat, lng, timezone, phone, website, takeaway, halal
        case avgStars = "avg_stars"
        case openHours = "open_hours"
    }

    var hours: OpeningHours? { OpeningHours(openHours, timeZone: timezone) }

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
