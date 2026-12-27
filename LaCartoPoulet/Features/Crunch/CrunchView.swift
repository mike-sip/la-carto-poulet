import CoreTransferable
import SwiftUI

/// "Le Croustimètre": bite near the phone, get a score.
struct CrunchView: View {
    /// Adds the score to the rating being written. Nil outside the rating form.
    var onUse: ((Crunch) -> Void)?
    @State private var meter = CrunchMeter()
    @State private var attempt: Task<Void, Never>?
    @State private var started = Date.now
    @AppStorage("bestCrunch") private var best = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                switch meter.state {
                case .idle:
                    CocotteSays(text: "Approche ton poulet du téléphone et croque. Je t'écoute 5 secondes.")
                    if best > 0 { Text("Ton record : \(best)/100").font(.headline) }
                    listenButton("Croquer")
                    Text("Le son est analysé sur ton iPhone, puis oublié.").font(.footnote).foregroundStyle(Color("InkSoft"))
                case .listening:
                    CocotteSays(text: "Croque ! Encore ! Encore !", gesture: .cheer)
                    ProgressView(timerInterval: started...started.addingTimeInterval(CrunchMeter.seconds), countsDown: false) {
                        Text("J'écoute…")
                    } currentValueLabel: { EmptyView() }
                    .tint(Color("Comb"))
                case .done(let crunch): result(crunch)
                case .denied:
                    Text("Le Croustimètre a besoin du micro. Autorise-le dans Réglages, puis reviens.")
                    Button("Ouvrir Réglages") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                        .buttonStyle(PrimaryButtonStyle())
                case .failed:
                    Text("Le micro n'a pas répondu. Raccroche si tu es en appel, puis réessaie.")
                    listenButton("Réessayer")
                }
            }
            .foregroundStyle(Color("Ink"))
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color("Feather"))
        .navigationTitle("Croustimètre")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { attempt?.cancel() }  // the microphone never outlives the screen
        .onChange(of: meter.state) { _, state in
            if state == .listening { started = .now }
            if case .done(let crunch) = state {
                best = max(best, crunch.score)
                AccessibilityNotification.Announcement("\(crunch.score) sur 100, \(crunch.word)").post()
            }
        }
    }

    @ViewBuilder private func result(_ crunch: Crunch) -> some View {
        VStack(spacing: 4) {
            Text("\(crunch.score)").font(.display(72, relativeTo: .largeTitle)).dynamicTypeSize(...DynamicTypeSize.accessibility2)
            Text(crunch.word).font(.display(28, relativeTo: .title)).foregroundStyle(Color("Crispy"))
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel("\(crunch.score) sur 100, \(crunch.word)")
        CocotteSays(text: crunch.line, gesture: crunch.gesture)
        if let onUse { Button("Ajouter à mon avis") { onUse(crunch) }.buttonStyle(PrimaryButtonStyle()) }
        ShareLink(item: CrunchCard(crunch: crunch), preview: SharePreview("Mon croustillant : \(crunch.score)/100", image: Image("drumstick"))) {
            Text("Partager mon score")
        }
        .foregroundStyle(Color("Feet"))
        .buttonStyle(LinkButtonStyle(isOutlined: true))
        Button("Croquer encore", action: listen).foregroundStyle(Color("Feet")).buttonStyle(LinkButtonStyle())
    }

    private func listenButton(_ title: String) -> some View { Button(title, action: listen).buttonStyle(PrimaryButtonStyle()) }

    private func listen() { attempt = Task { await meter.listen() } }
}

struct CrunchCard: Transferable {
    let crunch: Crunch

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { card in try await CrunchCardView(crunch: card.crunch).png() }
            .suggestedFileName("croustimetre.png")
    }
}

/// 360 pt square, fixed sizes: it is a picture, not a screen.
struct CrunchCardView: View {
    let crunch: Crunch

    var body: some View {
        VStack(spacing: 8) {
            Text("Croustimètre").font(.display(28, relativeTo: .title))
            Spacer(minLength: 0)
            Text("\(crunch.score)/100").font(.display(72, relativeTo: .largeTitle)).foregroundStyle(Color("Comb"))
            Text(crunch.word).font(.display(34, relativeTo: .title))
            Spacer(minLength: 0)
            Text("Fais mieux avec La Carto'Poulet").font(.headline)
        }
        .foregroundStyle(Color("Ink"))
        .padding(24)
        .frame(width: 360, height: 360)
        .background(Color("Yolk"))
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }
}

extension View {
    /// This view as a picture to share, three pixels per point.
    @MainActor func png() throws -> Data {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 3
        guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}
