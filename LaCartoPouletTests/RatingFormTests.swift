import Foundation
import Testing
import UIKit
@testable import LaCartoPoulet

final class FakeRatingRepository: RatingRepository, @unchecked Sendable {
    var mine: MyRating?
    var failure: Error?
    var uploadFailure: Error?
    var loadFailure: Error?
    var saved: [(id: Int?, stars: Int, comment: String?, photoPath: String?)] = []
    var deleted: [Int] = []
    var uploaded: [Data] = []
    var deletedPhotos: [String] = []

    func ratings(for restaurantID: Int) async throws -> [Rating] { [] }
    func stats(for restaurantID: Int) async throws -> RatingStats? { nil }
    func myRating(for restaurantID: Int) async throws -> MyRating? {
        if let loadFailure { throw loadFailure }
        return mine
    }
    func save(id: Int?, restaurantID: Int, stars: Int, comment: String?, photoPath: String?) async throws {
        if let failure { throw failure }
        saved.append((id, stars, comment, photoPath))
    }
    func delete(id: Int) async throws {
        if let failure { throw failure }
        deleted.append(id)
    }
    func report(ratingID: Int, reason: ReportReason) async throws {}
    func uploadPhoto(_ jpeg: Data) async throws -> String {
        if let uploadFailure { throw uploadFailure }
        uploaded.append(jpeg)
        return "me/photo\(uploaded.count).jpg"
    }
    func deletePhoto(path: String) async throws { deletedPhotos.append(path) }
    func photoURL(path: String) -> URL? { URL(string: "https://example.com/\(path)") }
}

/// A 4000 × 3000 PNG, bigger than any upload may be.
private let bigPicture = UIGraphicsImageRenderer(size: CGSize(width: 4000, height: 3000),
                                                 format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
    .pngData { context in
        UIColor.systemYellow.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 4000, height: 3000))
        UIColor.systemRed.setFill()
        context.cgContext.fillEllipse(in: CGRect(x: 1000, y: 500, width: 2000, height: 2000))
    }

@MainActor struct RatingFormTests {
    @Test func needsDrumsticksBeforePublishing() async {
        let repo = FakeRatingRepository()
        let model = RatingFormModel(restaurantID: 1, repository: repo)
        await model.load()
        #expect(!model.canPublish)
        #expect(model.word == nil)
        #expect(await model.publish() == false)
        model.stars = 4
        #expect(model.word == "Croustillant")
        #expect(model.canPublish)
    }

    @Test func commentLimitIs1000Characters() async {
        let model = RatingFormModel(restaurantID: 1, repository: FakeRatingRepository())
        await model.load()
        model.stars = 3
        model.comment = String(repeating: "x", count: 1000)
        #expect(model.canPublish)
        model.comment += "x"
        #expect(!model.canPublish)
    }

    @Test func newRatingIsAddedWithATrimmedComment() async {
        let repo = FakeRatingRepository()
        let model = RatingFormModel(restaurantID: 1, repository: repo)
        await model.load()
        model.stars = 5
        model.comment = "  \n "
        #expect(await model.publish())
        #expect(repo.saved.count == 1)
        #expect(repo.saved[0].id == nil && repo.saved[0].stars == 5 && repo.saved[0].comment == nil)
    }

    @Test func existingRatingIsPrefilledThenUpdatedOrDeleted() async {
        let repo = FakeRatingRepository()
        repo.mine = MyRating(id: 42, stars: 2, comment: "Bof")
        let model = RatingFormModel(restaurantID: 1, repository: repo)
        await model.load()
        #expect(model.stars == 2 && model.comment == "Bof")
        model.stars = 4
        #expect(await model.publish())
        #expect(repo.saved[0].id == 42 && repo.saved[0].stars == 4)
        #expect(await model.delete())
        #expect(repo.deleted == [42])
    }

    @Test func draftWrittenSignedOutSurvivesTheSignIn() async {
        let repo = FakeRatingRepository()
        let model = RatingFormModel(restaurantID: 1, repository: repo, stars: 4)
        await model.load(signedIn: false)
        model.comment = "Les tenders"
        #expect(model.canPublish && model.isDraft)
        #expect(await model.publish() == false)  // my previous rating is still unknown
        #expect(repo.saved.isEmpty)
        await model.load()
        #expect(!model.isUnchecked)
        #expect(model.existing == nil && model.comment == "Les tenders")
        #expect(await model.publish())
        #expect(repo.saved[0].id == nil && repo.saved[0].stars == 4 && repo.saved[0].comment == "Les tenders")
    }

    @Test func draftWinsOverMyPreviousRatingButKeepsItsPhoto() async {
        let repo = FakeRatingRepository()
        repo.mine = MyRating(id: 42, stars: 2, comment: "Bof", photoPath: "me/old.jpg")
        let model = RatingFormModel(restaurantID: 1, repository: repo, stars: 5)
        await model.load(signedIn: false)
        model.comment = "Bien mieux"
        await model.load()
        #expect(model.existing?.id == 42 && model.stars == 5 && model.comment == "Bien mieux")
        #expect(await model.publish())
        #expect(repo.saved[0].id == 42 && repo.saved[0].photoPath == "me/old.jpg")
    }

