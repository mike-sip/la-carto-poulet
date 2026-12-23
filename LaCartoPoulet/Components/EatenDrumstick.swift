import SwiftUI

/// One big drumstick, eaten a little more with each star: whole at 0, only the bone left at 5.
struct EatenDrumstick: View {
    let stars: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Where the bitten edge stands along the drumstick, from the far end (90) to the handle (-160).
    private var front: Double { [100, 58, 34, 8, -22, -160][min(max(stars, 0), 5)] }

    var body: some View {
        ZStack {
            Bone().stroke(Color("Ink"), style: StrokeStyle(lineWidth: 9, lineJoin: .round))
            Bone().fill(Color("Bone")).environment(\.colorScheme, .light)  // cream in dark mode too
            meat(Color("Flesh")).mask { Uneaten(front: front + 10) }
            meat(Color("Crispy")).mask { Uneaten(front: front) }
        }
        .aspectRatio(1, contentMode: .fit)
        .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.3), value: stars)
        .accessibilityHidden(true)
    }

    private func meat(_ color: Color) -> some View {
        Meat().fill(color).overlay { Meat().stroke(Color("Ink"), lineWidth: 4) }
    }
}

// The shapes are drawn on a 200 × 200 board; `along` lays x on the drumstick's axis, from the middle of the meat.
private func board(_ rect: CGRect) -> CGAffineTransform {
    CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: rect.width / 200, y: rect.height / 200)
}
private func along(_ rect: CGRect) -> CGAffineTransform {
    board(rect).translatedBy(x: 108, y: 88).rotated(by: -.pi / 4)
}

private struct Meat: Shape {
    func path(in rect: CGRect) -> Path {
        Path(ellipseIn: CGRect(x: -74, y: -60, width: 148, height: 120)).applying(along(rect))
    }
}

private struct Bone: Shape {
    func path(in rect: CGRect) -> Path {
        var bone = Path(CGRect(x: -100, y: -10, width: 158, height: 20))
        for (x, y) in [(-102.0, -14.0), (-102, 14), (58, -14), (58, 14)] {
            bone = bone.union(Path(ellipseIn: CGRect(x: x - 16, y: y - 16, width: 32, height: 32)))
        }
        return bone.applying(along(rect))
    }
}

/// What is left on the handle's side of a scalloped, tooth-marked edge.
private struct Uneaten: Shape {
    var front: Double
    var animatableData: Double {
        get { front }
        set { front = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var left = Path(CGRect(x: -200, y: -100, width: 200 + front, height: 200))
        for y in [-72.0, -24, 24, 72] {
            left = left.subtracting(Path(ellipseIn: CGRect(x: front + 14 - 28, y: y - 28, width: 56, height: 56)))
        }
        return left.applying(along(rect))
    }
}

#Preview {
    HStack { ForEach(0...5, id: \.self) { EatenDrumstick(stars: $0) } }.padding()
}
