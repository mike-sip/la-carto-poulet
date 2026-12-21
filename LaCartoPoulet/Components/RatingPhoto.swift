import SwiftUI

/// A rating photo, fitted to the width, at most 240 pt high so the comment stays in view.
struct RatingPhoto: View {
    let image: Image
    /// Read by VoiceOver, e.g. "Photo de Poulette".
    let label: String

    var body: some View {
        image.resizable().scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: 12))  // before the frame, which is wider than the photo
            .frame(maxWidth: .infinity, maxHeight: 240, alignment: .leading)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isImage)
    }
}

/// Loads a rating photo from its public URL: a spinner, then the photo, or a plain line if it fails.
struct RatingPhotoView: View {
    let url: URL
    let label: String

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                RatingPhoto(image: image, label: label)
            case .failure:
                Label("Photo indisponible", systemImage: "photo")
                    .font(.footnote)
                    .foregroundStyle(Color("InkSoft"))
            default:
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .accessibilityLabel("Chargement de la photo")
            }
        }
    }
}

#Preview("Photo") {
    VStack(spacing: 16) {
        RatingPhoto(image: Image(systemName: "photo.fill"), label: "Ta photo")
        RatingPhotoView(url: URL(string: "https://invalid.example/photo.jpg")!, label: "Photo de Poulette")
    }
    .padding(16)
}

#Preview("Photo, sombre, AX5") {
    VStack(spacing: 16) {
        RatingPhoto(image: Image(systemName: "photo.fill"), label: "Ta photo")
        RatingPhotoView(url: URL(string: "https://invalid.example/photo.jpg")!, label: "Photo de Poulette")
    }
    .padding(16)
    .preferredColorScheme(.dark)
    .dynamicTypeSize(.accessibility5)
}
