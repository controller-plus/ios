import XCTest
@testable import ControllerPlus

/// The candidate is in memory; the session's real open/welcome/close handlers run.
final class ReviewCandidateSocket: SessionCandidate, @unchecked Sendable {
  var maximumMessageSize = 0
  var closeCode = URLSessionWebSocketTask.CloseCode.normalClosure
  var frames: [URLSessionWebSocketTask.Message] = []
  var welcome: String?, opened: (@Sendable (SessionSocket) -> Void)?
  var opens = true, closed = false
  var pendingSend: (@Sendable (Error?) -> Void)?
  func resume() { if opens { opened?(self) } }
  func send(_ message: URLSessionWebSocketTask.Message, completionHandler: @escaping @Sendable (Error?) -> Void) {
    frames.append(message); pendingSend = completionHandler
  }
  func cancel(with code: URLSessionWebSocketTask.CloseCode, reason: Data?) { closed = true; closeCode = code }
  func receive() async throws -> URLSessionWebSocketTask.Message {
    while !closed {
      if let text = welcome { welcome = nil; return .string(text) }
      try await Task.sleep(for: .milliseconds(1))
    }
    throw NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
  }
}

final class ReviewFourthTests: XCTestCase {
  @MainActor private func fixture() throws -> (ControllerSession, RememberedComputer, RecordingDrainPeer, RecordingDrainSocket) {
    let c = RememberedComputer(id: "fourth-review", name: "Review", os: "macOS", host: "127.0.0.1", port: 49639,
      path: "/ws", fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:49631", lastUsed: Date(),
      relayOrigin: "https://controller.plus", relayID: String(repeating: "r", count: 22))
    ComputerStore.save(c, secret: String(repeating: "s", count: 43))
    let s = ControllerSession(), peer = RecordingDrainPeer(route: "lan"), old = RecordingDrainSocket()
    s.computerID = c.id; s.closed = false; s.ready = true
    s.pairing = try Pairing(remembered: c, secret: String(repeating: "s", count: 43)).relayFallback()
    s.reviewInstallPeer(peer, old: old)
    addTeardownBlock { @MainActor in s.close(); ComputerStore.remove(c.id) }
    return (s, c, peer, old)
  }
  @MainActor private func candidate(_ s: ControllerSession, welcome: [String: Any]? = nil, opens: Bool = true) throws -> ReviewCandidateSocket {
    let task = ReviewCandidateSocket(); task.opens = opens
    if let welcome { task.welcome = String(data: try JSONSerialization.data(withJSONObject: welcome), encoding: .utf8) }
    s.candidateFactory = { _, _, opened in task.opened = opened; return task }
    s.directUpgrade.start(address: DirectAddress(host: "127.0.0.1", port: 49639)!, seat: nil, now: ProcessInfo.processInfo.systemUptime - 1)
    s.directUpgrade.networkChanged(now: ProcessInfo.processInfo.systemUptime - 1)
    s.pollDirectUpgrade()
    return task
  }
  @MainActor private func waitForWelcome(_ s: ControllerSession) async throws {
    for _ in 0..<100 where s.directUpgrade.attempt != nil { try await Task.sleep(for: .milliseconds(1)) }
    XCTAssertNil(s.directUpgrade.attempt)
  }
  private var welcome: [String: Any] { ["v": 1, "type": "welcome", "role": "player", "playerId": "p1", "wire": 1,
    "handoff": true, "handoffDrain": "candidate-token", "peerDrain": true] }
  @MainActor func testInterruptedPeerStillNeedsItsOutstandingJournal() throws {
    let (s, c, peer, old) = try fixture()
    s.controls.buttons[0] = 1; s.sendInput(force: true)
    s.controls.buttons[0] = 0; s.sendInput(force: true)
    XCTAssertEqual(s.peerDrain.inputs.count, 2)
    s.usePeer(false)
    s.reviewPromote(try Pairing(remembered: c, secret: String(repeating: "s", count: 43)), computer: c)
    XCTAssertFalse(peer.closed)
    let fences = peer.sentReliable.compactMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }.filter { $0["event"] as? String == "handoff-end" }
    XCTAssertEqual(fences.count, 1)
    XCTAssertEqual(s.peerDrain.inputs.count, 2, "Retire the journal only on handoff acknowledgement")
    XCTAssertFalse(old.sent.isEmpty)
  }
  @MainActor func testUnavailablePeerTransfersItsSuffixOverTheSocket() throws {
    let (s, c, peer, old) = try fixture()
    s.controls.buttons[0] = 1; s.sendInput(force: true)
    s.controls.buttons[0] = 0; s.sendInput(force: true)
    peer.isOpen = false; s.usePeer(false)
    s.reviewPromote(try Pairing(remembered: c, secret: String(repeating: "s", count: 43)), computer: c)
    let events = old.sent.compactMap { msg -> [String: Any]? in
      guard case let .string(text) = msg else { return nil }; return try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
    }
    let end = try XCTUnwrap(events.last { $0["event"] as? String == "handoff-end" }?["payload"] as? [String: Any])
    XCTAssertEqual(end["transfer"] as? Bool, true)
    XCTAssertEqual((end["buttons"] as? [[String: Any]])?.count, 0)
    XCTAssertTrue(events.contains { ($0["payload"] as? [String: Any])?["revision"] as? Int == 2 && $0["event"] as? String == "peer-buttons" })
    XCTAssertFalse(peer.closed)
    s.closeRetiringRelay(); XCTAssertTrue(peer.closed); XCTAssertTrue(s.peerDrain.inputs.isEmpty)
  }
  @MainActor func testWindowOverrunRecoversAfterEveryOutstandingEdgeIsAcknowledged() async throws {
    let (s, _, _, _) = try fixture()
    for i in 0..<4097 { s.controls.axes[0] = i % 2 == 0 ? 0.5 : 0.75; s.sendInput(force: true) }
    XCTAssertFalse(s.peerDrain.safe)
    s.peerDrain.acknowledge(s.peerDrain.revision)
    XCTAssertTrue(s.peerDrain.safe)
    _ = try candidate(s, welcome: welcome); try await waitForWelcome(s)
    XCTAssertFalse(s.pairing?.viaRelay == true)
  }
  @MainActor func testOverflowNeedsAnAcknowledgedBoundaryAndThenRecovers() async throws {
    let (s, _, _, _) = try fixture()
    for i in 0..<300 { s.controls.buttons[0] = Double(i % 2); s.sendInput(force: true) }
    XCTAssertEqual(s.peerDrain.inputs.count, 256); XCTAssertFalse(s.peerDrain.safe)
    s.peerDrain.acknowledge(256); XCTAssertFalse(s.peerDrain.safe)
    _ = try candidate(s, welcome: welcome); try await waitForWelcome(s)
    XCTAssertTrue(s.pairing?.viaRelay == true)
    s.peerDrain.acknowledge(s.peerDrain.revision); XCTAssertTrue(s.peerDrain.safe)
    _ = try candidate(s, welcome: welcome); try await waitForWelcome(s)
    XCTAssertFalse(s.pairing?.viaRelay == true)
  }
  func testSocketBatchesFitTheRelayLimitIncludingFractionalTriggers() throws {
    let journal = PeerInputDrain()
    for seq in 1...256 {
      let bytes = Data([1, UInt8(seq & 255), UInt8(seq >> 8), 2, UInt8(seq % 2), 0, 37, 211])
      journal.sent(bytes, edge: true)
    }
    XCTAssertEqual(journal.socketPayloads.count, 4)
    for payload in journal.socketPayloads {
      let data = try JSONSerialization.data(withJSONObject: ["v": 1, "type": "event", "event": "peer-buttons", "payload": payload])
      XCTAssertLessThan(data.count, 16384)
      XCTAssertLessThanOrEqual((payload["buttons"] as? [[String: Any]])?.count ?? 0, 64)
    }
  }
  @MainActor func testPeerWaitsForTheSocketActivationReceipt() throws {
    let (s, _, peer, old) = try fixture()
    s.peerDrain.reset(); s.inputOnPeer = false
    let epoch = s.peerDrain.epoch
    s.receivePeerSignal(["description": ["type": "answer", "sdp": "test"], "extensions": ["peer-drain"], "peerDrain": ["epoch": epoch]], on: peer)
    XCTAssertTrue(s.peerDrain.negotiated); XCTAssertFalse(s.peerDrain.activated)
    s.usePeer(true); XCTAssertFalse(s.inputOnPeer)
    s.controls.buttons[0] = 1; s.sendInput(force: true)
    XCTAssertTrue(peer.sentReliable.isEmpty)
    let events = old.sent.compactMap { msg -> [String: Any]? in
      guard case let .string(text) = msg else { return nil }; return try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
    }
    XCTAssertEqual((events.first?["payload"] as? [String: Any])?["begin"] as? Bool, true)
    s.receiveDesktopView(["peerInputAck": ["epoch": epoch, "revision": 0]])
    XCTAssertTrue(s.peerDrain.activated); XCTAssertTrue(s.inputOnPeer)
    s.controls.buttons[0] = 0; s.sendInput(force: true)
    let last = try XCTUnwrap(peer.sentReliable.last)
    let event = try JSONSerialization.jsonObject(with: last) as? [String: Any]
    XCTAssertEqual(((event?["payload"] as? [String: Any])?["buttons"] as? [[String: Any]])?.count, 2)
  }
  @MainActor func testLegacyWelcomeWithoutDrainTokenDoesNotRequirePeerReceipts() async throws {
    for schema in 0..<3 {
      let (s, _, _, old) = try fixture()
      // Simulate the old desktop's missing end-to-end peer extension.
      s.peerDrain.negotiated = false
      for i in 0..<4200 { s.controls.buttons[0] = Double(i % 2); s.sendInput(force: true) }
      var frame = welcome; frame.removeValue(forKey: "peerDrain")
      if schema < 2 { frame.removeValue(forKey: "handoffDrain") }
      if schema == 0 { frame.removeValue(forKey: "handoff") }
      _ = try candidate(s, welcome: frame); try await waitForWelcome(s)
      XCTAssertFalse(s.pairing?.viaRelay == true)
      let markers = old.sent.compactMap { msg -> [String: Any]? in
        guard case let .string(text) = msg else { return nil }; return try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
      }.filter { $0["event"] as? String == "handoff-end" }
      XCTAssertEqual(markers.count, schema == 2 ? 1 : 0)
      if let payload = markers.first?["payload"] as? [String: Any] { XCTAssertNil(payload["peer"]); XCTAssertNil(payload["buttons"]) }
      s.close()
    }
  }
  @MainActor func testOverlappingButtonsUseReliableIdentitiesAndNeverJournalSnapshots() throws {
    let (s, _, peer, _) = try fixture()
    for mask in [0, 1, 3, 2, 0] {
      s.controls.buttons[0] = mask & 1 == 0 ? 0 : 1; s.controls.buttons[1] = mask & 2 == 0 ? 0 : 1
      s.sendInput(force: true)
    }
    let events = peer.sentReliable.compactMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    XCTAssertEqual(events.count, 5)
    XCTAssertTrue(events.allSatisfy { $0["event"] as? String == "peer-buttons" })
    XCTAssertEqual(s.peerDrain.inputs.map(\.revision), [1,2,3,4,5])
    s.peerDrain.acknowledge(4) // A receipt for revision 4 proves 1..4, unlike old packet acks.
    XCTAssertEqual(s.peerDrain.inputs.map(\.revision), [5])
    XCTAssertNil(s.peerDrain.payload["inputs"], "No full snapshot replay journal")
    XCTAssertGreaterThanOrEqual(peer.sentInput.count, 5)
  }
  @MainActor func testLegacyTakeoverCloseCanArriveBeforeSuccessfulHelloCompletion() throws {
    let (s, _, _, _) = try fixture()
    let task = try candidate(s)
    XCTAssertNotNil(task.pendingSend)
    XCTAssertTrue(s.directUpgrade.candidateHelloSent)
    let attempt = try XCTUnwrap(s.directUpgrade.attempt)
    s.receiveFailed(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost), closeCode: 4003, current: s.generation)
    task.pendingSend?(nil)
    XCTAssertFalse(s.closed)
    s.failedDirectUpgrade(attempt)
    XCTAssertFalse(s.closed); XCTAssertNotNil(s.retryTask)
  }
  @MainActor func testUnopenedCandidateAndStaleOpenCannotHideOwnerRemoval() throws {
    let (s, _, _, _) = try fixture()
    let task = try candidate(s, opens: false)
    XCTAssertFalse(s.directUpgrade.candidateHelloSent)
    s.receiveFailed(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost), closeCode: 4003, current: s.generation)
    task.opened?(task)
    XCTAssertTrue(s.closed); XCTAssertFalse(s.directUpgrade.candidateHelloSent); XCTAssertNil(s.retryTask)
  }
  @MainActor func testRetiringPeerIsClosedOnSuspendStopAndTransportFailure() throws {
    for action in ["suspend", "stop", "failure"] {
      let (s, c, peer, _) = try fixture()
      s.controls.buttons[0] = 1; s.sendInput(force: true)
      s.reviewPromote(try Pairing(remembered: c, secret: String(repeating: "s", count: 43)), computer: c)
      XCTAssertFalse(peer.closed)
      if action == "suspend" { s.suspend() } else if action == "stop" { s.close() }
      else { s.receiveFailed(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost), closeCode: 0, current: s.generation) }
      XCTAssertTrue(peer.closed); XCTAssertTrue(s.peerDrain.inputs.isEmpty); XCTAssertNil(s.peerDrain.last)
      s.close()
    }
  }
}
