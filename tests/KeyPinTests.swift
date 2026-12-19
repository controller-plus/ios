import CryptoKit
import Foundation
import Security
import XCTest
@testable import ControllerPlus

private final class PinProtectionSpace: URLProtectionSpace, @unchecked Sendable {
  let trust: SecTrust
  init(_ trust: SecTrust, host: String) {
    self.trust = trust
    super.init(host: host, port: 49632, protocol: "https", realm: nil, authenticationMethod: NSURLAuthenticationMethodServerTrust)
  }
  required init?(coder: NSCoder) { fatalError("unused") }
  override var serverTrust: SecTrust? { trust }
}
private final class PinSender: NSObject, URLAuthenticationChallengeSender {
  func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
  func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
  func cancel(_ challenge: URLAuthenticationChallenge) {}
}
final class KeyPinTests: XCTestCase {
  private func accepted(_ encoded: String, key: String? = nil, host: String = "127.0.0.1", identityChanged: Bool? = nil) throws -> Bool {
    let cert = try XCTUnwrap(SecCertificateCreateWithData(nil, Data(base64Encoded: encoded)! as CFData))
    var trust: SecTrust?
    XCTAssertEqual(SecTrustCreateWithCertificates([cert] as CFArray, SecPolicyCreateSSL(true, host as CFString), &trust), errSecSuccess)
    let actualTrust = try XCTUnwrap(trust)
    SecTrustSetNetworkFetchAllowed(actualTrust, false)
    SecTrustSetVerifyDate(actualTrust, Date(timeIntervalSince1970: Double(PinFixtures.verifyAt)) as CFDate)
    let challenge = URLAuthenticationChallenge(protectionSpace: PinProtectionSpace(actualTrust, host: host), proposedCredential: nil,
      previousFailureCount: 0, failureResponse: nil, error: nil, sender: PinSender())
    let session = URLSession(configuration: .ephemeral); defer { session.invalidateAndCancel() }
    var result = false
    let delegate = PinnedConnection(fingerprint: PinFixtures.leafPin, keyPin: key)
    delegate.urlSession(session, didReceive: challenge) { disposition, _ in result = disposition == .useCredential }
    if let identityChanged { XCTAssertEqual(delegate.identityChanged, identityChanged) }
    return result
  }
  func testCertificateRenewalKeepsIdentityNoticesSeparateFromTLSPolicyFailures() throws {
    XCTAssertTrue(try accepted(PinFixtures.after, key: PinFixtures.spkiSha256, identityChanged: false))
    XCTAssertFalse(try accepted(PinFixtures.after, key: String(repeating: "x", count: 43), identityChanged: true))
    XCTAssertFalse(try accepted(PinFixtures.expired, key: PinFixtures.spkiSha256, identityChanged: false))
  }
  func testSameKeyRenewalKeepsLeafCompatibilityAndChecksHostnameAndValidity() throws {
    XCTAssertTrue(try accepted(PinFixtures.before))
    XCTAssertTrue(try accepted(PinFixtures.before, key: String(repeating: "x", count: 43)), "the leaf pin remains an independent authority")
    XCTAssertFalse(try accepted(PinFixtures.after), "a leaf pin alone cannot authenticate a reissued certificate")
    XCTAssertTrue(try accepted(PinFixtures.after, key: PinFixtures.spkiSha256))
    XCTAssertTrue(try accepted(PinFixtures.after, key: PinFixtures.spkiSha256, host: "192.0.2.21"))
    XCTAssertFalse(try accepted(PinFixtures.after, key: PinFixtures.spkiSha256, host: "192.0.2.22"))
    XCTAssertFalse(try accepted(PinFixtures.expired, key: PinFixtures.spkiSha256))
    XCTAssertFalse(try accepted(PinFixtures.after, key: String(repeating: "x", count: 43)))
  }
  @MainActor private func session() throws -> (ControllerSession, RememberedComputer) {
    let c = RememberedComputer(id: "key-pin-regression", name: "Test", os: "macOS", host: "127.0.0.1", port: 49639,
      path: "/ws", fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:49631", lastUsed: Date(),
      relayOrigin: "https://controller.plus", relayID: String(repeating: "r", count: 22))
    ComputerStore.save(c, secret: String(repeating: "s", count: 43))
    let s = ControllerSession(); s.computerID = c.id; s.closed = false
    addTeardownBlock { @MainActor in s.close(); ComputerStore.remove(c.id) }
    return (s, c)
  }
  @MainActor func testLeafPinnedDirectWelcomeMigratesAndSurvivesRenewal() throws {
    let (s, c) = try session()
    s.pairing = try Pairing(remembered: c, secret: String(repeating: "s", count: 43))
    s.remember(["keyPin": PinFixtures.spkiSha256])
    let saved = try XCTUnwrap(ComputerStore.all().first { $0.id == c.id })
    XCTAssertEqual(saved.keyPin, PinFixtures.spkiSha256)
    XCTAssertEqual(saved.fingerprint, c.fingerprint)
    XCTAssertTrue(try accepted(PinFixtures.after, key: saved.keyPin))
    XCTAssertTrue(try accepted(PinFixtures.after, key: s.pairing?.keyPin), "An automatic reconnect must use the key just learned in this session")
  }
  @MainActor func testRelayProofMigratesLeafPinAndRejectsForgeryAndHints() throws {
    let (s, c) = try session()
    s.pairing = try Pairing(remembered: c, secret: String(repeating: "s", count: 43)).relayFallback()
    s.remember(["keyPin": PinFixtures.spkiSha256]) // A relay welcome cannot authorize a key.
    s.receiveDesktopView(["kind": "gamepad", "keyPin": PinFixtures.spkiSha256])
    XCTAssertNil(ComputerStore.all().first { $0.id == c.id }?.keyPin)
    let nonce = String(repeating: "n", count: 22)
    // No hello was sent, so the session's current phone nonce is the empty string.
    let secret = String(repeating: "s", count: 43), computer = String(repeating: "r", count: 22)
    let proof = ControllerSession.base64url(ControllerSession.computerProof(secret: secret, role: "computer", computer: computer,
      pairing: c.id, phoneNonce: "", computerNonce: nonce))
    let macKey = SymmetricKey(data: Data(SHA256.hash(data: Data(secret.utf8))))
    let message = ["controller.plus key pin v1", computer, c.id, "", nonce, PinFixtures.spkiSha256].joined(separator: "\n")
    let keyProof = ControllerSession.base64url(Data(HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: macKey)))
    s.answerChallenge(["nonce": nonce, "proof": proof, "keyPin": PinFixtures.spkiSha256, "keyProof": String(repeating: "x", count: 43)])
    XCTAssertNil(ComputerStore.all().first { $0.id == c.id }?.keyPin)
    s.closed = false
    s.answerChallenge(["nonce": nonce, "proof": proof, "keyPin": PinFixtures.spkiSha256, "keyProof": keyProof])
    let saved = try XCTUnwrap(ComputerStore.all().first { $0.id == c.id })
    XCTAssertEqual(saved.keyPin, PinFixtures.spkiSha256)
    XCTAssertTrue(try accepted(PinFixtures.after, key: saved.keyPin))
    XCTAssertEqual(try Pairing(remembered: saved, secret: secret).keyPin, PinFixtures.spkiSha256)
  }
  @MainActor func testStrippedChallengeCanBeRetransmittedOnlyWithItsVerifiedNonceAndProof() throws {
    let (s, c) = try session()
    let secret = String(repeating: "s", count: 43), computer = String(repeating: "r", count: 22), nonce = String(repeating: "n", count: 22)
    s.pairing = try Pairing(remembered: c, secret: secret).relayFallback()
    let proof = ControllerSession.base64url(ControllerSession.computerProof(secret: secret, role: "computer", computer: computer, pairing: c.id, phoneNonce: "", computerNonce: nonce))
    let key = SymmetricKey(data: Data(SHA256.hash(data: Data(secret.utf8))))
    let message = ["controller.plus key pin v1", computer, c.id, "", nonce, PinFixtures.spkiSha256].joined(separator: "\n")
    let keyProof = ControllerSession.base64url(Data(HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key)))
    let challenge: [String: Any] = ["nonce": nonce, "keyPin": PinFixtures.spkiSha256, "keyProof": keyProof]
    s.receiveDesktopView(["kind": "gamepad", "keyChallenge": challenge])
    XCTAssertNil(ComputerStore.all().first { $0.id == c.id }?.keyPin, "a view cannot establish its own join context")
    s.answerChallenge(["nonce": nonce, "proof": proof]) // What the older relay actually forwards.
    s.receiveDesktopView(["kind": "gamepad", "keyChallenge": ["nonce": nonce, "keyPin": PinFixtures.spkiSha256, "keyProof": String(repeating: "x", count: 43)]])
    XCTAssertNil(ComputerStore.all().first { $0.id == c.id }?.keyPin)
    s.receiveDesktopView(["kind": "gamepad", "keyChallenge": ["nonce": "other", "keyPin": PinFixtures.spkiSha256, "keyProof": keyProof]])
    XCTAssertNil(ComputerStore.all().first { $0.id == c.id }?.keyPin)
    s.receiveDesktopView(["kind": "gamepad", "keyChallenge": challenge])
    let saved = try XCTUnwrap(ComputerStore.all().first { $0.id == c.id })
    XCTAssertEqual(saved.keyPin, PinFixtures.spkiSha256)
    XCTAssertTrue(try accepted(PinFixtures.after, key: saved.keyPin))
  }
  func testQRKeyPinAndOldSavedMetadata() throws {
    let raw = "http://127.0.0.1:49631/#v=1&room=TEST&token=" + String(repeating: "t", count: 24) + "&tlsPort=49632&pin=" + PinFixtures.leafPin
    XCTAssertNil(try Pairing(raw).keyPin)
    XCTAssertEqual(try Pairing(raw + "&key=" + PinFixtures.spkiSha256).keyPin, PinFixtures.spkiSha256)
    XCTAssertThrowsError(try Pairing(raw + "&key=invalid"))
  }
}
