import ARKit
import SwiftUI

/// Cocotte in augmented reality, next to the plate. The photo stays on the phone unless it is shared.
struct TableCocotte: View {
    @State private var stage = Stage()
    @State private var photo: UIImage?
    /// Nil until the user has answered; the camera starts only on a yes.
    @State private var isAllowed: Bool?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    static var isSupported: Bool { ARWorldTrackingConfiguration.isSupported }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                if isAllowed == false {
                    VStack(spacing: 16) {
                        Text("Cocotte a besoin de l'appareil photo pour venir à ta table.").multilineTextAlignment(.center)
                        Button("Ouvrir Réglages") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                    .foregroundStyle(Color("Ink"))
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color("Feather"))
                } else if isAllowed == true {
                    StageView(stage: stage).ignoresSafeArea()
                    controls
                }
            }
            .navigationTitle("Cocotte à table")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
        .task { isAllowed = await AVCaptureDevice.requestAccess(for: .video) }
        .sheet(isPresented: Binding { photo != nil } set: { if !$0 { photo = nil } }) {
            if let photo {
                let image = Image(uiImage: photo)
                VStack(spacing: 16) {
                    image.resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 16)).accessibilityLabel("Ta photo avec Cocotte")
                    ShareLink(item: image, preview: SharePreview("Cocotte à table", image: image)) { Text("Partager") }
                        .buttonStyle(PrimaryButtonStyle())
                }
                .padding(16)
                .background(Color("Feather"))
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            Text(stage.isPlaced ? "Touche la table pour déplacer Cocotte." : "Vise la table, bouge un peu, puis touche-la.")
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
            if stage.isPlaced {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { moods }
                    VStack(spacing: 0) { moods }
                }
                .foregroundStyle(Color("Feet"))
                .buttonStyle(LinkButtonStyle())
                Button("Prendre la photo") { photo = stage.view.snapshot() }.buttonStyle(PrimaryButtonStyle())
            } else {
                // For those who can't aim: she lands in the middle of the picture.
                Button("Poser Cocotte au centre") { stage.place(at: CGPoint(x: stage.view.bounds.midX, y: stage.view.bounds.midY)) }
                    .foregroundStyle(Color("Feet"))
                    .buttonStyle(LinkButtonStyle())
            }
        }
        .foregroundStyle(Color("Ink"))
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Color("Feather"), in: RoundedRectangle(cornerRadius: 16))
        .padding(8)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)  // bigger hides the table
    }

    @ViewBuilder private var moods: some View {
        Button("Cocorico") { stage.cocotte.play(.cheer) }
        Button("Bof") { stage.cocotte.play(.grimace) }
        Button("Coucou") { stage.cocotte.play(.hello) }
    }

    @Observable @MainActor final class Stage: NSObject {
        let view = ARSCNView()
        let cocotte = CocotteNode()
        /// Holds her on the table: her gestures move her own node, which would send her back to the phone's height.
        private let stand = SCNNode()
        private(set) var isPlaced = false

        override init() {
            super.init()
            // Lit by the room as the camera measures it, her white feathers turn grey: she brings her own lights.
            view.automaticallyUpdatesLighting = false
            CocotteView.lights().forEach(stand.addChildNode)
            // Her body is about 3 units tall: 15 cm on the table.
            stand.scale = SCNVector3(0.05, 0.05, 0.05)
            stand.addChildNode(cocotte)
            view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap)))
        }

        func start() {
            let configuration = ARWorldTrackingConfiguration()
            configuration.planeDetection = .horizontal
            view.session.run(configuration)
        }

        @objc private func tap(_ recognizer: UITapGestureRecognizer) { place(at: recognizer.location(in: view)) }

        func place(at point: CGPoint) {
            guard let query = view.raycastQuery(from: point, allowing: .estimatedPlane, alignment: .horizontal),
                  let hit = view.session.raycast(query).first else { return }
            let spot = hit.worldTransform.columns.3
            // Her feet, not her middle, touch the table: the toes are 1.61 under it.
            let feet = Float(-1.61) * stand.scale.y
            stand.position = SCNVector3(spot.x, spot.y - feet, spot.z)
            if let eye = view.pointOfView?.position { stand.eulerAngles.y = atan2(eye.x - spot.x, eye.z - spot.z) }
            if stand.parent == nil { view.scene.rootNode.addChildNode(stand) }
            isPlaced = true
            cocotte.play(.hello)
        }
    }

    private struct StageView: UIViewRepresentable {
        let stage: Stage
        func makeUIView(context: Context) -> ARSCNView {
            stage.start()
            return stage.view
        }
        func updateUIView(_ view: ARSCNView, context: Context) {}
        static func dismantleUIView(_ view: ARSCNView, coordinator: ()) { view.session.pause() }
    }
}
