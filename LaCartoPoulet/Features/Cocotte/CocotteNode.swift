import SceneKit
import UIKit

/// The mascot in 3D, built from simple shapes: the chicken pin's drawing, in volume.
final class CocotteNode: SCNNode {
    enum Gesture: Equatable {
        case blink, look, hello, talk, grimace, cheer, run(toLeft: Bool), lay

        /// Nil runs until the next gesture.
        var duration: Double? {
            switch self {
            case .blink: 0.25
            case .look: 1.6
            case .hello, .talk, .grimace: 1.8
            case .cheer: 1.4
            case .lay: 0.8
            case .run: nil
            }
        }
    }

    /// How far every moving part is from standing still. Angles in radians, `eyes` from 0 (shut) to 1.
    struct Pose: Equatable {
        var lift = 0.0, squash = 1.0, tilt = 0.0, turn = 0.0, leftWing = 0.0, rightWing = 0.0, beak = 0.0, eyes = 1.0, stride = 0.0
        static let rest = Pose()
    }

    private let body = SCNNode(), jaw = SCNNode(), eyes = SCNNode()
    private let leftWing = SCNNode(), rightWing = SCNNode(), leftLeg = SCNNode(), rightLeg = SCNNode()

    init(isAsleep: Bool = false) {
        super.init()
        addChildNode(body)
        body.addChildNode(Self.torso())
        if isAsleep { addNightcap() } else { addComb() }
        addFace(isAsleep: isAsleep)
        addLimb(leftWing, side: -1)
        addLimb(rightWing, side: 1)
        for x in [-0.33, 0, 0.33] {  // tail
            body.addChildNode(Self.ball(0.26, "Feather", at: SCNVector3(x * 0.6, x == 0 ? 0.24 : 0.1, -1), scale: SCNVector3(0.55, 1.2, 0.8)))
        }
        apply(.rest)
    }

    required init?(coder: NSCoder) { nil }

    // MARK: Moving

    func play(_ gesture: Gesture) {
        removeAllActions()
        let length = gesture.duration ?? 3600
        let act = SCNAction.customAction(duration: length) { node, time in
            (node as? CocotteNode)?.apply(Self.pose(gesture, at: Double(time)))
        }
        runAction(act)
    }

    func rest() {
        removeAllActions()
        apply(.rest)
    }

    /// Every gesture that ends does so standing still.
    static func pose(_ gesture: Gesture, at time: Double) -> Pose {
        var pose = Pose.rest
        let length = gesture.duration ?? .infinity
        guard time < length else { return pose }
        /// 0 at both ends, 1 in between.
        let on = ease(time / 0.25) * ease((length - time) / 0.25)
        let flap = { (speed: Double) in (1 + sin(time * speed)) / 2 }
        func shut(at moment: Double) -> Double { 1 - max(0, 1 - abs(time - moment) / 0.12) * 0.92 }
        switch gesture {
        case .blink: pose.eyes = shut(at: 0.125)
        case .look:
            pose.turn = 0.55 * on * sin(time / length * 2 * .pi)
            pose.eyes = shut(at: 0.8)
        case .hello:
            pose.rightWing = on * (2.0 + 0.35 * sin(time * 16))
            (pose.tilt, pose.turn, pose.beak) = (-0.1 * on, 0.25 * on, 0.2 * on)
        case .talk:
            pose.beak = on * 0.4 * abs(sin(time * 11))
            (pose.leftWing, pose.rightWing) = (on * 0.6 * flap(7), on * 0.6 * flap(9))
            pose.tilt = 0.05 * on * sin(time * 8)
        case .grimace:
            pose.turn = 0.4 * on * sin(time * 14)
            (pose.eyes, pose.squash) = (1 - 0.7 * on, 1 - 0.07 * on)
        case .cheer:
            let hop = abs(sin(time / length * 2 * .pi))
            (pose.lift, pose.squash) = (0.5 * hop, 1 + 0.06 * hop)
            (pose.leftWing, pose.rightWing) = (1.6 * hop, 1.6 * hop)
            pose.beak = 0.35 * hop
        case .run(let toLeft):
            pose.stride = 0.75 * sin(time * 20)
            pose.lift = 0.12 * abs(sin(time * 20))
            pose.turn = toLeft ? -1.05 : 1.05
            (pose.leftWing, pose.rightWing) = (0.5 * flap(20), 0.5 * flap(20))
        case .lay:
            pose.squash = 1 - 0.18 * on * flap(16)
            (pose.leftWing, pose.rightWing) = (on * 1.1, on * 1.1)
            pose.eyes = 1 - 0.8 * on
        }
        return pose
    }

