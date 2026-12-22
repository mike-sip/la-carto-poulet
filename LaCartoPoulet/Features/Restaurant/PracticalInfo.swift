import SwiftUI

/// Hours, phone, website, takeaway and halal, for the places where OpenStreetMap knows them.
struct PracticalInfo: View {
    let restaurant: Restaurant

    var body: some View {
        let hours = restaurant.hours
        let website = restaurant.website.flatMap(URL.init(string:))
        if hours != nil || website != nil || restaurant.phoneURL != nil || restaurant.takeaway == true || restaurant.halal != nil {
            VStack(alignment: .leading, spacing: 0) {
                if let hours { HoursRow(hours: hours) }
                if let url = restaurant.phoneURL, let phone = restaurant.phone {
                    Link(destination: url) { row(phone, icon: "phone.fill") }
                        .foregroundStyle(Color("Feet"))
                        .accessibilityLabel("Appeler le \(phone)")
                }
                if let website {
                    Link(destination: website) { row("Site web", icon: "globe") }.foregroundStyle(Color("Feet"))
                }
                if restaurant.takeaway == true { row("À emporter", icon: "bag.fill") }
                if let halal = restaurant.halal { row(halal.label, icon: "checkmark.seal.fill") }
                Text("Infos OpenStreetMap, elles peuvent avoir changé.")
                    .font(.footnote)
                    .foregroundStyle(Color("InkSoft"))
            }
            .font(.subheadline)
            .foregroundStyle(Color("Ink"))
            .padding(.bottom, 16)
        }
    }

    private func row(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
    }
}

/// "Ouvert jusqu'à 23h", unfolding into the seven days.
private struct HoursRow: View {
    let hours: OpeningHours

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(0..<7, id: \.self) { day in
                    let name = Text(OpeningHours.dayNames[day].capitalized).fontWeight(day == today ? .bold : .regular)
                    let text = Text(hours.text(forDay: day)).fontWeight(day == today ? .bold : .regular)
                    ViewThatFits(in: .horizontal) {
                        HStack { name; Spacer(); text }
                        VStack(alignment: .leading) { name; text }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.vertical, 8)
        } label: {
            // Checked every minute, so a sheet left open doesn't lie.
            TimelineView(.everyMinute) { context in
                Label(hours.status(at: context.date), systemImage: "clock.fill")
                    .fontWeight(.semibold)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(Color("Ink"))
                    .frame(minHeight: 44)
            }
        }
        .tint(Color("Feet"))
    }

    private var today: Int { hours.minute(at: .now) / OpeningHours.day }
}

private let sample = Restaurant(id: 1, name: "Le Poulet Doré", kind: "fast_food", address: nil, city: "Lyon", lat: 45.75, lng: 4.84,
                                openHours: (0..<6).map { [$0 * 1440 + 690, $0 * 1440 + 1380] }, phone: "+33 4 72 00 00 00",
                                website: "https://example.com", takeaway: true, halal: .only)

#Preview("Light") { PracticalInfo(restaurant: sample).padding(16) }
#Preview("Dark") { PracticalInfo(restaurant: sample).padding(16).background(Color("Feather")).environment(\.colorScheme, .dark) }
#Preview("AX5") { ScrollView { PracticalInfo(restaurant: sample).padding(16) }.environment(\.dynamicTypeSize, .accessibility5) }
