import Foundation

/// Usual weekly hours of one place, in its own time zone. Holidays and closures for vacation aren't known.
struct OpeningHours: Equatable {
    static let day = 24 * 60, week = 7 * day
    static let dayNames = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]

    /// Minutes since Monday 00:00; an end after midnight runs past its own day, or past the week on Sunday.
    let intervals: [Range<Int>]
    let timeZone: TimeZone

    /// Nil when nothing usable is known.
    init?(_ pairs: [[Int]]?, timeZone: String?) {
        intervals = (pairs ?? []).filter { $0.count == 2 && $0[0] < $0[1] }.map { $0[0]..<$0[1] }
            .sorted { $0.lowerBound < $1.lowerBound }
        guard !intervals.isEmpty else { return nil }
        self.timeZone = timeZone.flatMap(TimeZone.init(identifier:)) ?? TimeZone(identifier: "Europe/Paris")!
    }

    func minute(at date: Date) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let now = calendar.dateComponents([.weekday, .hour, .minute], from: date)  // weekday 1 is Sunday
        return (now.weekday! + 5) % 7 * Self.day + now.hour! * 60 + now.minute!
    }

    func isOpen(at date: Date) -> Bool { closing(after: minute(at: date)) != nil }

    /// "Ouvert jusqu'à 23h", "Fermé, ouvre à 11h30", "Fermé, ouvre mardi à 11h30".
    func status(at date: Date) -> String {
        let now = minute(at: date)
        if let end = closing(after: now) {
            return end - now >= Self.week ? "Ouvert 24h/24" : "Ouvert jusqu'à \(Self.time(end))"
        }
        return "Fermé, ouvre \(nextOpening(at: date))"
    }

    /// "à 11h30", "demain à 18h", "mardi à 11h30".
    func nextOpening(at date: Date) -> String {
        let now = minute(at: date)
        let next = intervals.map { $0.lowerBound > now ? $0.lowerBound : $0.lowerBound + Self.week }.min()!
        let days = next / Self.day - now / Self.day
        let name = days == 0 ? "" : days == 1 ? "demain " : Self.dayNames[next / Self.day % 7] + " "
        return "\(name)à \(Self.time(next))"
    }

    /// "11h30 – 14h, 18h – 23h" or "Fermé"; 0 is Monday.
    func text(forDay index: Int) -> String {
        if intervals == [0..<Self.week] { return "24h/24" }
        let today = intervals.filter { $0.lowerBound / Self.day == index }
        guard !today.isEmpty else { return "Fermé" }
        return today.map { "\(Self.time($0.lowerBound)) – \(Self.time($0.upperBound))" }.joined(separator: ", ")
    }

    /// When the current opening ends, following intervals that touch; nil if closed now.
    private func closing(after now: Int) -> Int? {
        // Shifted by a week both ways: Sunday night runs into Monday, and the search may pass the end of the week.
        let all = [-Self.week, 0, Self.week].flatMap { shift in
            intervals.map { $0.lowerBound + shift..<$0.upperBound + shift }
        }
        var end = now
        while end - now < Self.week, let next = all.filter({ $0.contains(end) }).map(\.upperBound).max() { end = next }
        return end == now ? nil : end
    }

    private static func time(_ minutes: Int) -> String {
        let (hour, minute) = (minutes / 60 % 24, minutes % 60)
        if hour == 0 && minute == 0 { return "minuit" }
        return minute == 0 ? "\(hour)h" : String(format: "%dh%02d", hour, minute)
    }
}
