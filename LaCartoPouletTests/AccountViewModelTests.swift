import AuthenticationServices
import CryptoKit
import Foundation
import Testing
@testable import LaCartoPoulet

final class FakeAuthService: AuthService, @unchecked Sendable {
    var signedInEmail: String?
    var savedNickname: String?
    var failure: AuthFailure?
    var sentTo: [String] = []

    func sendCode(to email: String) async throws {
        if let failure { throw failure }
        sentTo.append(email)
    }
    func verify(email: String, code: String) async throws {
        if let failure { throw failure }
        signedInEmail = email
    }
    var appleSignIns: [(idToken: String, nonce: String, authorizationCode: String?)] = []
    func signInWithApple(idToken: String, nonce: String, authorizationCode: String?) async throws {
        if let failure { throw failure }
        appleSignIns.append((idToken, nonce, authorizationCode))
        signedInEmail = "abc@privaterelay.appleid.com"
    }
    func nickname() async throws -> String? { savedNickname }
    func setNickname(_ nickname: String) async throws {
        if let failure { throw failure }
        savedNickname = nickname
    }
    func signOut() async throws { signedInEmail = nil }
    var deleted = false
    func deleteAccount() async throws {
        if let failure { throw failure }
        deleted = true
        signedInEmail = nil
    }
    var blocks: [BlockedUser] = []
    func blockedUsers() async throws -> [BlockedUser] { blocks }
    func block(_ userID: UUID) async throws {
        if let failure { throw failure }
        blocks.insert(BlockedUser(id: userID, nickname: "Troll"), at: 0)
    }
    func unblock(_ userID: UUID) async throws { blocks.removeAll { $0.id == userID } }
}

@MainActor struct AccountViewModelTests {
    @Test func firstSignInAsksForANickname() async {
        let auth = FakeAuthService()
        let model = AccountViewModel(auth: auth)
        model.email = " poule@example.com "
        await model.sendCode()
        #expect(model.step == .code)
        #expect(auth.sentTo == ["poule@example.com"])
        model.code = "123456"
        await model.verify()
        #expect(model.step == .nickname)
        model.nickname = "Poulette"
        await model.saveNickname()
        #expect(model.step == .signedIn)
        #expect(auth.savedNickname == "Poulette")
    }

    @Test func returningUserSkipsTheNickname() async {
        let auth = FakeAuthService()
        auth.savedNickname = "Crête-de-Feu"
        let model = AccountViewModel(auth: auth)
        model.email = "crete@example.com"
        await model.sendCode()
        model.code = "123456"
        await model.verify()
        #expect(model.step == .signedIn)
        #expect(model.nickname == "Crête-de-Feu")
    }

    @Test func invalidEmailIsCaughtBeforeSending() async {
        let auth = FakeAuthService()
        let model = AccountViewModel(auth: auth)
        model.email = "poule@"
        await model.sendCode()
        #expect(model.step == .email)
        #expect(model.error == "Cette adresse email n'est pas valide.")
        #expect(auth.sentTo.isEmpty)
    }

    @Test func wrongCodeStaysOnTheCode() async {
        let auth = FakeAuthService()
        let model = AccountViewModel(auth: auth)
        model.email = "poule@example.com"
        await model.sendCode()
        auth.failure = .wrongCode
        await model.verify()
        #expect(model.step == .code)
        #expect(model.error == "Code faux ou expiré. Vérifie-le ou demande un nouveau code.")
    }

    @Test func takenOrTooShortNickname() async {
        let auth = FakeAuthService()
        auth.signedInEmail = "poule@example.com"
        let model = AccountViewModel(auth: auth)
        await model.restore()
        #expect(model.step == .nickname)
        model.nickname = "Po"
        await model.saveNickname()
        #expect(model.error == "Ton pseudo doit faire entre 3 et 20 caractères.")
        auth.failure = .nicknameTaken
        model.nickname = "Poulette"
        await model.saveNickname()
        #expect(model.step == .nickname)
        #expect(model.error == "Ce pseudo est déjà pris. Essaie-en un autre.")
    }

