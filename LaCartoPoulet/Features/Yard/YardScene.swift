import SceneKit
import SwiftUI

/// My birds walking around Cocotte, on a round of straw. Still with Reduce Motion.
struct YardScene: UIViewRepresentable {
    let birds: [Bird]
    let onTap: (Bird) -> Void
    private static let radius = 2.8

    final class Coordinator: NSObject {
        var scene: YardScene?
        var drawn: [Bird]?

        @objc func tap(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view as? SCNView else { return }
            for hit in view.hitTest(recognizer.location(in: view)) {
                var node: SCNNode? = hit.node
                while let current = node, !(current is BirdNode) { node = current.parent }
                guard let found = node as? BirdNode, let bird = drawn?.first(where: { $0.id == found.id }) else { continue }
                if !UIAccessibility.isReduceMotionEnabled { found.hop() }
                scene?.onTap(bird)
                return
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 30
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap)))
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.scene = self
        guard context.coordinator.drawn != birds else { return }
        context.coordinator.drawn = birds
        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        let straw = CocotteNode.solid(SCNCylinder(radius: Self.radius + 0.7, height: 0.2), "Bone")
        straw.position.y = -0.2
        let cocotte = CocotteNode()
        // Lifted by her parent: she sets her own height when she moves.
        let perch = SCNNode()
        perch.scale = SCNVector3(0.75, 0.75, 0.75)
        perch.position = SCNVector3(0, 1.1, -1.2)
        perch.addChildNode(cocotte)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 28
        camera.position = SCNVector3(0, 6, 11)
        camera.look(at: SCNVector3(0, 0.5, 0))
        (CocotteView.lights() + [straw, perch, camera]).forEach(scene.rootNode.addChildNode)
        for (index, bird) in birds.enumerated() {
            let node = BirdNode(bird)
            scene.rootNode.addChildNode(node)
            let angle = (Double(index) + 0.5) / Double(birds.count) * 2 * .pi
            if context.environment.accessibilityReduceMotion {
                node.position = SCNVector3(2.4 * sin(angle), 0, 2.4 * cos(angle))
            } else { node.wander(around: Self.radius, from: angle) }
        }
        view.scene = scene
    }
}
