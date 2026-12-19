import XCTest
@testable import ControllerPlus

final class DirectUpgradeTests: XCTestCase {
  private let address = DirectAddress(host: "192.168.1.20", port: 49632)!

  @MainActor func testRelayAliasDoesNotChooseTheComputersSeat() throws {
    let upgrade = DirectUpgrade()
    // The relay's p2 can represent the desktop's p1. Only desktop view metadata chooses it.
    upgrade.start(address: address, seat: nil, now: 0)
    let attempt = try XCTUnwrap(upgrade.due(now: 0.5))
    upgrade.update(address: address, seat: "p1", now: 0.6)
    XCTAssertFalse(upgrade.accept(attempt, seat: "p2"))
    XCTAssertTrue(upgrade.accept(attempt, seat: "p1"))
    // Older desktop views have no canonical id: its pinned, pairing-authenticated welcome
    // is authoritative, rather than the unrelated relay-room number.
    upgrade.start(address: address, seat: nil, now: 1)
    XCTAssertTrue(upgrade.accept(try XCTUnwrap(upgrade.due(now: 1.5)), seat: "p3"))
  }

  @MainActor func testStudioBroadcastBeforeWelcomeKeepsWaiting() {
    for type in ["state", "view", "desktop-status", "ping"] {
      XCTAssertEqual(DirectUpgrade.response(["v": 1, "type": type]), .waiting)
    }
    XCTAssertEqual(DirectUpgrade.response(["v": 1, "type": "welcome", "role": "player", "playerId": "p1"]), .welcome)
    XCTAssertEqual(DirectUpgrade.response(["v": 1, "type": "welcome", "role": "host"]), .rejected)
    XCTAssertEqual(DirectUpgrade.response(["v": 1, "type": "error", "code": "pairing_revoked"]), .rejected)
  }

