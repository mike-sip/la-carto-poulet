import SwiftUI

/// A tasted restaurant as an ink stamp: red for fast food, blue with a notched edge for restaurants,
/// on gold when Cocotte's roulette had picked the place.
struct TastingStamp: View {
    let tasting: Tasting
    var isGolden = false

    @Environment(\.colorScheme) private var colorScheme

    private var isFastFood: Bool { tasting.restaurant.kind == "fast_food" }
    private var kind: String { isFastFood ? "Fast food" : "Restaurant" }
    private var ink: Color { Color(isGolden ? "Ink" : isFastFood ? "Comb" : "Feet") }
    /// Stamped by hand: a slight tilt that stays the same for a given restaurant.
    private var tilt: Double { [-7, 5, 8, -4][abs(tasting.restaurant.id) % 4] }

    var body: some View {
        Canvas { context, size in
            // Drawn on a 164 × 164 board, so the lettering grows with the stamp.
            context.scaleBy(x: size.width / 164, y: size.height / 164)
            context.translateBy(x: 82, y: 82)
            ring(76, style: isFastFood ? StrokeStyle(lineWidth: 4) : StrokeStyle(lineWidth: 7, dash: [7, 4.94]), in: context)
            ring(70, style: StrokeStyle(lineWidth: 2), in: context)
            ring(47, style: StrokeStyle(lineWidth: 2), in: context)
            write(tasting.restaurant.name, size: 14.5, display: true, radius: 58, onTop: true, in: context)
            write(kind, size: 12, display: false, radius: 58, onTop: false, in: context)
            if let stick = context.resolveSymbol(id: 0) { context.draw(stick, in: CGRect(x: -19, y: -40, width: 38, height: 38)) }
            context.draw(Text("\(tasting.stars) sur 5").font(.custom("Shrikhand-Regular", fixedSize: 18)).foregroundStyle(ink),
                         at: CGPoint(x: 0, y: 11))
            if let date = tasting.date {
                context.draw(Text(Self.short(date)).font(.system(size: 12, weight: .semibold)).foregroundStyle(ink),
                             at: CGPoint(x: 0, y: 28))
            }
        } symbols: {
            Image("drumstick").resizable().frame(width: 76, height: 76).foregroundStyle(ink).tag(0)
        }
        .background {
            if isGolden { Circle().fill(Color("Yolk")).padding(2) }
        }
        .environment(\.colorScheme, isGolden ? .light : colorScheme)  // yolk stays yellow in dark mode, so its ink stays navy
        .aspectRatio(1, contentMode: .fit)
        .rotationEffect(.degrees(tilt))
        .accessibilityElement()
        .accessibilityLabel(label)
    }

    private var label: String {
        let day = tasting.date.map { ", " + $0.formatted(.dateTime.day().month(.wide).year().locale(Self.french)) } ?? ""
        return "\(tasting.restaurant.name), \(tasting.stars) sur 5, \(kind)\(day)\(isGolden ? ", tampon doré" : "")"
    }

    private static let french = Locale(identifier: "fr_FR")

    /// "12 déc." this year, "déc. 2025" before.
    static func short(_ date: Date, now: Date = .now) -> String {
        Calendar.current.isDate(date, equalTo: now, toGranularity: .year)
            ? date.formatted(.dateTime.day().month(.abbreviated).locale(french))
            : date.formatted(.dateTime.month(.abbreviated).year().locale(french))
    }

    private func ring(_ radius: Double, style: StrokeStyle, in context: GraphicsContext) {
        context.stroke(Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)),
                       with: .color(ink), style: style)
    }

    /// Writes along the ring, letter by letter. Long names shrink a little, then end with "…".
    private func write(_ text: String, size: Double, display: Bool, radius: Double, onTop: Bool, in context: GraphicsContext) {
        let room = radius * .pi * 1.05
        func letters(_ text: String, _ size: Double) -> [(GraphicsContext.ResolvedText, Double)] {
            text.map { letter in
                let font: Font = display ? .custom("Shrikhand-Regular", fixedSize: size) : .system(size: size, weight: .bold)
                let resolved = context.resolve(Text(String(letter)).font(font).foregroundStyle(ink))
                return (resolved, resolved.measure(in: CGSize(width: 100, height: 100)).width)
            }
        }
        func width(_ line: [(GraphicsContext.ResolvedText, Double)]) -> Double { line.map(\.1).reduce(0, +) }

        var line = letters(text, size)
        if width(line) > room {
            let smaller = size * max(room / width(line), 0.8)
            line = letters(text, smaller)
            if width(line) > room {
                let dots = letters("…", smaller)
                while !line.isEmpty, width(line) + width(dots) > room { line.removeLast() }
                line += dots
            }
        }
        var x = -width(line) / 2
        for (letter, width) in line {
            var spot = context
            spot.rotate(by: .radians((x + width / 2) / radius * (onTop ? 1 : -1)))
            spot.draw(letter, at: CGPoint(x: 0, y: onTop ? -radius : radius))
            x += width
        }
    }
}

#Preview {
    let names = ["Le Bon", "La Poule d'Or", "Rôtisserie du Vieux Marché aux Volailles"]
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))]) {
        ForEach(0..<3) { index in
            TastingStamp(tasting: Tasting(restaurant: Restaurant(id: index, name: names[index], kind: index == 1 ? "restaurant" : "fast_food",
                                                                 address: nil, city: "Lyon", lat: 0, lng: 0), stars: 5 - index, date: .now),
                         isGolden: index == 2)
        }
    }
    .padding()
}
