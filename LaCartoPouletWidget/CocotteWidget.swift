import SwiftUI
import WidgetKit

@main
struct CocotteWidgets: WidgetBundle {
    var body: some Widget {
        CocotteWidget()
        CookingLiveActivity()
    }
}

/// Cocotte on the Home Screen: awake while a place last seen on the map is open, asleep otherwise. A tap starts the roulette.
struct CocotteWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Cocotte", provider: Provider()) { entry in
            CocotteWidgetView(entry: entry)
                .containerBackground(Color("Yolk"), for: .widget)
                .widgetURL(URL(string: "lacartopoulet://roulette"))
        }
        .configurationDisplayName("Cocotte")
        .description("Elle dort quand les restos poulet autour de toi sont fermés.")
        .supportedFamilies([.systemSmall])
    }
}

struct Entry: TimelineEntry {
    let date: Date
    /// Nil until the map has been opened once.
    let open: [String]?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, open: ["Le Poulet Doré"]) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry(at: .now, NearbyPlaces.load()))
    }

    /// Every half hour for a day: opening hours are known ahead, so nothing is downloaded.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let nearby = NearbyPlaces.load(), step = 1800.0
        let start = (Date.now.timeIntervalSinceReferenceDate / step).rounded(.down) * step
        let entries = (0..<48).map { entry(at: Date(timeIntervalSinceReferenceDate: start + Double($0) * step), nearby) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func entry(at date: Date, _ nearby: NearbyPlaces?) -> Entry {
        Entry(date: date, open: nearby?.open(at: date).map(\.name))
    }
}

struct CocotteWidgetView: View {
    let entry: Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(entry.open?.isEmpty == true ? "chicken-asleep" : "chicken-pin")
                .resizable().scaledToFit()
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            Text(title).font(.headline).minimumScaleFactor(0.8)
            Text(detail).font(.caption).lineLimit(2).minimumScaleFactor(0.8)
        }
        .foregroundStyle(Color("Ink"))
        .environment(\.colorScheme, .light)  // yolk stays yellow in dark mode, so its text stays navy
    }

    private var title: String {
        switch entry.open?.count {
        case nil: "Cot cot ?"
        case 0?: "Tout dort"
        case 1?: "1 resto ouvert"
        case let count?: "\(count) restos ouverts"
        }
    }

    private var detail: String {
        guard let open = entry.open else { return "Ouvre la carte une fois, je m'occupe du reste." }
        return open.isEmpty ? "Repasse plus tard." : "Touche-moi, je choisis."
    }
}
