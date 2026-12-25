import SwiftUI

/// Cocotte on the map: she waits bottom left, talks when tapped, and runs the roulette.
struct MapCocotte: View {
    let model: MapViewModel
    /// A sheet or the search covers her: she stays still and doesn't hear the phone being shaken.
    let isCovered: Bool
    /// Where a restaurant is on screen, in global coordinates.
    let locate: (Restaurant) -> CGPoint?
    @Binding var isRunning: Bool
    let onPick: (Restaurant) -> Void
    /// "On est plusieurs": the group votes instead.
    let onConclave: () -> Void

    private struct Bubble: Equatable {
        let text: String
        var offersRoulette = false
    }

    private struct Reading: Equatable {
        let bubble: Bubble?
        let isVisible: Bool
    }

    private enum Egg { case whole, hatched }

    @State private var cue: CocotteView.Cue?
    @State private var bubble: Bubble?
    @State private var home = CGRect.zero
    @State private var offset = CGSize.zero
    @State private var egg: Egg?
    @State private var eggOffset = CGSize.zero
    @State private var previous: Int?
    @AppStorage(CocotteLines.mutedKey) private var isMuted = false
    @AppStorage("metCocotte") private var hasMet = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private static let size = 84.0

    /// What she says now: her own bubble first, then a remark about an empty map.
    private var shownBubble: Bubble? {
        if isRunning { return nil }
        if let bubble { return bubble }
        return model.isEmptyArea && !model.isTooFar && !model.failed && !isMuted ? Bubble(text: CocotteLines.emptyMap) : nil
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ZStack {
                ZStack { eggView }.offset(eggOffset)  // the stack keeps the egg's scaling out of the offset, or it slides
                Button(action: tap) {
                    CocotteView(cue: cue).frame(width: Self.size, height: Self.size).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .offset(offset)
                .accessibilityLabel("Cocotte")
                .accessibilityHint("Elle choisit un resto pour toi")
            }
            .frame(width: Self.size, height: Self.size)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { home = $0 }
            if let shownBubble {
                bubbleView(shownBubble).transition(.scale(scale: 0.6, anchor: .bottomLeading).combined(with: .opacity))
            }
            Spacer(minLength: 0)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)  // bigger hides the map
        .animation(reduceMotion ? nil : .spring(duration: 0.3), value: shownBubble)
        .onAppear {
            guard !hasMet else { return }
            hasMet = true
            say(CocotteLines.hello, .hello)
        }
        .onReceive(NotificationCenter.default.publisher(for: .phoneShaken)) { _ in
            if !isCovered { spin() }
        }
        .task(id: Reading(bubble: bubble, isVisible: !isCovered && scenePhase == .active)) {
            // A remark leaves by itself once there was time to read it; the offer waits for an answer.
            guard let bubble, !bubble.offersRoulette, !isCovered, scenePhase == .active else { return }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { self.bubble = nil }
        }
        .task(id: RouletteRequest.shared.isPending && !isCovered && model.region != nil) {
            // Asked by Siri or the widget. At launch the map first flies to the user and loads: wait for it.
            guard RouletteRequest.shared.isPending, !isCovered, model.region != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            for _ in 0..<20 where model.isLoading { try? await Task.sleep(for: .seconds(0.25)) }
            guard !Task.isCancelled else { return }
            RouletteRequest.shared.isPending = false
            spin()
        }
        .task(id: isCovered || isRunning) {
            // A small sign of life now and then. No drawing in between, to spare the battery.
            guard !isCovered, !isRunning, !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(.random(in: 6...10)))
                if Task.isCancelled { return }
                cue = .init(Bool.random() ? .blink : .look)
            }
        }
    }

    private func bubbleView(_ bubble: Bubble) -> some View {
        SpeechBubble {
            VStack(alignment: .leading, spacing: 0) {
                Text(bubble.text).fixedSize(horizontal: false, vertical: true)
                if bubble.offersRoulette {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) { bubbleButtons }
                        VStack(alignment: .leading, spacing: 0) { bubbleButtons }
                    }
                    .buttonStyle(LinkButtonStyle())
                }
            }
        }
    }

    @ViewBuilder private var bubbleButtons: some View {
        Button("Choisis pour moi", action: spin).foregroundStyle(Color("Comb"))
        Button("On est plusieurs") {
            bubble = nil
            onConclave()
        }
        .foregroundStyle(Color("Feet"))
        Button(isMuted ? "Reparle" : "Chut !") {
            isMuted.toggle()
            bubble = nil
        }
        .foregroundStyle(Color("Feet"))
        .accessibilityLabel(isMuted ? "Laisser Cocotte reparler" : "Faire taire Cocotte")
    }

    @ViewBuilder private var eggView: some View {
        switch egg {
        case .whole:
            Ellipse().fill(Color("Feather")).stroke(Color("Ink"), lineWidth: 2)
                .frame(width: 26, height: 34)
                .environment(\.colorScheme, .light)
                .transition(.scale)
        case .hatched: Image("badge-egg").resizable().frame(width: 52, height: 52).transition(.scale(scale: 0.6))
        case nil: EmptyView()
        }
    }

    private func tap() {
        guard !isRunning else { return }
        if bubble?.offersRoulette == true { bubble = nil } else { say(CocotteLines.offer, .talk, offersRoulette: true) }
    }

    private func say(_ text: String, _ gesture: CocotteNode.Gesture, offersRoulette: Bool = false) {
        bubble = Bubble(text: text, offersRoulette: offersRoulette)
        cue = .init(gesture)
        AccessibilityNotification.Announcement(text).post()
    }

    private func spin() {
        guard !isRunning else { return }
        guard !model.isTooFar else { return say("D'ici, je ne vois rien. Zoome un peu.", .look) }
        guard let draw = Roulette.draw(from: model.shownHere, at: .now, previous: previous),
              let winner = draw.restaurants.randomElement() else {
            return say("Tout dort par ici. Déplace la carte et redemande-moi.", .grimace)
        }
        previous = winner.id
        Roulette.remember(winner.id)
        bubble = nil
        Task {
            if !reduceMotion { await run(to: winner, past: draw.restaurants) }
            if !draw.areOpen { say("Je ne connais pas ses horaires. Appelle avant d'y aller !", .talk) }
            onPick(winner)
        }
    }

    /// Two hesitations, then the egg on the winner.
    private func run(to winner: Restaurant, past others: [Restaurant]) async {
        isRunning = true
        defer { isRunning = false }
        let decoys = others.filter { $0.id != winner.id }.shuffled().prefix(2)
        for stop in decoys + [winner] {
            guard let point = locate(stop) else { continue }
            await dash(to: CGSize(width: point.x - home.midX, height: point.y - home.midY - Self.size / 2))
            if stop.id != winner.id {
                cue = .init(.look)
                try? await Task.sleep(for: .seconds(0.35))
            }
        }
        cue = .init(.lay)
        eggOffset = CGSize(width: offset.width, height: offset.height + Self.size / 2 - 12)
        try? await Task.sleep(for: .seconds(0.7))
        withAnimation(.spring(duration: 0.3, bounce: 0.5)) { egg = .whole }
        await dash(to: CGSize(width: offset.width + (offset.width > UIScreen.main.bounds.width / 2 - home.midX ? -72 : 72), height: offset.height))
        cue = .init(.cheer)
        withAnimation(.spring(duration: 0.4, bounce: 0.5)) { egg = .hatched }
        try? await Task.sleep(for: .seconds(0.9))
        egg = nil
        offset = .zero  // the sheet is opening over the map
        cue = nil
    }

    private func dash(to target: CGSize) async {
        let distance = hypot(target.width - offset.width, target.height - offset.height)
        let time = min(max(distance / 450, 0.3), 0.8)
        cue = .init(.run(toLeft: target.width < offset.width))
        withAnimation(.easeInOut(duration: time)) { offset = target }
        try? await Task.sleep(for: .seconds(time))
    }
}

extension Notification.Name {
    static let phoneShaken = Notification.Name("phoneShaken")
}

extension UIWindow {
    // SwiftUI has no shake gesture: the window hears it when no field does.
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        if motion == .motionShake { NotificationCenter.default.post(name: .phoneShaken, object: nil) }
    }
}