  @MainActor func testInitialProbeAndBoundedBackoff() throws {
    let upgrade = DirectUpgrade()
    XCTAssertNil(upgrade.due(now: 1000), "games and unpaired sessions never start a plan")
    upgrade.start(address: address, seat: "p1", now: 0)
    XCTAssertNil(upgrade.due(now: 0.49))
    var now = 0.5
    for delay in [10.0, 30, 60, 120, 120] {
      let attempt = try XCTUnwrap(upgrade.due(now: now))
      XCTAssertEqual(attempt.deadline, now + 3)
      XCTAssertNil(upgrade.due(now: now + 1), "only one candidate at a time")
      upgrade.failed(attempt, now: now + 3)
      now += 3 + delay
      XCTAssertEqual(upgrade.nextAt, now)
      XCTAssertNil(upgrade.due(now: now - 0.01))
    }
    upgrade.stop()
    XCTAssertNil(upgrade.due(now: now + 1000))
  }
  @MainActor func testChangedAddressWakesProbeAndIgnoresStaleCallbacks() throws {
    let upgrade = DirectUpgrade()
    upgrade.start(address: address, seat: "p1", now: 0)
    let first = try XCTUnwrap(upgrade.due(now: 0.5))
    let changed = DirectAddress(host: "192.168.1.30", port: 49633)!
    upgrade.update(address: changed, now: 1)
    XCTAssertNil(upgrade.due(now: 2), "do not overlap the old probe")
    upgrade.failed(first, now: 3.5)
    let second = try XCTUnwrap(upgrade.due(now: 3.5))
    XCTAssertEqual(second.address, changed)
    XCTAssertFalse(upgrade.accept(first, seat: "p1"))
    upgrade.failed(first, now: 10)
    XCTAssertEqual(upgrade.attempt, second)
    XCTAssertFalse(upgrade.accept(second, seat: "p2"), "the welcome must keep the same seat")
    XCTAssertTrue(upgrade.accept(second, seat: "p1"))
    XCTAssertNil(upgrade.due(now: 10000))
    upgrade.start(address: address, seat: "p1", now: 20)
    let third = try XCTUnwrap(upgrade.due(now: 20.5))
    XCTAssertNotEqual(third.serial, first.serial)
    upgrade.update(address: address, now: 21)
    XCTAssertEqual(upgrade.attempt, third, "unchanged views do not restart scheduling")
  }
  @MainActor func testRelayCloseIsQuietOnSuccessAndReplayedOnFailure() throws {
    let upgrade = DirectUpgrade()
    var ends = 0
    upgrade.start(address: address, seat: "p1", now: 0)
    let candidate = try XCTUnwrap(upgrade.due(now: 0.5))
    XCTAssertTrue(upgrade.deferRelayEnd { ends += 1 })
    XCTAssertTrue(upgrade.deferRelayEnd { ends += 100 })
    XCTAssertTrue(upgrade.accept(candidate, seat: "p1"))
    XCTAssertEqual(ends, 0)
    upgrade.start(address: address, seat: "p1", now: 10)
    let failed = try XCTUnwrap(upgrade.due(now: 10.5))
    XCTAssertTrue(upgrade.deferRelayEnd { ends += 1 })
    upgrade.failed(failed, now: 13.5)
    XCTAssertEqual(ends, 1, "a real relay failure must not be hidden indefinitely")
    XCTAssertFalse(upgrade.deferRelayEnd { ends += 1 })
  }
  func testAddressHintsAreStrict() {
    XCTAssertEqual(DirectAddress(["host": "192.168.1.20", "port": 49632]), address)
    let badHints: [[String: Any]] = [
      ["host": "user@host", "port": 49632], ["host": "host/path", "port": 49632],
      ["host": "", "port": 49632], ["host": "host", "port": 0],
      ["host": "host", "port": 65536], ["host": "host", "port": 12.5],
      ["host": "host", "port": true], ["host": "host", "port": "49632"],
    ]
    for bad in badHints { XCTAssertNil(DirectAddress(bad)) }
  }
  @MainActor func testReleaseDuringSwitchIsReplayedOnceWithoutOldHeldCopies() async throws {
    let pacer = InputPacer(), upgrade = DirectUpgrade()
    defer { pacer.stop() }
    var direct = false, relayPackets: [Data] = [], directPackets: [Data] = []
    pacer.send = { bytes, _, _ in
      if direct { directPackets.append(bytes) } else { relayPackets.append(bytes) }
    }
    var controls = Controls(); controls.buttons[0] = 1
    pacer.update(controls)
    upgrade.start(address: address, seat: "p1", now: 0)
    let candidate = try XCTUnwrap(upgrade.due(now: 0.5))
    XCTAssertTrue(directPackets.isEmpty, "the candidate never carries input")
    controls.buttons[0] = 0; pacer.update(controls)
    XCTAssertEqual(relayPackets.last?[4], 0)
    XCTAssertTrue(upgrade.accept(candidate, seat: "p1"))
    direct = true
    pacer.replay(controls)
    XCTAssertEqual(directPackets.count, 1)
    XCTAssertEqual(directPackets[0][4], 0, "read current controls, not a handshake-time snapshot")
    let oldCount = relayPackets.count
    try await Task.sleep(for: .milliseconds(310))
    XCTAssertEqual(relayPackets.count, oldCount)
    XCTAssertEqual(directPackets.count, 1, "old release timers were cancelled at promotion")
  }
  @MainActor func testHoldAcrossSwitchReleasesOnlyOnTheNewRoute() {
    let pacer = InputPacer()
    defer { pacer.stop() }
    var direct = false, relayPackets: [Data] = [], directPackets: [Data] = []
    pacer.send = { bytes, _, _ in
      if direct { directPackets.append(bytes) } else { relayPackets.append(bytes) }
    }
    var controls = Controls(); controls.buttons[0] = 1
    pacer.update(controls)
    direct = true
    pacer.replay(controls)
    XCTAssertEqual(directPackets.count, 1)
    XCTAssertEqual(directPackets[0][4], 1)
    controls.buttons[0] = 0; pacer.update(controls)
    XCTAssertEqual(directPackets.count, 2)
    XCTAssertEqual(directPackets.last?[4], 0)
    XCTAssertEqual(relayPackets.count, 1)
  }
}