    private static func ease(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }

    private func apply(_ pose: Pose) {
        position.y = Float(pose.lift)
        eulerAngles.y = Float(pose.turn)
        body.eulerAngles.z = Float(pose.tilt)
        let wide = Float(1 / pose.squash.squareRoot())
        body.scale = SCNVector3(wide, Float(pose.squash), wide)
        leftWing.eulerAngles.z = -Float(0.22 + pose.leftWing)
        rightWing.eulerAngles.z = Float(0.22 + pose.rightWing)
        jaw.eulerAngles.x = Float(pose.beak)
        eyes.scale.y = Float(pose.eyes)
        leftLeg.eulerAngles.x = Float(pose.stride)
        rightLeg.eulerAngles.x = -Float(pose.stride)
    }

    // MARK: Building

    private func addComb() {
        body.addChildNode(Self.ball(0.25, "Comb", at: SCNVector3(0, 1, 0.3)))
        body.addChildNode(Self.ball(0.30, "Comb", at: SCNVector3(0, 1.14, 0)))
        body.addChildNode(Self.ball(0.24, "Comb", at: SCNVector3(0, 1, -0.3)))
    }

    private func addNightcap() {
        let cap = SCNNode()
        cap.position = SCNVector3(0.04, 0.8, 0)
        cap.eulerAngles.z = -0.22
        let cone = Self.solid(SCNCone(topRadius: 0.05, bottomRadius: 0.62, height: 0.95), "Feet")
        cone.position.y = 0.42
        cap.addChildNode(cone)
        cap.addChildNode(Self.solid(SCNTorus(ringRadius: 0.6, pipeRadius: 0.11), "Feather"))
        cap.addChildNode(Self.ball(0.15, "Feather", at: SCNVector3(0, 0.95, 0)))
        body.addChildNode(cap)
    }

    private func addFace(isAsleep: Bool) {
        let beak = SCNNode()
        beak.position = SCNVector3(0, 0.2, 0.93)
        beak.addChildNode(Self.beakHalf(height: 0.42))
        jaw.addChildNode(Self.beakHalf(height: 0.32))
        jaw.position.y = -0.03
        beak.addChildNode(jaw)
        body.addChildNode(beak)
        body.addChildNode(Self.ball(0.13, "Comb", at: SCNVector3(0, -0.13, 0.99), scale: SCNVector3(0.85, 1.35, 0.7)))
        eyes.position.y = 0.42  // so that shutting them squeezes around their middle
        body.addChildNode(eyes)
        for side in [-1.0, 1.0] {
            let x = side * 0.37
            if isAsleep {
                for step in 0...14 {  // a smile-shaped line of dots on the skin
                    let u = Double(step) / 7 - 1
                    let (dotX, dotY) = (x + u * 0.13, 0.36 + u * u * 0.075)
                    let z = (1 - dotX * dotX - dotY * dotY).squareRoot() + 0.02
                    eyes.addChildNode(Self.ball(0.035, "Ink", at: SCNVector3(dotX, dotY - 0.42, z), outlined: false))
                }
            } else {
                eyes.addChildNode(Self.ball(0.135, "Ink", at: SCNVector3(x, 0, 0.8), scale: SCNVector3(0.9, 1.15, 0.6), outlined: false))
                eyes.addChildNode(Self.ball(0.045, "Feather", at: SCNVector3(x + 0.045, 0.07, 0.885), outlined: false))
            }
        }
    }

