import ImageIO
import Observation
import PhotosUI
import SwiftUI

/// "Alors, ce poulet ?": my drumsticks and comment for one restaurant, prefilled when I already rated it.
@Observable @MainActor final class RatingFormModel {
    static let words = ["Sec comme un vieux pneu", "Bof", "Bon poulet", "Croustillant", "Cocorico"]
    static let maxComment = 1000
    /// Longest side of an uploaded photo, in pixels. The bucket refuses files over 500 KB.
    nonisolated static let maxPhotoSide = 1600
    nonisolated static let maxPhotoBytes = 500_000

    var stars = 0
    var comment = ""
    /// A photo picked in this form, compressed, not uploaded yet.
    private(set) var newPhoto: Data?
    /// The photo already on the server, kept until I remove or replace it.
    private(set) var photoPath: String?
    private(set) var existing: MyRating?
    private(set) var isLoaded = false
    /// Started signed out: my previous rating here, if any, only shows up after the sign-in.
    private(set) var isDraft = false
    /// The draft was not compared with my previous rating yet: publishing now could try to add a second one.
    private(set) var isUnchecked = false
    private(set) var isWorking = false
    private(set) var isPreparingPhoto = false
    private(set) var error: String?

    private let restaurantID: Int
    private let repository: RatingRepository

    /// `stars` is the drumstick tapped on the restaurant sheet; it wins over my previous rating.
    init(restaurantID: Int, repository: RatingRepository, stars: Int = 0) {
        self.stars = stars
        self.restaurantID = restaurantID
        self.repository = repository
    }

    /// "Croustillant" for 4, nil before the first tap.
    var word: String? { (1...5).contains(stars) ? Self.words[stars - 1] : nil }
    var canPublish: Bool {
        isLoaded && word != nil && comment.count <= Self.maxComment && !isWorking && !isPreparingPhoto
    }
    var hasPhoto: Bool { newPhoto != nil || photoPath != nil }
    var photoURL: URL? { photoPath.flatMap(repository.photoURL) }

    /// Called again after a sign-in from the form: what I typed wins over my previous rating.
    func load(signedIn: Bool = true) async {
        guard signedIn else {
            isDraft = true
            isUnchecked = true
            isLoaded = true
            return
        }
        isLoaded = false
        await run {
            existing = try await repository.myRating(for: restaurantID)
            if let existing {
                if stars == 0 { stars = existing.stars }
                if comment.isEmpty { comment = existing.comment ?? "" }
                photoPath = existing.photoPath
            }
            isUnchecked = false
            isLoaded = true
        }
    }

    /// True once saved; on failure the form keeps what I typed and shows the error.
    func publish() async -> Bool {
        guard canPublish, !isUnchecked else { return false }
        let text = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        return await run {
            var path = photoPath
            if let newPhoto {
                path = try await repository.uploadPhoto(newPhoto)
            }
            do {
                try await repository.save(id: existing?.id, restaurantID: restaurantID, stars: stars,
                                          comment: text.isEmpty ? nil : text, photoPath: path)
            } catch {
                if newPhoto != nil, let path { try? await repository.deletePhoto(path: path) }
                throw error
            }
            // Best effort: a leftover file stays in my folder and goes with my account.
            if let old = existing?.photoPath, old != path { try? await repository.deletePhoto(path: old) }
        }
    }

    func delete() async -> Bool {
        guard let id = existing?.id else { return false }
        return await run {
            // Through the Storage API first, so the file itself is freed; the database trigger only drops its row.
            if let path = existing?.photoPath { try? await repository.deletePhoto(path: path) }
            try await repository.delete(id: id)
        }
    }

    /// Compresses a picked image; `load` returns its original bytes (HEIC, PNG, JPEG…).
    func attachPhoto(_ load: () async throws -> Data?) async {
        isPreparingPhoto = true
        error = nil
        defer { isPreparingPhoto = false }
        let original = try? await load()
        guard let original, let jpeg = await Task.detached(operation: { Self.compressed(original) }).value else {
            error = "Impossible d'utiliser cette photo. Choisis-en une autre."
            return
        }
        newPhoto = jpeg
    }

