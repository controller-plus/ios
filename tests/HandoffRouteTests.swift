import XCTest
@testable import ControllerPlus

extension ControllerSession {
  func reviewInstallPeer(_ link: RecordingDrainPeer, old: RecordingDrainSocket) {
    socket = old; wire = true; peer = link; inputOnPeer = true; peerDrain.negotiated = true; peerDrain.acknowledge(0)
  }
  func reviewPromote(_ direct: Pairing, computer: RememberedComputer) {
    let transport = URLSession(configuration: .ephemeral, delegate: nil, delegateQueue: nil)
    promoteDirect(transport.webSocketTask(with: URLRequest(url: direct.endpoint)),
      transport: transport,
      pairing: direct, computer: computer,
      welcome: ["playerId": "p1", "wire": 1, "handoff": true, "handoffDrain": "candidate-token", "peerDrain": true])
  }
  func reviewNewHello(_ p: Pairing) -> [String: Any] { hello(for: p) }
  var reviewHasRetry: Bool { retryTask != nil }
}

final class HandoffRouteTests: XCTestCase {
  @MainActor private func fixture(pin: String? = nil) throws -> (ControllerSession, RememberedComputer) {
    let c = RememberedComputer(id: "third-review", name: "Review", os: "macOS", host: "127.0.0.1", port: 49639,
      path: "/ws", fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:49631", lastUsed: Date(),
      relayOrigin: "https://controller.plus", relayID: String(repeating: "r", count: 22), keyPin: pin)
    ComputerStore.save(c, secret: String(repeating: "s", count: 43))
    let session = ControllerSession()
    session.computerID = c.id; session.closed = false
    session.pairing = try Pairing(remembered: c, secret: String(repeating: "s", count: 43)).relayFallback()
    addTeardownBlock { @MainActor in session.close(); ComputerStore.remove(c.id) }
    return (session, c)
  }
  @MainActor func testPeerFlushMustPrecedeMarkerOnAnOrderedRoute() throws {
    let (s, c) = try fixture()
    let peer = RecordingDrainPeer(route: "turn")
    let old = RecordingDrainSocket()
    s.reviewInstallPeer(peer, old: old); s.ready = true
    s.controls.buttons[0] = 1; s.sendInput(force: true)
    s.controls.buttons[0] = 0; s.sendInput(force: true)
    s.reviewPromote(try Pairing(remembered: c, secret: String(repeating: "s", count: 43)), computer: c)
    let markers = old.sent.compactMap { message -> [String: Any]? in
      guard case let .string(text) = message else { return nil }
      return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
    }.filter { $0["event"] as? String == "handoff-end" }
    let inputs = old.sent.compactMap { message -> Data? in if case let .data(data) = message { return data }; return nil }
    XCTAssertEqual(markers.count, 1)
    XCTAssertEqual((markers.first?["payload"] as? [String: Any])?["peer"] as? Bool, true)
    XCTAssertFalse(inputs.isEmpty, "The claimed ordered relay flush actually went to WebRTC")
    let fences = peer.sentReliable.filter { $0.first == 0x7b }.compactMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    let payload = try XCTUnwrap(fences.last?["payload"] as? [String: Any])
    XCTAssertEqual(payload["token"] as? String, "candidate-token")
    let journal = try XCTUnwrap(payload["buttons"] as? [[String: Any]])
    XCTAssertEqual(journal.compactMap { ($0["buttons"] as? [Double])?.first }, [1, 0])
    XCTAssertEqual(payload["revision"] as? Int, 2)
    XCTAssertFalse(peer.closed, "queued reliable edges must survive until desktop acknowledgement")
    let oldCount = old.sent.count
    s.controls.buttons[1] = 1; s.sendInput(force: true)
    XCTAssertEqual(old.sent.count, oldCount)
    s.closeRetiringRelay()
    XCTAssertTrue(peer.closed)

  }
  @MainActor func testReplayAndTamperCannotChangeOrClearAnExistingKeyPin() throws {
    let original = PinFixtures.spkiSha256
    let (s, c) = try fixture(pin: original)
    let secret = String(repeating: "s", count: 43), address = String(repeating: "r", count: 22), nonce = String(repeating: "n", count: 22)
    let hello = s.reviewNewHello(s.pairing!)
    let phoneNonce = (hello["computer"] as! [String: Any])["nonce"] as! String
    let base = ControllerSession.base64url(ControllerSession.computerProof(secret: secret, role: "computer", computer: address, pairing: c.id, phoneNonce: phoneNonce, computerNonce: nonce))
    s.answerChallenge(["nonce": nonce, "proof": base])
    let other = String(repeating: "x", count: 43)
    for fields in [("different-computer", c.id, phoneNonce, nonce), (address, "different-pairing", phoneNonce, nonce),
      (address, c.id, "stale-phone-nonce", nonce), (address, c.id, phoneNonce, "stale-computer-nonce")] {
      let bad = ControllerSession.base64url(ControllerSession.keyProof(secret: secret, computer: fields.0, pairing: fields.1, phoneNonce: fields.2, computerNonce: fields.3, keyPin: other))
      s.receiveDesktopView(["keyChallenge": ["nonce": nonce, "keyPin": other, "keyProof": bad]])
      XCTAssertEqual(ComputerStore.all().first { $0.id == c.id }?.keyPin, original)
    }
    let signed = ControllerSession.base64url(ControllerSession.keyProof(secret: secret, computer: address, pairing: c.id, phoneNonce: phoneNonce, computerNonce: nonce, keyPin: other))
    s.receiveDesktopView(["keyChallenge": ["nonce": nonce, "keyPin": "", "keyProof": signed]])
    s.receiveDesktopView(["keyChallenge": ["nonce": nonce, "keyPin": original, "keyProof": signed]])
    XCTAssertEqual(ComputerStore.all().first { $0.id == c.id }?.keyPin, original)
    _ = s.reviewNewHello(s.pairing!) // New phone nonce invalidates the old proof, even before a new challenge.
    s.receiveDesktopView(["keyChallenge": ["nonce": nonce, "keyPin": other, "keyProof": signed]])
    XCTAssertEqual(ComputerStore.all().first { $0.id == c.id }?.keyPin, original)
    print("IOS_KEY_PROOF_MATRIX wrongComputer=refused wrongPairing=refused oldPhone=refused oldComputer=refused swappedPin=refused downgrade=refused newHelloReplay=refused")
  }
  @MainActor func testLegacyOwnerRemovalBeforeCandidateHelloMustStayTerminal() throws {
    let (s, _) = try fixture()
    s.ready = true
    var status: [String] = []; s.onStatus = { shown, _ in status.append(shown) }
    s.directUpgrade.start(address: DirectAddress(host: "127.0.0.1", port: 49639)!, seat: nil, now: 0)
    let attempt = try XCTUnwrap(s.directUpgrade.due(now: 0.5))
    // No candidate socket was opened or hello sent: the desktop cannot have taken it over.
    // Main/older desktops remove the phone with 4003 and no `view.ended` extension.
    s.receiveFailed(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost), closeCode: 4003, current: s.generation)
    s.failedDirectUpgrade(attempt)
    print("IOS_LEGACY_OWNER_REMOVAL closed=\(s.closed) retryScheduled=\(s.reviewHasRetry) status=\(status)")
    XCTAssertTrue(s.closed, "An owner removal before any candidate hello cannot be an upgrade takeover")
    XCTAssertFalse(s.reviewHasRetry)
  }
  @MainActor func testRememberedMetadataKeepsOptionalKeyPinsAcrossCoding() throws {
    let (_, c) = try fixture(pin: PinFixtures.spkiSha256)
    let bytes = try JSONEncoder().encode(c)
    XCTAssertEqual(try JSONDecoder().decode(RememberedComputer.self, from: bytes).keyPin, PinFixtures.spkiSha256)
    var old = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
    old.removeValue(forKey: "keyPin")
    let migrated = try JSONDecoder().decode(RememberedComputer.self, from: JSONSerialization.data(withJSONObject: old))
    XCTAssertNil(migrated.keyPin)
    XCTAssertEqual(migrated.id, c.id)
    XCTAssertEqual(migrated.fingerprint, c.fingerprint)
    print("IOS_METADATA oldLeafOnlyDecoded=true storedKeyRoundTrip=true")
  }
}

