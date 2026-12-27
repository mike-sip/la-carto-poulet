import CoreImage.CIFilterBuiltins
import CoreTransferable
import SwiftUI

/// "Approuvé par Cocotte": a picture to print for the window of a crowned place, with a QR code to its page.
struct WindowSticker: Transferable {
    let restaurant: Restaurant
    let stats: RatingStats

    /// Same bar as the crown on the map.
    static func isEarned(_ stats: RatingStats?) -> Bool { stats.map { $0.avgStars >= 4 && $0.ratingCount >= 3 } ?? false }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { sticker in try await WindowStickerView(sticker: sticker).png() }
            .suggestedFileName("autocollant-cocotte.png")
    }

    /// One pixel per module; the view enlarges it without blurring.
    static func qrCode(_ url: URL) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "Q"  // readable behind a dirty window
        return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
    }
}

/// 360 × 480 pt, fixed sizes: it is a picture, not a screen.
struct WindowStickerView: View {
    let sticker: WindowSticker

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Image("chicken-crowned").resizable().scaledToFit().frame(width: 84, height: 84)
                Text("Approuvé\npar Cocotte").font(.display(30, relativeTo: .title)).fixedSize()
            }
            Text(sticker.restaurant.name).font(.display(24, relativeTo: .title2)).multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.6).foregroundStyle(Color("Comb"))
            HStack(spacing: 8) {
                Text(DrumstickRating.formatted(sticker.stats.avgStars)).font(.display(26, relativeTo: .title2))
                DrumstickRating(value: sticker.stats.avgStars, size: 26, emptyColor: Color("Crispy").opacity(0.28))
            }
            if let code = WindowSticker.qrCode(sticker.restaurant.shareURL) {
                Image(decorative: code, scale: 1).interpolation(.none).resizable().scaledToFit()
                    .frame(width: 170, height: 170).padding(8).background(Color("Feather"), in: RoundedRectangle(cornerRadius: 12))
            }
            Text("Et toi, tu lui mets combien de pilons ?").font(.headline)
            Text("La Carto'Poulet").font(.display(18, relativeTo: .title3))
        }
        .foregroundStyle(Color("Ink"))
        .padding(16)
        .frame(width: 360, height: 480)
        .background(Color("Yolk"))
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }
}
