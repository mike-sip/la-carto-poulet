import SceneKit
import SwiftUI

/// Cocotte standing on a clear background. She moves when `cue` changes, and draws nothing between two gestures.
struct CocotteView: UIViewRepresentable {
    struct Cue: Equatable {
        let gesture: CocotteNode.Gesture
        /// Tells two identical gestures in a row apart.
        private let id = UUID()
        init(_ gesture: CocotteNode.Gesture) { self.gesture = gesture }
    }

    var cue: Cue?
    var isAsleep = false

    final class Coordinator {
        var cocotte: CocotteNode?
        var played: Cue?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 30
        let cocotte = CocotteNode(isAsleep: isAsleep)
        view.scene = Self.scene(with: cocotte)
        context.coordinator.cocotte = cocotte
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        guard cue != context.coordinator.played else { return }
        context.coordinator.played = cue
        if let cue, !context.environment.accessibilityReduceMotion {
            context.coordinator.cocotte?.play(cue.gesture)
        } else {
            context.coordinator.cocotte?.rest()
        }
    }

    private static func scene(with cocotte: CocotteNode) -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        scene.rootNode.addChildNode(cocotte)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = 2.05  // room for the nightcap, a jump and raised wings
        camera.position = SCNVector3(0, 0.25, 10)
        (lights() + [camera]).forEach(scene.rootNode.addChildNode)
        return scene
    }

    /// Her own sun and sky, the same on the map and on the table.
    static func lights() -> [SCNNode] {
        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 750
        sun.eulerAngles = SCNVector3(-0.8, -0.5, 0)
        let sky = SCNNode()
        sky.light = SCNLight()
        sky.light?.type = .ambient
        sky.light?.intensity = 620
        return [sun, sky]
    }
}

/// Cocotte and what she says, inside a screen. Hidden once she has been silenced.
struct CocotteSays: View {
    let text: String
    var gesture = CocotteNode.Gesture.talk
    var isAsleep = false
    @State private var cue: CocotteView.Cue?
    @AppStorage(CocotteLines.mutedKey) private var isMuted = false

    var body: some View {
        if !isMuted {
            HStack(alignment: .bottom, spacing: 8) {
                CocotteView(cue: cue, isAsleep: isAsleep)
                    .frame(width: 72, height: 72)
                    .background(Color("Yolk"), in: Circle())
                    .accessibilityHidden(true)
                SpeechBubble { Text(text) }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Cocotte dit : \(text)")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .task(id: text) {
                guard !isAsleep else { return }
                try? await Task.sleep(for: .seconds(0.5))  // the rating form may still be sliding away
                if !Task.isCancelled { cue = .init(gesture) }
            }
        }
    }
}

/// A rounded bubble whose tail points left, at Cocotte.
struct SpeechBubble<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color("Ink"))
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background {
                BubbleShape().fill(Color("Feather"))
                BubbleShape().stroke(Color("Ink"), lineWidth: 2)
            }
            .padding(.leading, 8)
    }
}

private struct BubbleShape: Shape {
    func path(in rect: CGRect) -> Path {
        var tail = Path()
        let y = rect.maxY - min(rect.height / 2, 24)
        tail.move(to: CGPoint(x: rect.minX + 1, y: y - 8))
        tail.addLine(to: CGPoint(x: rect.minX - 9, y: y + 2))
        tail.addLine(to: CGPoint(x: rect.minX + 1, y: y + 8))
        tail.closeSubpath()
        return Path(roundedRect: rect, cornerRadius: 16).union(tail)
    }
}

#Preview("Light") {
    VStack {
        CocotteSays(text: "Encore 3 restos et tu as ton badge « 10 poulets ».")
        CocotteSays(text: "Chut, ça dort ici. Reviens à 18h30.", isAsleep: true)
    }
    .padding()
}
#Preview("Dark") { CocotteSays(text: "Croustillant !", gesture: .cheer).padding().preferredColorScheme(.dark) }
#Preview("AX5") { CocotteSays(text: "Croustillant !").padding().environment(\.dynamicTypeSize, .accessibility5) }
