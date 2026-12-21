import XCTest
@testable import ControllerPlus

final class InputStreamTests: XCTestCase {
  @MainActor func testAnalogSweepToDesktopPeer() throws {
    let (session, _, peer, _) = try fixture()
    for radius in [84.0, 122, 126] {
      var previous = 0
      for percent in stride(from: 5, through: 95, by: 5) {
        let distance = radius * Double(percent) / 100
        let v = TouchStick.vector(CGPoint(x: distance, y: 0), center: .zero, radius: radius)
        session.controls.axes[0] = v.x
        session.sendInput(force: true)
        let frame = try XCTUnwrap(peer.sentInput.last)
        guard frame.count >= 10 else { return XCTFail("Missing stick bytes") }
        let raw = Int(frame[6])
        XCTAssertGreaterThan(raw, previous)
        XCTAssertLessThan(raw, 127)
        previous = raw
      }
      let diagonal = TouchStick.vector(CGPoint(x: -radius * 3, y: radius * 4), center: .zero, radius: radius)
      XCTAssertEqual(diagonal.x, -0.6, accuracy: 0.0001)
      XCTAssertEqual(diagonal.y, 0.8, accuracy: 0.0001)
      session.neutral()
      XCTAssertEqual((peer.sentInput.last?[3] ?? 1) & 1, 0)
    }
  }

  @MainActor private func fixture() throws -> (ControllerSession, RememberedComputer, RecordingDrainPeer, RecordingDrainSocket) {
    let computer = RememberedComputer(id: "input-stream-test", name: "Test", os: "macOS", host: "127.0.0.1", port: 49639,
      path: "/ws", fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:49631", lastUsed: Date(),
      relayOrigin: "https://controller.plus", relayID: String(repeating: "r", count: 22))
    ComputerStore.save(computer, secret: String(repeating: "s", count: 43))
    let session = ControllerSession(), peer = RecordingDrainPeer(route: "lan"), socket = RecordingDrainSocket()
    session.computerID = computer.id; session.closed = false; session.ready = true
    session.pairing = try Pairing(remembered: computer, secret: String(repeating: "s", count: 43)).relayFallback()
    session.reviewInstallPeer(peer, old: socket)
    addTeardownBlock { @MainActor in session.close(); ComputerStore.remove(computer.id) }
    return (session, computer, peer, socket)
  }

  @MainActor func testLiveHoldRefreshesButReleaseBecomesSilentWithoutNewButtonRevisions() async throws {
    let (session, _, peer, _) = try fixture()
    session.controls.axes[0] = 1; session.controls.buttons[0] = 1
    session.sendInput(force: true)
    let revision = session.peerDrain.revision, epoch = session.peerDrain.epoch
    let count = peer.sentInput.count
    try await Task.sleep(for: .milliseconds(550))
    XCTAssertGreaterThan(peer.sentInput.count, count, "Live holds refresh before the desktop's stale deadline")
    XCTAssertEqual(session.peerDrain.revision, revision)
    XCTAssertEqual(session.peerDrain.epoch, epoch)
    XCTAssertTrue(peer.sentInput.allSatisfy { $0[4] & 1 == 1 })
    session.neutral()
    XCTAssertEqual(session.peerDrain.revision, revision + 1)
    XCTAssertTrue(session.peerDrain.inputs.last?.buttons.allSatisfy { $0 == 0 } == true)
    XCTAssertEqual(peer.sentInput.last?[4], 0)
    try await Task.sleep(for: .milliseconds(550)) // Let the bounded release copies finish.
    let releasedCount = peer.sentInput.count
    try await Task.sleep(for: .milliseconds(550))
    XCTAssertEqual(peer.sentInput.count, releasedCount, "Released input cannot keep an old hold alive")
  }

  @MainActor func testSuspensionClearsHeldInputAndStopsRefreshingTheOldPeer() async throws {
    let (session, _, peer, socket) = try fixture()
    session.controls.axes[0] = 1; session.controls.buttons[0] = 1; session.sendInput(force: true)
    let epoch = session.peerDrain.epoch
    session.suspend()
    XCTAssertTrue(peer.closed); XCTAssertFalse(session.ready)
    XCTAssertTrue(session.controls.axes.allSatisfy { $0 == 0 })
    XCTAssertTrue(session.controls.buttons.allSatisfy { $0 == 0 })
    XCTAssertNotEqual(session.peerDrain.epoch, epoch)
    XCTAssertTrue(session.peerDrain.inputs.isEmpty); XCTAssertNil(session.peerDrain.last)
    let peerCount = peer.sentInput.count + peer.sentReliable.count, socketCount = socket.sent.count
    try await Task.sleep(for: .milliseconds(900))
    XCTAssertEqual(peer.sentInput.count + peer.sentReliable.count, peerCount)
    XCTAssertEqual(socket.sent.count, socketCount)
  }

  @MainActor func testNewConnectionResetsEpochAndAllowsLegacyTapBeforeNegotiation() throws {
    let (session, computer, peer, _) = try fixture()
    session.controls.buttons[0] = 1; session.sendInput(force: true)
    let epoch = session.peerDrain.epoch, revision = session.peerDrain.revision
    // Exercise real reconnect initialization against a closed loopback endpoint.
    session.pairing = try Pairing(remembered: computer, secret: String(repeating: "s", count: 43))
    session.open()
    XCTAssertTrue(peer.closed); XCTAssertFalse(session.inputOnPeer)
    XCTAssertNotEqual(session.peerDrain.epoch, epoch)
    XCTAssertEqual(session.peerDrain.revision, 0)
    XCTAssertFalse(session.peerDrain.negotiated); XCTAssertFalse(session.peerDrain.activated)
    XCTAssertTrue(session.peerDrain.inputs.isEmpty); XCTAssertNil(session.peerDrain.last)
    XCTAssertTrue(session.controls.buttons.allSatisfy { $0 == 0 })
    XCTAssertEqual(session.computerID, computer.id)
    session.receiveDesktopView(["peerInputAck": ["epoch": epoch, "revision": revision]])
    XCTAssertFalse(session.peerDrain.activated, "Old receipts cannot activate the new connection")
    let socket = RecordingDrainSocket()
    session.socket = socket; session.wire = true; session.ready = true
    session.controls.buttons[0] = 1; session.sendInput(force: true)
    session.controls.buttons[0] = 0; session.sendInput(force: true)
    let packets = socket.sent.compactMap { message -> Data? in
      if case let .data(bytes) = message { return bytes }; return nil
    }
    XCTAssertTrue(packets.contains { $0[4] & 1 == 1 })
    XCTAssertEqual(packets.last?[4], 0)
    XCTAssertTrue(session.peerDrain.inputs.isEmpty, "The new socket starts on the legacy contract")
  }
}