    @Test func sessionSurvivesRelaunchAndSignOut() async {
        let auth = FakeAuthService()
        auth.signedInEmail = "crete@example.com"
        auth.savedNickname = "Crête-de-Feu"
        let model = AccountViewModel(auth: auth)
        await model.restore()
        #expect(model.isSignedIn && model.nickname == "Crête-de-Feu")
        await model.signOut()
        #expect(model.step == .email && auth.signedInEmail == nil)
    }

    @Test func blockThenUnblock() async {
        let auth = FakeAuthService()
        auth.signedInEmail = "crete@example.com"
        let model = AccountViewModel(auth: auth)
        let troll = UUID()
        #expect(await model.block(troll))
        #expect(model.blocked.map(\.id) == [troll])
        await model.unblock(model.blocked[0])
        #expect(model.blocked.isEmpty && auth.blocks.isEmpty)
    }

    @Test func blockFailureIsReported() async {
        let auth = FakeAuthService()
        auth.signedInEmail = "crete@example.com"
        auth.failure = .offline
        let model = AccountViewModel(auth: auth)
        #expect(await model.block(UUID()) == false)
        #expect(model.error?.hasPrefix("Pas de connexion") == true)
    }

    @Test func deleteAccountSignsOut() async {
        let auth = FakeAuthService()
        auth.signedInEmail = "crete@example.com"
        let model = AccountViewModel(auth: auth)
        auth.failure = .offline
        await model.deleteAccount()
        #expect(model.isSignedIn && !auth.deleted)
        auth.failure = nil
        await model.deleteAccount()
        #expect(!model.isSignedIn && model.email.isEmpty && auth.deleted)
    }

    @Test func firstAppleSignInAsksForANicknameWithTheHashedNonce() async throws {
        let auth = FakeAuthService()
        let model = AccountViewModel(auth: auth)
        let request = ASAuthorizationAppleIDProvider().createRequest()
        model.prepareApple(request)
        #expect(request.requestedScopes == [.email])
        await model.signInWithApple(idToken: Data("jwt".utf8), authorizationCode: Data("code".utf8))
        let signIn = try #require(auth.appleSignIns.first)
        #expect(signIn.idToken == "jwt" && signIn.authorizationCode == "code")
        let hashed = SHA256.hash(data: Data(signIn.nonce.utf8)).map { String(format: "%02x", $0) }.joined()
        #expect(request.nonce == hashed && signIn.nonce != hashed)
        #expect(model.step == .nickname && model.email == "abc@privaterelay.appleid.com")
        model.nickname = "Poulette"
        await model.saveNickname()
        #expect(model.step == .signedIn && auth.savedNickname == "Poulette")
    }

    @Test func returningAppleUserSkipsTheNickname() async {
        let auth = FakeAuthService()
        auth.savedNickname = "Crête-de-Feu"
        let model = AccountViewModel(auth: auth)
        model.prepareApple(ASAuthorizationAppleIDProvider().createRequest())
        await model.signInWithApple(idToken: Data("jwt".utf8))
        #expect(model.step == .signedIn && model.nickname == "Crête-de-Feu")
    }

    @Test func eachAppleRequestGetsAFreshNonce() {
        let model = AccountViewModel(auth: FakeAuthService())
        let first = ASAuthorizationAppleIDProvider().createRequest()
        let second = ASAuthorizationAppleIDProvider().createRequest()
        model.prepareApple(first)
        model.prepareApple(second)
        #expect(first.nonce != nil && first.nonce != second.nonce)
    }

    @Test func appleFailures() async {
        let auth = FakeAuthService()
        let model = AccountViewModel(auth: auth)
        await model.finishApple(.failure(ASAuthorizationError(.canceled)))
        #expect(model.error == nil && model.step == .email)
        await model.finishApple(.failure(ASAuthorizationError(.failed)))
        #expect(model.error == "La connexion avec Apple n'a pas marché. Réessaie.")
        // A token without a prepared request (no nonce) is refused before reaching the server.
        await model.signInWithApple(idToken: Data("jwt".utf8))
        #expect(auth.appleSignIns.isEmpty && model.step == .email)
        model.prepareApple(ASAuthorizationAppleIDProvider().createRequest())
        auth.failure = .offline
        await model.signInWithApple(idToken: Data("jwt".utf8))
        #expect(model.step == .email && model.error?.hasPrefix("Pas de connexion") == true)
    }
}
