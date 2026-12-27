import ActivityKit
import SwiftUI
import WidgetKit

/// The chicken in the oven, on the Lock Screen and in the Dynamic Island. The clock runs without the app.
struct CookingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CookingActivity.self) { context in
            HStack(spacing: 12) {
                Image("chicken-pin").resizable().scaledToFit().frame(width: 52, height: 52).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(context.attributes.title).font(.headline)
                    if context.isStale {
                        Text("C'est l'heure ! Vérifie 74 °C à cœur.").font(.subheadline)
                    } else {
                        ProgressView(timerInterval: context.attributes.start...context.attributes.end, countsDown: false) { EmptyView() }
                            currentValueLabel: { EmptyView() }
                            .tint(Color("Comb"))
                    }
                }
                Spacer(minLength: 0)
                if !context.isStale { clock(context).font(.title2.weight(.bold)).frame(width: 88) }
            }
            .foregroundStyle(Color("Ink"))
            .padding(16)
            .environment(\.colorScheme, .light)  // yolk stays yellow in dark mode, so its text stays navy
            .activityBackgroundTint(Color("Yolk"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { chicken }
                DynamicIslandExpandedRegion(.trailing) { clock(context).font(.title2.weight(.bold)).frame(width: 88) }
                DynamicIslandExpandedRegion(.bottom) { Text(context.isStale ? "C'est l'heure ! Vérifie 74 °C à cœur." : context.attributes.title) }
            } compactLeading: { chicken } compactTrailing: { clock(context).frame(width: 56) } minimal: { chicken }
        }
    }

    private var chicken: some View { Image("chicken-pin").resizable().scaledToFit().frame(maxWidth: 32, maxHeight: 32) }

    private func clock(_ context: ActivityViewContext<CookingActivity>) -> some View {
        Text(timerInterval: context.attributes.start...context.attributes.end, countsDown: true)
            .monospacedDigit().multilineTextAlignment(.trailing)
    }
}
