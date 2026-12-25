import CoreTransferable
import SwiftUI

/// "Ma rétro du poulet": the picture of my year. Drawn only once a share target asks for it.
struct YearCard: Transferable {
    let year: YearInChicken

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { card in try await card.png() }
            .suggestedFileName("retro-poulet.png")
    }

    @MainActor func png() throws -> Data {
        let renderer = ImageRenderer(content: YearCardView(year: year))
        renderer.scale = 3
        guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}

/// 360 pt square, fixed sizes: it is a picture, not a screen.
struct YearCardView: View {
    let year: YearInChicken

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Text("Ma rétro\ndu poulet \(String(year.year))").font(.display(25, relativeTo: .title)).fixedSize()
                Spacer(minLength: 0)
                Image("chicken-crowned").resizable().scaledToFit().frame(width: 84, height: 84)
            }
            Spacer(minLength: 0)
            Text(year.count == 1 ? "1 resto goûté" : "\(year.count) restos goûtés").font(.display(26, relativeTo: .title2))
            if year.cities > 0 { Text(year.cities == 1 ? "dans 1 ville" : "dans \(year.cities) villes").font(.title3.weight(.semibold)) }
            Text("Mon style : \(year.style.rawValue.lowercased())").font(.headline)
            Text("Mon champion : \(year.best)").font(.headline).lineLimit(2).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Text("La Carto'Poulet").font(.display(20, relativeTo: .title3)).foregroundStyle(Color("Comb"))
        }
        .foregroundStyle(Color("Ink"))
        .padding(24)
        .frame(width: 360, height: 360, alignment: .leading)
        .background(Color("Yolk"))
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }
}
