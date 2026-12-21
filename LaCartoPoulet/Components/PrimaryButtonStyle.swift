import SwiftUI

/// The filled comb-red button for a screen's main action; shows a spinner while working.
struct PrimaryButtonStyle: ButtonStyle {
    var isWorking = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            configuration.label.opacity(isWorking ? 0 : 1)
            if isWorking { ProgressView().tint(Color("Feather")) }
        }
        .font(.body.weight(.semibold))
        .multilineTextAlignment(.center)
        .foregroundStyle(Color("Feather"))
        .frame(maxWidth: .infinity, minHeight: 44)
        .padding(.vertical, 4)
        .background(Color("Comb"), in: RoundedRectangle(cornerRadius: 12))
        .opacity(configuration.isPressed || !isEnabled ? 0.6 : 1)
    }
}

/// A text button for secondary actions. The 44-pt height sits inside the button, so all of it reacts to a tap;
/// a `.frame` put on the button from outside only adds empty space around the text.
struct LinkButtonStyle: ButtonStyle {
    /// Full width with a border, for "Itinéraire" and the report reasons.
    var isOutlined = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .multilineTextAlignment(isOutlined ? .center : .leading)
            .frame(maxWidth: isOutlined ? .infinity : nil, minHeight: 44)
            .overlay {
                if isOutlined { RoundedRectangle(cornerRadius: 12).stroke(Color("Feet"), lineWidth: 2) }
            }
            .contentShape(Rectangle())
            .opacity(configuration.isPressed || !isEnabled ? 0.6 : 1)
    }
}
