import SwiftUI

/// The heart on the restaurant sheet. Takes plain values so it works in previews.
struct FavoriteButton: View {
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? "heart.fill" : "heart")
                .font(.title2)
                .foregroundStyle(Color("Comb"))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Favori")
        .accessibilityValue(isOn ? "Dans tes favoris" : "Pas dans tes favoris")
        .accessibilityHint(isOn ? "Retire ce resto de tes favoris" : "Ajoute ce resto à tes favoris")
        .accessibilityAddTraits(.isToggle)
    }
}

#Preview("Light") {
    HStack { FavoriteButton(isOn: false) {}; FavoriteButton(isOn: true) {} }.padding(16).background(Color("Yolk"))
}

#Preview("Dark") {
    HStack { FavoriteButton(isOn: false) {}; FavoriteButton(isOn: true) {} }.padding(16).background(Color("Yolk"))
        .environment(\.colorScheme, .dark)
}

#Preview("AX5") {
    HStack { FavoriteButton(isOn: false) {}; FavoriteButton(isOn: true) {} }.padding(16).background(Color("Yolk"))
        .environment(\.dynamicTypeSize, .accessibility5)
}