    @Test func failedLoadAfterTheSignInKeepsTheDraftAndBlocksPublishing() async {
        let repo = FakeRatingRepository()
        let model = RatingFormModel(restaurantID: 1, repository: repo, stars: 4)
        await model.load(signedIn: false)
        model.comment = "Les tenders"
        repo.loadFailure = URLError(.notConnectedToInternet)
        await model.load()
        #expect(!model.canPublish && model.error != nil && model.comment == "Les tenders")
        repo.loadFailure = nil
        await model.load()
        #expect(model.canPublish && model.comment == "Les tenders")
    }

    @Test func failureKeepsTheFormFilled() async {
        let repo = FakeRatingRepository()
        let model = RatingFormModel(restaurantID: 1, repository: repo)
        await model.load()
        repo.failure = URLError(.notConnectedToInternet)
        model.stars = 4
        model.comment = "Les tenders"
        #expect(await model.publish() == false)
        #expect(model.stars == 4 && model.comment == "Les tenders")
        #expect(model.error?.hasPrefix("Pas de connexion") == true)
    }

    @Test func pickedPhotoIsShrunkToJPEGUnder500KB() async throws {
        let jpeg = try #require(RatingFormModel.compressed(bigPicture))
        let image = try #require(UIImage(data: jpeg))
        #expect(max(image.size.width, image.size.height) == 1600)
        #expect(jpeg.count <= RatingFormModel.maxPhotoBytes)
        #expect(jpeg.starts(with: [0xFF, 0xD8]))  // JPEG magic number
    }

    @Test func attachedPhotoIsUploadedThenSaved() async {
        let repo = FakeRatingRepository()
        let model = RatingFormModel(restaurantID: 1, repository: repo)
        await model.load()
        model.stars = 5
        await model.attachPhoto { bigPicture }
        #expect(model.hasPhoto && model.error == nil)
        #expect(await model.publish())
        #expect(repo.uploaded.count == 1)
        #expect(repo.saved[0].photoPath == "me/photo1.jpg")
    }

    @Test func unreadablePhotoShowsAnError() async {
        let model = RatingFormModel(restaurantID: 1, repository: FakeRatingRepository())
        await model.load()
        await model.attachPhoto { Data("pas une image".utf8) }
        #expect(!model.hasPhoto)
        #expect(model.error == "Impossible d'utiliser cette photo. Choisis-en une autre.")
    }

    @Test func replacedPhotoDeletesTheOldOne() async {
        let repo = FakeRatingRepository()
        repo.mine = MyRating(id: 42, stars: 4, comment: nil, photoPath: "me/old.jpg")
        let model = RatingFormModel(restaurantID: 1, repository: repo)
        await model.load()
        #expect(model.photoURL?.absoluteString == "https://example.com/me/old.jpg")
        await model.attachPhoto { bigPicture }
        #expect(await model.publish())
        #expect(repo.saved[0].photoPath == "me/photo1.jpg")
        #expect(repo.deletedPhotos == ["me/old.jpg"])
    }

    @Test func removedPhotoIsClearedAndDeleted() async {
        let repo = FakeRatingRepository()
        repo.mine = MyRating(id: 42, stars: 4, comment: nil, photoPath: "me/old.jpg")
        let model = RatingFormModel(restaurantID: 1, repository: repo)
        await model.load()
        model.removePhoto()
        #expect(!model.hasPhoto)
        #expect(await model.publish())
        #expect(repo.uploaded.isEmpty)
        #expect(repo.saved[0].photoPath == nil)
        #expect(repo.deletedPhotos == ["me/old.jpg"])
    }

    @Test func keptPhotoIsNeitherUploadedNorDeleted() async {
        let repo = FakeRatingRepository()
        repo.mine = MyRating(id: 42, stars: 4, comment: nil, photoPath: "me/old.jpg")
        let model = RatingFormModel(restaurantID: 1, repository: repo)
        await model.load()
        model.stars = 2
        #expect(await model.publish())
        #expect(repo.uploaded.isEmpty && repo.deletedPhotos.isEmpty)
        #expect(repo.saved[0].photoPath == "me/old.jpg")
    }

    @Test func uploadFailureKeepsThePhotoAndSavesNothing() async {
        let repo = FakeRatingRepository()
        repo.uploadFailure = URLError(.notConnectedToInternet)
        let model = RatingFormModel(restaurantID: 1, repository: repo)
        await model.load()
        model.stars = 4
        await model.attachPhoto { bigPicture }
        #expect(await model.publish() == false)
        #expect(repo.saved.isEmpty)
        #expect(model.hasPhoto)
        #expect(model.error?.hasPrefix("Pas de connexion") == true)
    }

    @Test func failedSaveDeletesTheJustUploadedPhoto() async {
        let repo = FakeRatingRepository()
        let model = RatingFormModel(restaurantID: 1, repository: repo)
        await model.load()
        model.stars = 4
        await model.attachPhoto { bigPicture }
        repo.failure = URLError(.timedOut)
        #expect(await model.publish() == false)
        #expect(repo.deletedPhotos == ["me/photo1.jpg"])
        #expect(model.hasPhoto)
    }

    @Test func deletingTheRatingDeletesItsPhoto() async {
        let repo = FakeRatingRepository()
        repo.mine = MyRating(id: 42, stars: 4, comment: nil, photoPath: "me/old.jpg")
        let model = RatingFormModel(restaurantID: 1, repository: repo)
        await model.load()
        #expect(await model.delete())
        #expect(repo.deletedPhotos == ["me/old.jpg"] && repo.deleted == [42])
    }
}