    /// One wing and the leg under it.
    private func addLimb(_ wing: SCNNode, side: Double) {
        wing.position = SCNVector3(side * 0.93, 0.12, 0)
        wing.addChildNode(Self.ball(0.42, "Feather", at: SCNVector3(side * 0.06, -0.36, 0), scale: SCNVector3(0.36, 1.08, 0.78)))
        body.addChildNode(wing)

        let leg = side < 0 ? leftLeg : rightLeg
        leg.position = SCNVector3(side * 0.27, -1.05, 0)
        let shin = Self.solid(SCNCapsule(capRadius: 0.07, height: 0.55), "Feet", outlined: false)
        shin.position.y = -0.25
        leg.addChildNode(shin)
        for angle in [-0.55, 0, 0.55] {
            let toe = Self.solid(SCNCapsule(capRadius: 0.06, height: 0.36), "Feet", outlined: false)
            toe.eulerAngles.x = .pi / 2
            toe.position.z = 0.13
            let spread = SCNNode()
            spread.position.y = -0.5
            spread.eulerAngles.y = Float(angle)
            spread.addChildNode(toe)
            leg.addChildNode(spread)
        }
        addChildNode(leg)
    }

    private static func beakHalf(height: CGFloat) -> SCNNode {
        let half = solid(SCNCone(topRadius: 0.015, bottomRadius: 0.19, height: height), "Yolk")
        half.eulerAngles.x = .pi / 2
        half.scale = SCNVector3(1.05, 1, 0.62)
        half.position.z = Float(height / 2)
        return half
    }

    private static func ball(_ radius: CGFloat, _ color: String, at position: SCNVector3,
                             scale: SCNVector3 = SCNVector3(1, 1, 1), outlined: Bool = true) -> SCNNode {
        let sphere = SCNSphere(radius: radius)
        sphere.segmentCount = 24
        let node = solid(sphere, color, outlined: outlined)
        (node.position, node.scale) = (position, scale)
        return node
    }

    /// Round on top, narrowing to a soft point like the map pin: a profile turned around the vertical axis.
    private static func torso() -> SCNNode {
        let (rings, sides) = (32, 40)
        let profile: [(radius: Double, y: Double)] = (0...rings).map { ring in
            let angle = Double(ring) / Double(rings) * .pi
            let (radius, y) = (sin(angle), -cos(angle))
            return y < 0 ? (radius * (1 - 0.3 * pow(-y, 1.2)), y * 1.28) : (radius, y)
        }
        var vertices: [SCNVector3] = [], normals: [SCNVector3] = [], triangles: [Int32] = []
        for ring in 0...rings {
            let (before, after) = (profile[max(ring - 1, 0)], profile[min(ring + 1, rings)])
            let (dr, dy) = (after.radius - before.radius, after.y - before.y)
            let length = (dr * dr + dy * dy).squareRoot()
            for side in 0...sides {
                let turn = Double(side) / Double(sides) * 2 * .pi
                vertices.append(SCNVector3(profile[ring].radius * cos(turn), profile[ring].y, profile[ring].radius * sin(turn)))
                normals.append(SCNVector3(dy / length * cos(turn), -dr / length, dy / length * sin(turn)))
                if ring < rings, side < sides {
                    let a = Int32(ring * (sides + 1) + side), b = a + Int32(sides + 1)
                    triangles += [a, b, a + 1, a + 1, b, b + 1]
                }
            }
        }
        return solid(SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals)],
                                 elements: [SCNGeometryElement(indices: triangles, primitiveType: .triangles)]), "Feather")
    }

    /// The shape in one of the app's light colours (the chickens keep them in dark mode), with the logo's navy outline.
    private static func solid(_ shape: SCNGeometry, _ color: String, outlined: Bool = true) -> SCNNode {
        let paint = SCNMaterial()
        paint.lightingModel = .physicallyBased
        paint.diffuse.contents = light(color)
        paint.roughness.contents = 0.55
        shape.materials = [paint]
        let node = SCNNode(geometry: shape)
        guard outlined, let shell = shape.copy() as? SCNGeometry else { return node }
        // The same shape, swollen and seen from inside: only its rim shows around the first one.
        let line = SCNMaterial()
        line.lightingModel = .constant
        line.diffuse.contents = light("Ink")
        line.cullMode = .front
        line.shaderModifiers = [.geometry: "_geometry.position.xyz += _geometry.normal * 0.045;"]
        shell.materials = [line]
        node.addChildNode(SCNNode(geometry: shell))
        return node
    }

    private static func light(_ name: String) -> UIColor {
        UIColor(named: name)!.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
    }
}
