import SceneKit

/// One chick of the yard, grown by the places I rated since it came.
struct Bird: Identifiable, Equatable {
    enum Stage: String { case chick = "Poussin", pullet = "Poulette", hen = "Poule" }

    let id: Int
    let chick: Hatchery.Chick
    let meals: Int
    /// The style of its first meal; nil while it has eaten nothing.
    let plumage: ChickenStyle?

    var stage: Stage { meals < 3 ? .chick : meals < 8 ? .pullet : .hen }

    /// "Poulette de nuit, plumage frit, 4 repas"
    var description: String {
        let name = chick.name.replacingOccurrences(of: "Poussin", with: stage.rawValue)
        guard let plumage else { return "\(name), à jeun. Note un resto pour la nourrir." }
        return "\(name), plumage \(plumage.rawValue.lowercased()), \(meals) repas"
    }

    /// Bird n eats every place rated from the nth on: more ratings only ever make the flock grow.
    static func flock(_ chicks: [Hatchery.Chick], tastings: [Tasting]) -> [Bird] {
        let meals = tastings.sorted { ($0.date ?? .distantPast, $0.id) < ($1.date ?? .distantPast, $1.id) }
        return chicks.enumerated().map { index, chick in
            Bird(id: index, chick: chick, meals: max(meals.count - index, 0), plumage: index < meals.count ? meals[index].style : nil)
        }
    }
}

extension ChickenStyle {
    /// The asset with this style's feathers.
    var plume: String {
        switch self {
        case .classic: "Yolk"
        case .fried: "PlumeFried"
        case .roasted: "PlumeRoasted"
        case .portuguese: "PlumePortuguese"
        case .korean: "PlumeKorean"
        case .african: "PlumeAfrican"
        case .indian: "PlumeIndian"
        case .peruvian: "PlumePeruvian"
        }
    }
}

/// A small round bird, drawn like Cocotte.
final class BirdNode: SCNNode {
    let id: Int
    private let body = SCNNode()

    init(_ bird: Bird) {
        id = bird.id
        super.init()
        addChildNode(body)
        let feathers = bird.plumage?.plume ?? "Yolk"
        func add(_ radius: CGFloat, _ color: String, _ x: Double, _ y: Double, _ z: Double, outlined: Bool = true) {
            body.addChildNode(CocotteNode.ball(radius, color, at: SCNVector3(x, y, z), outlined: outlined))
        }
        add(0.5, feathers, 0, 0.6, 0)
        add(0.36, feathers, 0, 1.15, 0.22)
        for side in [-1.0, 1.0] {
            add(0.06, "Ink", side * 0.16, 1.22, 0.53, outlined: false)
            add(0.2, feathers, side * 0.46, 0.62, 0)
            let leg = CocotteNode.solid(SCNCapsule(capRadius: 0.05, height: 0.3), "Feet", outlined: false)
            leg.position = SCNVector3(side * 0.18, 0.08, 0.05)
            body.addChildNode(leg)
        }
        let beak = CocotteNode.solid(SCNCone(topRadius: 0.01, bottomRadius: 0.1, height: 0.2), "Crispy", outlined: false)
        beak.eulerAngles.x = .pi / 2
        beak.position = SCNVector3(0, 1.12, 0.64)
        body.addChildNode(beak)
        if bird.stage != .chick {
            for z in [0.1, 0.3] { add(0.11, "Comb", 0, 1.5, z) }
            add(0.24, feathers, 0, 0.85, -0.5)
        }
        let size: Float = switch bird.stage { case .chick: 0.75; case .pullet: 1; case .hen: 1.25 }
        scale = SCNVector3(size, size, size)
    }

    required init?(coder: NSCoder) { nil }

    func hop() {
        let up = SCNAction.moveBy(x: 0, y: 0.5, z: 0, duration: 0.15)
        up.timingMode = .easeOut
        body.runAction(.repeat(.sequence([up, up.reversed()]), count: 2), forKey: "hop")
    }

    /// Strolls from place to place, forever, on a loop drawn once. Starts at its own angle, so birds don't pile up.
    func wander(around radius: Double, from start: Double) {
        func spot(_ angle: Double = .random(in: 0...(2 * .pi))) -> SCNVector3 {
            let far = Double.random(in: radius * 0.6...radius)
            return SCNVector3(far * sin(angle), 0, far * cos(angle))
        }
        let first = spot(start), path = (0..<5).map { _ in spot() } + [first]
        position = first
        var from = first, steps: [SCNAction] = []
        for to in path {
            let (dx, dz) = (to.x - from.x, to.z - from.z)
            let turn = SCNAction.rotateTo(x: 0, y: CGFloat(atan2(dx, dz)), z: 0, duration: 0.3, usesShortestUnitArc: true)
            steps += [.wait(duration: 1.5, withRange: 2), turn, .move(to: to, duration: Double(hypot(dx, dz)) / 0.9 + 0.1)]
            from = to
        }
        runAction(.repeatForever(.sequence(steps)))
    }
}