final class SessionHandoffTests: XCTestCase {
  @MainActor private func session() throws -> ControllerSession {
    let c = RememberedComputer(id: "handoff-regression", name: "Test", os: "macOS",
      host: "127.0.0.1", port: 49639, path: "/ws", fingerprint: String(repeating: "a", count: 64),
      origin: "http://127.0.0.1:49631", lastUsed: Date(),
      relayOrigin: "https://controller.plus", relayID: String(repeating: "r", count: 22))
    ComputerStore.save(c, secret: String(repeating: "s", count: 43))
    let s = ControllerSession()
    // No open(): these tests drive the real session handlers without a network connection.
    s.pairing = try Pairing(remembered: c, secret: String(repeating: "s", count: 43)).relayFallback()
    s.computerID = c.id; s.closed = false; s.ready = true; s.generation = 7
    addTeardownBlock { @MainActor in s.close(); ComputerStore.remove(c.id) }
    return s
  }
  @MainActor func testFailedCandidateAfterRelayTakeoverReconnectsWithPairing() throws {
    let s = try session()
    var statuses: [String] = []; s.onStatus = { shown, _ in statuses.append(shown) }
    s.directUpgrade.start(address: DirectAddress(host: "127.0.0.1", port: 49639)!, seat: "p1", now: 0)
    let attempt = try XCTUnwrap(s.directUpgrade.due(now: 0.5))
    s.directUpgrade.sentHello(attempt)
    s.receiveFailed(NSError(domain: "handoff", code: 1), closeCode: 4003, current: 7)
    XCTAssertTrue(s.ready)
    s.failedDirectUpgrade(attempt)
    XCTAssertFalse(s.closed)
    XCTAssertFalse(s.ready)
    XCTAssertTrue(statuses.last?.contains("N3") == true)
    XCTAssertTrue(statuses.last?.contains("attempt 2") == true)
    XCTAssertNotNil(s.pairing?.credential)
    XCTAssertNotNil(ComputerStore.secret(for: "handoff-regression"))
  }
  @MainActor func testRepeatedLegacyHandoffsKeepBackoffAcrossPairedRecovery() throws {
    let s = try session()
    var delays: [Double] = []
    for expected in [0.5, 10.0, 30.0] {
      s.ready = true
      let before = ProcessInfo.processInfo.systemUptime
      s.startDirectUpgrade()
      let delay = s.directUpgrade.nextAt - before
      delays.append(delay)
      XCTAssertEqual(delay, expected, accuracy: 0.1)
      let candidate = try XCTUnwrap(s.directUpgrade.due(now: s.directUpgrade.nextAt))
      s.directUpgrade.sentHello(candidate)
      s.receiveFailed(NSError(domain: "legacy-takeover", code: 1), closeCode: 4003, current: s.generation)
      s.failedDirectUpgrade(candidate)
      XCTAssertFalse(s.closed)
      XCTAssertFalse(s.ready)
      let relay = s.pairing
      let computer = try XCTUnwrap(ComputerStore.all().first { $0.id == "handoff-regression" })
      s.pairing = try Pairing(remembered: computer, secret: String(repeating: "s", count: 43))
      s.open() // Exercise recovery initialization against a closed loopback port.
      s.pairing = relay
    }
    print("IOS_DESTRUCTIVE_HANDOFF_RETRY_SECONDS \(delays)")
  }
  @MainActor func testOwnerRemovalDuringProbeStaysTerminal() throws {
    let s = try session()
    s.directUpgrade.start(address: DirectAddress(host: "127.0.0.1", port: 49639)!, seat: "p1", now: 0)
    _ = s.directUpgrade.due(now: 0.5)
    s.receiveDesktopView(["kind": "gamepad", "desktop": true, "ended": "removed"])
    XCTAssertTrue(s.closed)
    XCTAssertNil(s.directUpgrade.attempt)
  }
  @MainActor func testClosedRoomDuringProbeStopsRetryAndRetainsPairing() throws {
    let s = try session()
    s.directUpgrade.start(address: DirectAddress(host: "127.0.0.1", port: 49639)!, seat: "p1", now: 0)
    _ = s.directUpgrade.due(now: 0.5)
    s.receiveDesktopView(["kind":"gamepad", "ended":"closed", "notice":["code":"J4", "text":"The game closed.", "level":"warning"]])
    XCTAssertTrue(s.closed); XCTAssertNil(s.directUpgrade.attempt)
    XCTAssertEqual(s.issue?.code, "J4")
    XCTAssertNotNil(ComputerStore.secret(for:"handoff-regression"))
  }
  @MainActor func testOwnerClosesCandidateAfterRelayTakeoverStaysTerminal() throws {
    let s = try session()
    s.directUpgrade.start(address: DirectAddress(host: "127.0.0.1", port: 49639)!, seat: "p1", now: 0)
    let attempt = try XCTUnwrap(s.directUpgrade.due(now: 0.5))
    s.directUpgrade.sentHello(attempt)
    s.receiveFailed(NSError(domain: "handoff", code: 1), closeCode: 4003, current: 7)
    s.candidateClosed(attempt, code: 4003)
    XCTAssertTrue(s.closed)
    XCTAssertNil(s.directUpgrade.attempt)
  }
  @MainActor func testRevocationDuringProbeStaysTerminalAndForgetsPairing() throws {
    let s = try session()
    s.directUpgrade.start(address: DirectAddress(host: "127.0.0.1", port: 49639)!, seat: "p1", now: 0)
    _ = s.directUpgrade.due(now: 0.5)
    s.receiveDesktopView(["kind": "gamepad", "desktop": true, "ended": "pairing_revoked"])
    XCTAssertTrue(s.closed)
    XCTAssertNil(ComputerStore.secret(for: "handoff-regression"))
  }
  @MainActor func testRemovalOutsideHandoffStaysTerminal() throws {
    let s = try session()
    s.receiveFailed(NSError(domain: "removal", code: 1), closeCode: 4003, current: 7)
    XCTAssertTrue(s.closed)
  }
  @MainActor func testNewConnectionDropsPreviousSeatExpectationForLegacyDesktop() throws {
    let s = try session()
    let relay = s.pairing
    let c = try XCTUnwrap(ComputerStore.all().first { $0.id == "handoff-regression" })
    s.pairing = try Pairing(remembered: c, secret: String(repeating: "s", count: 43))
    s.directSeatHint = "p1"
    s.open() // Only the deliberately closed localhost port; close before callbacks run.
    s.pairing = relay; s.ready = true
    s.receiveDesktopView(["kind": "gamepad"])
    s.startDirectUpgrade()
    let attempt = try XCTUnwrap(s.directUpgrade.due(now: ProcessInfo.processInfo.systemUptime + 1))
    XCTAssertTrue(s.directUpgrade.accept(attempt, seat: "p2"))
  }
  @MainActor func testCurrentRelayMetadataStillFencesWrongSeat() throws {
    let s = try session()
    s.receiveDesktopView(["kind": "gamepad", "playerId": "p2"])
    s.startDirectUpgrade()
    let attempt = try XCTUnwrap(s.directUpgrade.due(now: ProcessInfo.processInfo.systemUptime + 1))
    XCTAssertFalse(s.directUpgrade.accept(attempt, seat: "p1"))
    XCTAssertTrue(s.directUpgrade.accept(attempt, seat: "p2"))
  }
}
