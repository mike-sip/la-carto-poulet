import Foundation
import Testing
@testable import LaCartoPoulet

private final class FakeConclaves: ConclaveRepository, @unchecked Sendable {
    let id = UUID()
    var votes: [UUID: Int] = [:]
    var ids: [Int] = []
    var isClosed = false, isErased = false, isOffline = false

    func create(_ restaurantIDs: [Int]) async throws -> UUID {
        if isOffline { throw URLError(.notConnectedToInternet) }
        ids = restaurantIDs
        return id
    }
    func conclave(_ id: UUID) async throws -> Conclave? {
        if isOffline { throw URLError(.notConnectedToInternet) }
        guard !isErased else { return nil }
        return Conclave(closesAt: .now, isClosed: isClosed, isMine: true, choices: ids.map { place in
            .init(id: place, name: "Poulet \(place)", address: nil, city: nil, votes: votes.values.filter { $0 == place }.count)
        })
    }
    func vote(_ choice: Int, in id: UUID, as voter: UUID) async throws {
        if isOffline { throw URLError(.notConnectedToInternet) }
        votes[voter] = choice
    }
    func close(_ id: UUID) async throws { isClosed = true }
}

@MainActor struct ConclaveTests {
    private let fake = FakeConclaves()
    private let store = UserDefaults(suiteName: "ConclaveTests-\(UUID())")!

    private func model(places: Int = 5) -> ConclaveModel {
        let candidates = (0..<places).map {
            Restaurant(id: $0, name: "Poulet \($0)", kind: "fast_food", address: nil, city: nil, lat: 0, lng: 0)
        }
        return ConclaveModel(candidates: candidates, repository: fake, store: store)
    }

    @Test func drawsThreePlacesAndNeedsTwo() {
        #expect(Set(model().drawn.map(\.id)).count == 3)
        #expect(model(places: 2).canStart)
        #expect(!model(places: 1).canStart)
    }

    @Test func aNewVoteReplacesMine() async {
        let model = model()
        await model.start()
        await model.vote(fake.ids[0])
        await model.vote(fake.ids[2])
        #expect(model.conclave?.choices.map(\.votes) == [0, 0, 1])
        #expect(model.myVote == fake.ids[2])
    }

    @Test func reopeningTheSheetFindsTheVoteAgain() async {
        let first = model()
        await first.start()
        await first.vote(fake.ids[1])
        let second = model()
        await second.refresh()
        #expect(second.conclave != nil && second.myVote == fake.ids[1])
    }

    @Test func closingStopsTheRefreshAndAnErasedOneIsForgotten() async {
        let model = model()
        await model.start()
        await model.close()
        #expect(model.conclave?.isClosed == true)
        #expect(await model.refresh() == false)
        fake.isErased = true
        await model.refresh()
        #expect(model.id == nil && model.conclave == nil)
    }

    @Test func offlineKeepsMyVoteAndSaysSo() async {
        let model = model()
        await model.start()
        fake.isOffline = true
        await model.vote(fake.ids[0])
        #expect(model.myVote == nil && model.error != nil && model.id != nil)
    }

    @Test func aTieGoesToTheFirstDrawn() {
        let choices = [(1, 0), (2, 2), (3, 2)].map { Conclave.Choice(id: $0.0, name: "", address: nil, city: nil, votes: $0.1) }
        #expect(Conclave(closesAt: .now, isClosed: true, isMine: false, choices: choices).winner?.id == 2)
    }
}
