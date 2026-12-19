import XCTest
@testable import ControllerPlus

final class ReviewSixthTests: XCTestCase {
  @MainActor func testFailedRetiringPeerTransfersPendingTapOverRetainedSocket() throws {
    let computer = RememberedComputer(id: "sixth-failure", name: "Review", os: "macOS", host: "127.0.0.1", port: 49639,
      path: "/ws", fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:49631", lastUsed: Date(),
      relayOrigin: "https://controller.plus", relayID: String(repeating: "r", count: 22))
    let session = ControllerSession(), old = RecordingDrainSocket(), peer = RecordingDrainPeer(route: "lan")
    session.computerID = computer.id; session.closed = false; session.ready = true
    session.pairing = try Pairing(remembered: computer, secret: String(repeating: "s", count: 43)).relayFallback()
    session.reviewInstallPeer(peer, old: old)
    defer { session.close(); ComputerStore.remove(computer.id) }
    session.controls.buttons[0] = 1; session.sendInput(force: true)
    session.controls.buttons[0] = 0; session.sendInput(force: true)
    XCTAssertEqual(session.peerDrain.inputs.count, 2)
    session.promoteDirect(ReviewCandidateSocket(), transport: URLSession(configuration: .ephemeral, delegate: nil, delegateQueue: nil),
      pairing: try Pairing(remembered: computer, secret: String(repeating: "s", count: 43)), computer: computer,
      welcome: ["playerId": "p1", "wire": 1, "handoff": true, "handoffDrain": "candidate-token", "peerDrain": true])
    let queued = peer.sentReliable.compactMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    XCTAssertTrue(queued.contains { $0["event"] as? String == "handoff-end" })
    // The peer accepted the fence into its queue, then failed before delivery.
    peer.isOpen = false
    session.sendInput(force: true)
    let events = old.sent.compactMap { message -> [String: Any]? in
      guard case let .string(text) = message else { return nil }
      return try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
    }
    let transfers = events.filter { ($0["payload"] as? [String: Any])?["transfer"] as? Bool == true }
    XCTAssertEqual(transfers.count, 1, "A failed queued fence must fall back to the retained socket")
    let boundary = try XCTUnwrap(transfers.first?["payload"] as? [String: Any])
    XCTAssertEqual(boundary["token"] as? String, "candidate-token")
    XCTAssertEqual(boundary["epoch"] as? String, session.peerDrain.epoch)
    XCTAssertEqual(boundary["revision"] as? Int, 2)
    let changes = events.filter { $0["event"] as? String == "peer-buttons" }.flatMap {
      ($0["payload"] as? [String: Any])?["buttons"] as? [[String: Any]] ?? []
    }
    XCTAssertEqual(changes.compactMap { $0["revision"] as? Int }, [1, 2])
    XCTAssertEqual(changes.compactMap { ($0["buttons"] as? [Double])?.first }, [1, 0])
    XCTAssertEqual(session.peerDrain.inputs.count, 2)
    session.closeRetiringRelay()
    XCTAssertTrue(peer.closed); XCTAssertTrue(session.peerDrain.inputs.isEmpty)
    let count = old.sent.count
    session.sendInput(force: true)
    XCTAssertEqual(old.sent.count, count)
  }

  @MainActor func testMissingFenceAcknowledgementRetriesOnlyUnacknowledgedSuffixUntilHandoff() throws {
    let computer = RememberedComputer(id: "sixth-timeout", name: "Review", os: "macOS", host: "127.0.0.1", port: 49639,
      path: "/ws", fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:49631", lastUsed: Date(),
      relayOrigin: "https://controller.plus", relayID: String(repeating: "r", count: 22))
    let session = ControllerSession(), old = RecordingDrainSocket(), peer = RecordingDrainPeer(route: "lan")
    session.computerID = computer.id; session.closed = false; session.ready = true
    session.pairing = try Pairing(remembered: computer, secret: String(repeating: "s", count: 43)).relayFallback()
    session.reviewInstallPeer(peer, old: old)
    defer { session.close(); ComputerStore.remove(computer.id) }
    session.controls.buttons[0] = 1; session.sendInput(force: true)
    session.controls.buttons[0] = 0; session.sendInput(force: true)
    session.promoteDirect(ReviewCandidateSocket(), transport: URLSession(configuration: .ephemeral, delegate: nil, delegateQueue: nil),
      pairing: try Pairing(remembered: computer, secret: String(repeating: "s", count: 43)), computer: computer,
      welcome: ["playerId": "p1", "wire": 1, "handoff": true, "handoffDrain": "candidate-token", "peerDrain": true])
    let now = ProcessInfo.processInfo.systemUptime * 1000
    old.sent.removeAll(); session.peerDrain.acknowledge(1)
    session.retryRetiringFence(at: 0)
    XCTAssertTrue(old.sent.isEmpty)
    session.retryRetiringFence(at: now + 251)
    let events = old.sent.compactMap { message -> [String: Any]? in
      guard case let .string(text) = message else { return nil }
      return try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
    }
    XCTAssertEqual(events.compactMap { $0["event"] as? String }, ["peer-buttons", "handoff-end"])
    let changes = try XCTUnwrap((events.first?["payload"] as? [String: Any])?["buttons"] as? [[String: Any]])
    XCTAssertEqual(changes.compactMap { $0["revision"] as? Int }, [2])
    let boundary = try XCTUnwrap(events.last?["payload"] as? [String: Any])
    XCTAssertEqual(boundary["revision"] as? Int, 2); XCTAssertEqual(boundary["transfer"] as? Bool, true)
    XCTAssertTrue(peer.isOpen); XCTAssertFalse(peer.closed)
    let count = old.sent.count
    session.retryRetiringFence(at: now + 252); XCTAssertEqual(old.sent.count, count)
    session.retryRetiringFence(at: now + 501); XCTAssertEqual(old.sent.count, count * 2)
    session.closeRetiringRelay()
    session.retryRetiringFence(at: now + 751, failed: true); XCTAssertEqual(old.sent.count, count * 2)
    XCTAssertTrue(peer.closed); XCTAssertTrue(session.peerDrain.inputs.isEmpty)
  }
}