final class RecordingDrainSocket: SessionSocket {
  var sent: [URLSessionWebSocketTask.Message] = []
  func send(_ message: URLSessionWebSocketTask.Message, completionHandler: @escaping @Sendable (Error?) -> Void) { sent.append(message); completionHandler(nil) }
  func cancel(with code: URLSessionWebSocketTask.CloseCode, reason: Data?) {}
}
@MainActor final class RecordingDrainPeer: SessionPeer {
  let id = "recording"
  var route: String?
  var isOpen = true, closed = false
  var sentInput: [Data] = [], sentReliable: [Data] = []
  init(route: String) { self.route = route }
  func receive(_ data: [String: Any]) {}
  func sendInput(_ data: Data) -> Bool { guard isOpen else { return false }; sentInput.append(data); return true }
  func sendReliable(_ data: Data) -> Bool { guard isOpen else { return false }; sentReliable.append(data); return true }
  func close(notify: Bool) { closed = true; isOpen = false }
}
extension HandoffRouteTests {
  @MainActor func testUnorderedPeerEdgesHaveTheSameReliableFence() throws {
    for route in ["lan", "p2p"] {
      let (s, c) = try fixture()
      let peer = RecordingDrainPeer(route: route), old = RecordingDrainSocket()
      s.reviewInstallPeer(peer, old: old); s.ready = true
      s.controls.buttons[0] = 1; s.sendInput(force: true)
      s.controls.buttons[0] = 0; s.sendInput(force: true)
      XCTAssertEqual(peer.sentReliable.filter { $0.first == 0x7b }.count, 2)
      s.reviewPromote(try Pairing(remembered: c, secret: String(repeating: "s", count: 43)), computer: c)
      let fence = try XCTUnwrap(peer.sentReliable.last)
      let payload = try XCTUnwrap((try JSONSerialization.jsonObject(with: fence) as? [String: Any])?["payload"] as? [String: Any])
      XCTAssertEqual((payload["buttons"] as? [[String: Any]])?.count, 2)
      XCTAssertFalse(peer.closed)
      s.close()
    }
  }
  func testPeerJournalReceiptsWrapAndLimits() {
    let journal = PeerInputDrain()
    func packet(_ seq: Int, _ mask: UInt8 = 0) -> Data { Data([1, UInt8(seq & 255), UInt8(seq >> 8), 0, mask, 0]) }
    journal.sent(packet(65535, 1), edge: true); journal.sent(packet(0), edge: true)
    journal.sent(packet(0), edge: true)
    XCTAssertEqual(journal.inputs.count, 2)
    journal.acknowledge(1)
    XCTAssertEqual(journal.inputs.map(\.revision), [2])
    journal.sent(packet(4096), edge: false)
    XCTAssertFalse(journal.safe)
    journal.acknowledge(2)
    XCTAssertTrue(journal.safe)
    journal.reset()
    for seq in 0...256 { journal.sent(packet(seq, UInt8(seq % 2)), edge: true) }
    XCTAssertEqual(journal.inputs.count, 256)
    XCTAssertFalse(journal.safe)
    journal.acknowledge(256); XCTAssertFalse(journal.safe)
    journal.acknowledge(257); XCTAssertTrue(journal.safe)
  }
  @MainActor func testCandidateHelloEvidenceExpiresWithItsAttempt() throws {
    let plan = DirectUpgrade(), address = DirectAddress(host: "127.0.0.1", port: 49639)!
    plan.start(address: address, seat: nil, now: 0)
    let first = try XCTUnwrap(plan.due(now: 0.5))
    plan.sentHello(first); XCTAssertTrue(plan.candidateHelloSent)
    plan.failed(first, now: 1); XCTAssertFalse(plan.candidateHelloSent)
    let second = try XCTUnwrap(plan.due(now: plan.nextAt))
    plan.sentHello(first); XCTAssertFalse(plan.candidateHelloSent)
    plan.sentHello(second); XCTAssertTrue(plan.candidateHelloSent)
    plan.pause(); XCTAssertFalse(plan.candidateHelloSent)
  }
}