    func removePhoto() {
        newPhoto = nil
        photoPath = nil
    }

    /// At most 1600 px on the longest side, JPEG under 500 KB, upright, without metadata (no GPS position).
    nonisolated static func compressed(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: maxPhotoSide,
              ] as CFDictionary) else { return nil }
        let photo = UIImage(cgImage: image)
        return [0.7, 0.5, 0.3].lazy.compactMap { photo.jpegData(compressionQuality: $0) }
            .first { $0.count <= maxPhotoBytes }
    }

    @discardableResult private func run(_ work: () async throws -> Void) async -> Bool {
        isWorking = true
        error = nil
        defer { isWorking = false }
        do {
            try await work()
            return true
        } catch is URLError {
            error = "Pas de connexion. Ton avis est gardé, réessaie quand tu as du réseau."
        } catch {
            self.error = "Ça n'a pas marché. Réessaie."
        }
        return false
    }
}

struct RatingForm: View {
    let restaurant: Restaurant
    @State var model: RatingFormModel
    /// Called after a publish, with my drumsticks, or after a delete, with nil.
    var onSaved: (Int?) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @State private var confirmsDelete = false
    /// Taps on the drumsticks: each one is felt.
    @State private var bites = 0
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var measures = false
    @State private var signsIn = false
    @Environment(AccountViewModel.self) private var account

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Alors, ce poulet ?")
                        .font(.display(28, relativeTo: .title))
                        .accessibilityAddTraits(.isHeader)
                    if model.existing?.hidden == true {
                        Label("Ton avis a été masqué après des signalements. Modifie-le ou supprime-le.",
                              systemImage: "eye.slash")
                            .font(.subheadline)
                    }
                    if model.isDraft && model.existing != nil {
                        Label("Tu as déjà un avis ici. Publier le remplace par celui-ci.", systemImage: "info.circle")
                            .font(.subheadline)
                    }
                    picker
                    VStack(alignment: .trailing, spacing: 4) {
                        TextField("Ton commentaire (facultatif)", text: $model.comment, prompt: .hint("Ton commentaire (facultatif)"), axis: .vertical)
                            .lineLimit(4...10)
                            .padding(.vertical, 12)
                            .modifier(FieldStyle())
                        let tooLong = model.comment.count > RatingFormModel.maxComment
                        Text("\(model.comment.count)/\(RatingFormModel.maxComment)")
                            .font(.footnote)
                            .foregroundStyle(tooLong ? Color("Comb") : Color("InkSoft"))
                            .accessibilityLabel(tooLong ? "Commentaire trop long, 1000 caractères maximum"
                                                        : "\(model.comment.count) caractères sur 1000")
                    }
                    Button("Mesurer le croustillant", systemImage: "waveform") { measures = true }
                        .foregroundStyle(Color("Feet"))
                        .buttonStyle(LinkButtonStyle())
                    photoSection
                    Button("Publier") {
                        if !account.isSignedIn { signsIn = true }
                        // The sign-in may end after its sheet was closed.
                        else { Task { await model.isUnchecked ? publishDraft() : finish(publishing: true) } }
                    }
                        .buttonStyle(PrimaryButtonStyle(isWorking: model.isWorking))
                        .disabled(!model.canPublish)
                    if let error = model.error {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(Color("Comb"))
                        if !model.isLoaded {
                            Button("Réessayer") { Task { await model.load(signedIn: account.isSignedIn) } }.foregroundStyle(Color("Feet")).buttonStyle(LinkButtonStyle())
                        }
                    }
                    if model.existing != nil {
                        Button(role: .destructive) { confirmsDelete = true } label: {
                            Text("Supprimer mon avis").multilineTextAlignment(.center)
                        }
                            .foregroundStyle(Color("Comb"))
                            .buttonStyle(LinkButtonStyle())
                            .frame(maxWidth: .infinity)
                            .disabled(model.isWorking)
                    }
                }
                .foregroundStyle(Color("Ink"))
                .padding(16)
                .redacted(reason: model.isLoaded || model.error != nil ? [] : .placeholder)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color("Feather"))
            .navigationTitle(restaurant.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("OK") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                }
            }
            .confirmationDialog("Supprimer ton avis ?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Supprimer mon avis", role: .destructive) { Task { await finish(publishing: false) } }
            }
        }
        .task { await model.load(signedIn: account.isSignedIn) }
        .sheet(isPresented: $signsIn, onDismiss: { Task { await publishDraft() } }) {
            NavigationStack {
                ScrollView { SignInView(model: account).padding(16) }
                    .scrollDismissesKeyboard(.interactively)
                    .background(Color("Feather"))
                    .navigationTitle("Publier mon avis")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { signsIn = false } } }
            }
        }
        .onChange(of: account.isSignedIn) { if account.isSignedIn { signsIn = false } }
        .sheet(isPresented: $measures) {
            NavigationStack {
                CrunchView { crunch in
                    model.comment = crunch.added(to: model.comment)
                    measures = false
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { measures = false } } }
            }
        }
    }

    /// Five tappable drumsticks, read by VoiceOver as one adjustable control.
    private var picker: some View {
        VStack(spacing: 8) {
            EatenDrumstick(stars: model.stars).frame(height: 140)
            TappableDrumsticks(value: model.stars, isBitten: true) {
                model.stars = $0
                bites += 1
            }
                .sensoryFeedback(.impact, trigger: bites)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Note")
                .accessibilityValue(model.word.map { "\(model.stars) sur 5, \($0)" } ?? "Aucune note")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: model.stars = min(model.stars + 1, 5)
                    case .decrement: model.stars = max(model.stars - 1, 1)
                    @unknown default: break
                    }
                }
            if let word = model.word {
                Text("\(word) !")
                    .font(.display(24, relativeTo: .title2))
                    .foregroundStyle(Color("Crispy"))
                    .multilineTextAlignment(.center)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)  // bigger splits "Croustillant" mid-word
                    .accessibilityHidden(true)  // already in the picker's value
            } else {
                Text("Touche un pilon pour noter").font(.subheadline).foregroundStyle(Color("InkSoft"))
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// One optional photo: preview, then "Ajouter / Changer" and "Retirer".
    private var photoSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.isPreparingPhoto {
                ProgressView("Préparation de la photo…").frame(maxWidth: .infinity, minHeight: 44)
            } else if let data = model.newPhoto, let image = UIImage(data: data) {
                RatingPhoto(image: Image(uiImage: image), label: "Ta photo")
            } else if let url = model.photoURL {
                RatingPhotoView(url: url, label: "Ta photo")
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { photoButtons }
                VStack(alignment: .leading, spacing: 0) { photoButtons }
            }
        }
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            pickedPhoto = nil  // so picking the same photo again still fires
            Task { await model.attachPhoto { try await item.loadTransferable(type: Data.self) } }
        }
    }

    @ViewBuilder private var photoButtons: some View {
        let title = model.hasPhoto ? "Changer la photo" : "Ajouter une photo"
        PhotosPicker(selection: $pickedPhoto, matching: .images) {
            Label(title, systemImage: "camera")
                .frame(minHeight: 44)
        }
        .foregroundStyle(Color("Feet"))
        .disabled(model.isWorking || model.isPreparingPhoto)
        if model.hasPhoto {
            Button("Retirer la photo", systemImage: "trash", role: .destructive) { model.removePhoto() }
                .foregroundStyle(Color("Comb"))
                .buttonStyle(LinkButtonStyle())
                .disabled(model.isWorking || model.isPreparingPhoto)
        }
    }

    /// Once signed in, finishes the "Publier" I tapped, unless it would replace a rating I may have forgotten.
    private func publishDraft() async {
        guard account.isSignedIn else { return }
        await model.load()
        if model.isLoaded && model.existing == nil { await finish(publishing: true) }
    }

    private func finish(publishing: Bool) async {
        if await (publishing ? model.publish() : model.delete()) {
            onSaved(publishing ? model.stars : nil)
            dismiss()
        }
    }
}
