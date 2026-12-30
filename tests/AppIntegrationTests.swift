import UIKit
import CoreFoundation
import XCTest
@testable import ControllerPlus

private final class IntegrationSocket: SessionCandidate, @unchecked Sendable {
  var maximumMessageSize = 0
  var closeCode = URLSessionWebSocketTask.CloseCode.normalClosure
  var closeReason: Data?
  var closed = false, incoming = [String]()
  var sent = [URLSessionWebSocketTask.Message]()
  var opened: (@Sendable (SessionSocket) -> Void)?
  func resume() { opened?(self) }
  func send(_ message: URLSessionWebSocketTask.Message, completionHandler: @escaping @Sendable (Error?) -> Void) {
    if !closed { sent.append(message) }
    completionHandler(nil)
  }
  func cancel(with code: URLSessionWebSocketTask.CloseCode, reason: Data?) {
    closed = true; closeCode = code; closeReason = reason
  }
  func receive() async throws -> URLSessionWebSocketTask.Message {
    while !closed {
      if !incoming.isEmpty { return .string(incoming.removeFirst()) }
      try await Task.sleep(for: .milliseconds(1))
    }
    throw NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
  }
}

final class AppIntegrationTests: XCTestCase {
  @MainActor private final class Fixture {
    let session: ControllerSession
    let relay = IntegrationSocket(), candidate = IntegrationSocket()
    let peer = RecordingDrainPeer(route: "lan")
    let computer = RememberedComputer(id: "app-integration-" + UUID().uuidString,
      name: "Test computer", os: "macOS", host: "127.0.0.1", port: 49639, path: "/ws",
      fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:49631", lastUsed: Date(),
      relayOrigin: "https://controller.plus", relayID: String(repeating: "r", count: 22))
    init(_ session: ControllerSession) { self.session = session }
  }
  private let welcome = "{\"v\":1,\"type\":\"welcome\",\"role\":\"player\",\"playerId\":\"p1\",\"wire\":1,\"handoff\":true,\"peerDrain\":true,\"handoffDrain\":\"integration-fence\"}"

  @MainActor private func fixture(_ session: ControllerSession? = nil) throws -> Fixture {
    let f = Fixture(session ?? ControllerSession(observeNetwork: false, automaticHeartbeat: false))
    let s = f.session
    ComputerStore.save(f.computer, secret: String(repeating: "s", count: 43))
    s.pairing = try Pairing(remembered: f.computer, secret: String(repeating: "s", count: 43)).relayFallback()
    s.computerID = f.computer.id; s.clock = { 10_000 }
    s.closed = false; s.ready = true; s.wire = true; s.socket = f.relay
    s.peer = f.peer; s.inputOnPeer = true
    s.peerDrain.negotiated = true; s.peerDrain.acknowledge(0)
    s.receiveDesktopView(["kind": "remote", "playerId": "p1"])
    s.candidateFactory = { _, _, opened in f.candidate.opened = opened; return f.candidate }
    addTeardownBlock { @MainActor in s.close(); ComputerStore.remove(f.computer.id) }
    return f
  }
  @MainActor private func probe(_ f: Fixture) {
    f.session.directUpgrade.start(address: DirectAddress(host: "127.0.0.1", port: 49639)!, seat: "p1", now: 9)
    f.session.pollDirectUpgrade()
    XCTAssertEqual(f.session.connectionState, .probing)
    XCTAssertTrue(f.session.directUpgrade.candidateHelloSent)
  }
  @MainActor private func until(_ predicate: () -> Bool) async throws {
    for _ in 0..<200 {
      if predicate() { return }
      try await Task.sleep(for: .milliseconds(2))
    }
    XCTFail("Integration transition did not complete")
  }

  @MainActor func testGameGoneKeepsG2DuringProbeAndAuthenticatedPromotionEstablishesPresence() async throws {
    let saved = ControllerMode.saved; ControllerMode.saved = .remote
    defer { ControllerMode.saved = saved }
    let controller = GameViewController(); controller.loadViewIfNeeded()
    controller.view.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
    controller.render(["kind": "remote", "title": "Remote Rally"])
    let f = try fixture(controller.session), s = f.session
    s.controls.buttons[0] = 1; s.sendInput(force: true)
    probe(f)
    s.receiveRoomState(["room": ["host": false]])
    controller.view.layoutIfNeeded()
    let layout = controller.pad.layout
    XCTAssertEqual(s.issue?.code,"G2"); XCTAssertTrue(controller.pad.disconnects)
    s.receiveRoomState(["room": ["players": []]])
    XCTAssertEqual(s.issue?.code,"G2","Relay activity cannot establish game presence")
    f.candidate.incoming.append(welcome)
    try await until { s.connectionState == .draining }
    XCTAssertNotEqual(s.issue?.code, "G2"); XCTAssertEqual(s.linkStatus.light, .connected)
    XCTAssertFalse(controller.pad.disconnects)
    XCTAssertEqual(controller.pad.layout, layout)
    XCTAssertTrue(s.controls.buttons.allSatisfy { $0 == 0 })
    XCTAssertEqual(s.peerDrain.inputs.compactMap { $0.buttons.first }, [1, 0])
    XCTAssertFalse(f.peer.closed); XCTAssertFalse(f.relay.closed)
    s.receiveRoomState(["room": ["players": []]])
    XCTAssertEqual(s.hostPresent,true,"The new owner stays present without a host field")
    s.receiveRoomState(["room": ["host": true]])
    XCTAssertNotEqual(s.issue?.code, "G2"); XCTAssertFalse(controller.pad.disconnects)
  }

  @MainActor func testDisconnectDuringProbeAndDrainClosesEveryRouteAndRejectsLateWelcome() async throws {
    let saved = ControllerMode.saved; defer { ControllerMode.saved = saved }
    for mode in [ControllerMode.remote, .gamepad] {
      for draining in [false, true] {
        ControllerMode.saved = mode
        let controller = GameViewController(); controller.loadViewIfNeeded()
        controller.render(["kind": mode == .remote ? "remote" : "gamepad"])
        let f = try fixture(controller.session), s = f.session
        probe(f)
        if draining {
          f.candidate.incoming.append(welcome)
          try await until { s.connectionState == .draining }
        }
        let epoch = s.peerDrain.epoch
        s.receiveRoomState(["room": ["host": false]])
        if let remote = controller.pad.mirror as? RemoteView { remote.onDisconnect?() }
        else { var press = Controls(); press.buttons[8] = 1; controller.pad.onInput?(press) }
        XCTAssertEqual(s.connectionState, .stopped)
        XCTAssertTrue(f.relay.closed); XCTAssertTrue(f.candidate.closed); XCTAssertTrue(f.peer.closed)
        XCTAssertNil(s.directUpgrade.attempt); XCTAssertNil(s.retryTask)
        XCTAssertNotEqual(s.peerDrain.epoch, epoch); XCTAssertTrue(s.peerDrain.inputs.isEmpty)
        XCTAssertNil(s.hostPresent); XCTAssertNil(s.issue)
        XCTAssertEqual(controller.pad.player, "CONTROLLER+")
        let count = f.candidate.sent.count + f.relay.sent.count
        f.candidate.incoming.append(welcome)
        try await Task.sleep(for: .milliseconds(10))
        s.sendInput(force: true); s.retryRetiringFence(at: .infinity)
        XCTAssertEqual(s.connectionState, .stopped)
        XCTAssertEqual(f.candidate.sent.count + f.relay.sent.count, count)
      }
    }
  }

  @MainActor func testFailedUpgradeReplaysDeferredLossAsN3WithOneRetryAndNoHeldInput() throws {
    for watchdog in [false, true] {
      let f = try fixture(), s = f.session
      s.controls.buttons[0] = 1; s.sendInput(force: true)
      probe(f)
      let attempt = try XCTUnwrap(s.directUpgrade.attempt)
      if watchdog { s.connectionLost() }
      else { s.receiveFailed(NSError(domain: "integration", code: 1), closeCode: 4003, current: s.generation) }
      XCTAssertEqual(s.connectionState, .probing)
      s.failedDirectUpgrade(attempt)
      XCTAssertEqual(s.connectionState, .retrying)
      XCTAssertEqual(s.issue?.code, "N3"); XCTAssertTrue(s.issue?.summary.contains("attempt 2") == true)
      XCTAssertNotNil(s.retryTask)
      XCTAssertTrue(f.relay.closed); XCTAssertTrue(f.candidate.closed); XCTAssertTrue(f.peer.closed)
      XCTAssertTrue(s.controls.buttons.allSatisfy { $0 == 0 }); XCTAssertTrue(s.peerDrain.inputs.isEmpty)
      let retry = s.retryTask, generation = s.generation
      s.failedDirectUpgrade(attempt); s.pollDirectUpgrade()
      XCTAssertEqual(s.generation, generation); XCTAssertEqual(s.retryTask, retry)
    }
  }

  @MainActor func testWifiNotificationKeepsThePendingCandidateAndItsDeferredLoss() throws {
    let f = try fixture(), s = f.session
    probe(f)
    let attempt = try XCTUnwrap(s.directUpgrade.attempt)
    s.receiveFailed(NSError(domain: "integration", code: 1), closeCode: 4003, current: s.generation)
    s.startDirectUpgrade() // The same entry point used by the network observer.
    XCTAssertEqual(s.directUpgrade.attempt, attempt)
    XCTAssertTrue(s.directUpgrade.candidateHelloSent)
    s.failedDirectUpgrade(attempt)
    XCTAssertEqual(s.connectionState, .retrying)
    XCTAssertEqual(s.issue?.code, "N3")
    XCTAssertTrue(f.candidate.closed); XCTAssertTrue(f.relay.closed)
  }

  @MainActor func testExpiredJoinDeadlineCannotReplaceARetryOrResumeASuspendedConnection() throws {
    let f = try fixture(), s = f.session
    probe(f); s.connectionLost()
    s.failedDirectUpgrade(try XCTUnwrap(s.directUpgrade.attempt))
    let generation = s.generation, retry = s.retryTask
    s.clock = { 100_000 }
    s.tick()
    XCTAssertEqual(s.connectionState, .retrying)
    XCTAssertEqual(s.generation, generation); XCTAssertEqual(s.retryTask, retry)
    s.suspend()
    let suspendedGeneration = s.generation
    s.tick()
    XCTAssertEqual(s.connectionState, .suspended)
    XCTAssertEqual(s.generation, suspendedGeneration); XCTAssertNil(s.retryTask)
    XCTAssertTrue(f.relay.closed); XCTAssertTrue(f.candidate.closed); XCTAssertTrue(f.peer.closed)
  }

  @MainActor func testTerminalCandidateCloseKeepsTheNoticeAndPairingWithoutRetry() throws {
    for (code, reason, expected) in [(4003, "Removed", "J2"), (4004, "room closed", "J4"), (4005, "seat moved", "J6")] {
      let f = try fixture(), s = f.session
      probe(f)
      let attempt = try XCTUnwrap(s.directUpgrade.attempt)
      s.receiveFailed(NSError(domain: "integration", code: 1), closeCode: 4003, current: s.generation)
      s.candidateClosed(attempt, code: code, reason: reason)
      XCTAssertEqual(s.connectionState, .stopped); XCTAssertNil(s.retryTask)
      XCTAssertEqual(s.issue?.code, expected); XCTAssertNil(s.pairing)
      if expected == "J2" { XCTAssertNil(ComputerStore.secret(for: f.computer.id)) } else { XCTAssertNotNil(ComputerStore.secret(for: f.computer.id)) }
      XCTAssertTrue(f.candidate.closed); XCTAssertTrue(f.relay.closed); XCTAssertTrue(f.peer.closed)
      s.failedDirectUpgrade(attempt); XCTAssertEqual(s.issue?.code, expected)
    }
  }

  @MainActor func testPrivateScreenNeedsAFreshViewAfterAnUpgradeFailsIntoN3() async throws {
    let controller = GameViewController(); controller.loadViewIfNeeded()
    controller.view.frame = CGRect(x: 0, y: 0, width: 874, height: 402)
    let f = try fixture(controller.session), s = f.session
    let view: [String: Any] = ["kind": "surface", "surface": ["v": 1, "id": "private-integration",
      "root": ["type": "column", "children": [
        ["type": "lcd", "text": "POINTED"],
        ["type": "keys", "keys": [["id": "point", "label": "POINT", "event": "point"]]]]]]]
    controller.render(view); controller.view.layoutIfNeeded()
    func find(_ parent: UIView) -> GameSurfaceView? {
      if let surface = parent as? GameSurfaceView { return surface }
      return parent.subviews.compactMap(find).first
    }
    let surface = try XCTUnwrap(find(controller.view))
    let layout = try XCTUnwrap(surface.layout)
    XCTAssertFalse(surface.connectionSuspended)
    probe(f); s.connectionLost()
    s.failedDirectUpgrade(try XCTUnwrap(s.directUpgrade.attempt))
    XCTAssertEqual(s.issue?.code, "N3"); XCTAssertTrue(surface.connectionSuspended)
    XCTAssertEqual(surface.notice?.code, "N3")
    let resumed = IntegrationSocket()
    resumed.incoming = ["{\"v\":1,\"type\":\"welcome\",\"role\":\"player\",\"playerId\":\"p1\"}"]
    s.socketFactory = { _, _ in resumed }
    s.open(); try await until { s.ready }
    XCTAssertTrue(surface.connectionSuspended, "A welcome cannot restore stale private actions")
    let fresh = try JSONSerialization.data(withJSONObject: ["v": 1, "type": "view", "view": view])
    resumed.incoming.append(String(decoding: fresh, as: UTF8.self))
    try await until { !surface.connectionSuspended }
    XCTAssertEqual(surface.layout?.parts.map(\.rect), layout.parts.map(\.rect))
  }

  @MainActor func testRoomExpiryRetriesOnlyBeforeWelcome() async throws {
    for joined in [false, true] {
      let f = try fixture(), s = f.session, socket = IntegrationSocket()
      if joined { socket.incoming.append("{\"v\":1,\"type\":\"welcome\",\"role\":\"player\",\"playerId\":\"p1\"}") }
      socket.incoming.append("{\"v\":1,\"type\":\"error\",\"code\":\"room_expired\"}")
      s.socketFactory = { _, _ in socket }
      s.open()
      try await until { joined ? s.closed : s.connectionState == .retrying }
      XCTAssertEqual(s.issue?.code, joined ? "J4" : "N5")
      XCTAssertEqual(s.retryTask == nil, joined)
      XCTAssertTrue(socket.closed)
      XCTAssertNotNil(ComputerStore.secret(for: f.computer.id))
    }
  }

  @MainActor func testPinnedApprovalSurvivesTheLegacyDesktopPlaceholder() throws {
    let f = try fixture(), s = f.session
    let code = "482913"
    s.receiveApproval(["pairingCode":code])
    s.receiveDesktopView(["kind":"gamepad","title":"Test computer","completeControls":true,
      "labels":"standard","hint":"Waiting for Test computer to let you in.","desktop":true])
    XCTAssertEqual(s.issue?.code,"J1","A desktop placeholder cannot prove admission")
    XCTAssertTrue(s.issue?.text.contains(code) == true,"Keep the code on the LCD until admission")
    XCTAssertFalse(s.journal.text.contains(code))
  }

  @MainActor func testAuthenticatedDirectOwnerEstablishesPresenceWithoutAHostField() async throws {
    let f = try fixture(), s = f.session
    probe(f)
    s.receiveRoomState(["room":["host":false]])
    XCTAssertEqual(s.issue?.code,"G2")
    s.receiveRoomState(["room":["players":[["id":"p1","name":"QA","connected":true,"approved":true]]],"game":NSNull(),"tier":"local"])
    XCTAssertEqual(s.issue?.code,"G2","A relay state missing host must not invent recovery")
    f.candidate.incoming.append(welcome)
    try await until { s.connectionState == .draining }
    // Native desktop shape: room.players with approved, game:null, and no room.host.
    f.candidate.incoming.append("{\"v\":1,\"type\":\"state\",\"room\":{\"players\":[{\"id\":\"p1\",\"name\":\"QA\",\"connected\":true,\"approved\":true}]},\"game\":null,\"tier\":\"local\"}")
    s.closeRetiringRelay()
    XCTAssertEqual(s.hostPresent,true)
    XCTAssertNotEqual(s.issue?.code,"G2")
    XCTAssertEqual(s.linkStatus.light,.connected)
  }

  @MainActor func testApprovalAndItsMatchingCodeSurviveAFailedPinnedCandidate() throws {
    let f = try fixture(), s = f.session, code = "482913"
    s.receiveApproval(["pairingCode":code]); probe(f)
    s.failedDirectUpgrade(try XCTUnwrap(s.directUpgrade.attempt))
    XCTAssertEqual(s.issue?.code,"J1"); XCTAssertTrue(s.issue?.text.contains(code) == true)
    XCTAssertEqual(s.connectionState,.ready); XCTAssertFalse(f.relay.closed)
    XCTAssertFalse(s.journal.text.contains(code))
  }

  @MainActor func testOnlyThisPlayersBooleanApprovalAdmitsADesktopAndCodesStayOutOfReports() throws {
    let controller = GameViewController(); controller.loadViewIfNeeded()
    let f = try fixture(controller.session), s = f.session, code = "482913"
    let placeholder: [String: Any] = ["kind":"gamepad","desktop":true,"completeControls":true,
      "labels":"standard","hint":"Waiting for Test computer to let you in."]
    s.receiveApproval(["pairingCode":code]); s.receiveDesktopView(placeholder)
    for value: Any in [1,"true",NSNull()] {
      s.receiveRoomState(["room":["players":[["id":"p2","approved":true],["id":"p1","approved":value]]]])
      XCTAssertEqual(s.issue?.code,"J1")
    }
    // Start pending again, including the native desktop's actual player fields.
    s.receiveApproval(["pairingCode":code])
    s.receiveRoomState(["room":["id":"LOCAL","name":"Test computer","players":[
      ["id":"p1","name":"QA","connected":true,"approved":false,"systemAllowed":false,
       "gameKeysAllowed":false,"secure":true,"remote":false,"route":"local","controller":["kind":"gamepad"]]
    ]],"game":NSNull(),"tier":"local"])
    s.receiveDesktopView(placeholder)
    XCTAssertEqual(s.issue?.code,"J1"); XCTAssertTrue(s.issue?.text.contains(code) == true)
    XCTAssertFalse(s.journal.text.contains(code)); XCTAssertFalse(controller.problemReport().body.contains(code))
    s.receiveRoomState(["room":["players":[["id":"p1","approved":true]]]])
    s.receiveDesktopView(placeholder)
    XCTAssertNotEqual(s.issue?.code,"J1")
    s.receiveDesktopView(["kind":"gamepad","desktop":true])
    XCTAssertFalse(["J1","G1"].contains(s.issue?.code ?? ""),"Admission does not depend on motion-sensor availability")
    s.controls.buttons[0] = 1; s.sendInput(force:true)
    XCTAssertEqual(s.controls.buttons[0],1,"An admitted desktop accepts input immediately")
    s.receiveApproval(["pairingCode":code])
    s.receiveDesktopView(["kind":"gamepad","title":"Ordinary game"])
    XCTAssertNotEqual(s.issue?.code,"J1","Ordinary games retain playable-view admission")
  }

  @MainActor func testApprovalErrorSuspendsAndReleasesBeforeNotifyingTheRenderer() async throws {
    let controller = GameViewController(); controller.loadViewIfNeeded()
    controller.view.frame = CGRect(x:0,y:0,width:874,height:402)
    let f = try fixture(controller.session), s = f.session, socket = IntegrationSocket()
    socket.incoming = [welcome]
    s.socketFactory = { _,_ in socket }; s.open(); try await until { s.ready }
    s.receiveDesktopView(["kind":"keypad"])
    let view: [String: Any] = ["kind":"keypad","phase":"sync","title":"Signal Vault","text":"Hold together."]
    controller.render(view); controller.view.layoutIfNeeded()
    func find(_ parent: UIView) -> GameSurfaceView? { if let value = parent as? GameSurfaceView { return value }; return parent.subviews.compactMap(find).first }
    let surface = try XCTUnwrap(find(controller.view)), part = try XCTUnwrap(find(controller.view)?.layout?.parts.first { $0.node.type == "keys" })
    let key = try XCTUnwrap(SurfaceModel.keyGrid(part.node,part.rect).first)
    surface.beginTouch(1,at:CGPoint(x:key.rect.midX,y:key.rect.midY)); XCTAssertEqual(s.controls.buttons[0],1)
    var callbackStates = [Bool]()
    let update = s.onIssue
    s.onIssue = { issue in
      if issue?.code == "J1" { callbackStates.append(s.controls.buttons.allSatisfy { $0 == 0 }) }
      update?(issue)
    }
    socket.incoming.append("{\"v\":1,\"type\":\"error\",\"code\":\"waiting_approval\",\"pairingCode\":\"482913\"}")
    try await until { s.issue?.code == "J1" }
    XCTAssertEqual(callbackStates,[true]); XCTAssertTrue(surface.connectionSuspended)
    let count = socket.sent.count
    surface.beginTouch(2,at:CGPoint(x:key.rect.midX,y:key.rect.midY))
    XCTAssertEqual(socket.sent.count,count); XCTAssertTrue(s.controls.buttons.allSatisfy { $0 == 0 })
    s.receiveRoomState(["room":["players":[["id":"p1","approved":true]]]])
    XCTAssertTrue(surface.connectionSuspended)
    controller.render(view); XCTAssertFalse(surface.connectionSuspended)
  }

  @MainActor func testCandidateReceiveFailureForwardsTheTerminalCloseReason() async throws {
    for (code,reason,expected) in [(4003,"Removed","J2"),(4004,"room closed","J4"),(4005,"seat moved","J6")] {
      let f = try fixture(), s = f.session
      probe(f)
      f.candidate.closeCode = URLSessionWebSocketTask.CloseCode(rawValue:code)!
      f.candidate.closeReason = Data(reason.utf8); f.candidate.closed = true
      try await until { s.closed }
      XCTAssertEqual(s.issue?.code,expected); XCTAssertNil(s.retryTask)
      XCTAssertTrue(f.relay.closed); XCTAssertTrue(f.peer.closed)
      if expected == "J2" { XCTAssertNil(ComputerStore.secret(for:f.computer.id)) } else { XCTAssertNotNil(ComputerStore.secret(for:f.computer.id)) }
    }
  }

  func testFullRoomRecoveryTextAccountsForReservedSeats() {
    let text = "Ask the person running the game to remove a phone, or try again later."
    XCTAssertEqual(ConnectionIssue.make("J5").action,text)
    XCTAssertEqual(ConnectionIssue.make("J5").lcdText,"This game is full.\n"+text)
  }
}

// Local StoreKit Testing (tests/ControllerPlusStoreKit.storekit, synthetic prices): no Apple
// Account, credentials or store server. Brought in from the iPhone 1.13.1 StoreKit test
// (qa/storekit-ios). They run with the suite on any simulator build: BuildSupport/Simulator.entitlements
// marks the build for development, which local StoreKit requires. If local StoreKit does not
// accept its configuration, every test here stops before any product request (a rejected setup
// otherwise falls through to Apple's sandbox).
import StoreKit
import StoreKitTest

final class StoreKitPurchaseTests: XCTestCase {
  private var session: SKTestSession?
  override func tearDown() {
    session?.clearTransactions(); session?.resetToDefaultState(); session = nil
    MainActor.assumeIsolated { Purchases.previewOff = false }
    super.tearDown()
  }
  @MainActor private func startSession() async throws -> SKTestSession {
    continueAfterFailure = false
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("ControllerPlusStoreKit.storekit")
    let session = try SKTestSession(contentsOf: url)
    self.session = session
    session.resetToDefaultState()
    session.disableDialogs = true
    session.timeRate = .realTime
    session.clearTransactions()
    // A setup local StoreKit rejected does not keep its overrides: stop before any product request.
    try XCTSkipUnless(session.disableDialogs, "Local StoreKit did not accept its configuration (the simulator build is not marked for development)")
    try await session.setSimulatedError(nil, forAPI: .loadProducts)
    // Debug builds preview Pro; these tests buy it.
    Purchases.previewOff = true
    Analytics.shared.enabled = false
    XCTAssertFalse(Purchases.shared.preview)
    await Purchases.shared.restoreState()
    XCTAssertFalse(Purchases.shared.entitled)
    XCTAssertFalse(Purchases.shared.available)
    try await Purchases.shared.load()
    XCTAssertEqual(Purchases.shared.plans.count, 3)
    // The fixture's synthetic prices prove the products came from the local file, not a store. On a
    // new simulator Apple's sandbox answers the first test process with the real prices: this fails
    // there once, and passes in the process Xcode starts next.
    XCTAssertEqual(Purchases.shared.products[Purchases.monthlyID]?.price, Decimal(string: "2.49"))
    XCTAssertEqual(Purchases.shared.products[Purchases.annualID]?.price, Decimal(string: "19.49"))
    XCTAssertEqual(Purchases.shared.products[Purchases.lifetimeID]?.price, Decimal(string: "59.49"))
    return session
  }
  @MainActor private func eventually(_ message: String, timeout: Double = 10, _ check: () -> Bool) async throws {
    for _ in 0..<Int(timeout * 10) {
      if check() { return }
      try await Task.sleep(for: .milliseconds(100))
    }
    XCTFail(message)
  }
  @MainActor private func assertLocalVerified(_ productID: String) async {
    var found = false
    for await result in Transaction.currentEntitlements {
      guard case .verified(let tx) = result, tx.productID == productID else { continue }
      XCTAssertEqual(tx.environment, .xcode); XCTAssertNil(tx.revocationDate); found = true
    }
    XCTAssertTrue(found, "Expected a verified local StoreKit entitlement for \(productID)")
  }
  @MainActor private func key(_ id: String, in view: UIView) throws -> KeyButton {
    // The responsive page installs its keys in the appropriate column during layout.
    view.layoutIfNeeded()
    func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants($0) } }
    return try XCTUnwrap(descendants(view).first { $0.accessibilityIdentifier == id } as? KeyButton)
  }
  /// The console's gold key as VoiceOver and UI tests see it.
  @MainActor private func proKeyLabel(_ pad: ControllerPad) -> String? {
    (pad.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }.first { $0.accessibilityIdentifier == "get-pro" }?.accessibilityLabel
  }

  @MainActor func test01ProductsLoadWithPrices() async throws {
    _ = try await startSession()
    let p = Purchases.shared
    XCTAssertEqual(p.plans.map(\.id), Purchases.productIDs)
    XCTAssertEqual(p.products[Purchases.lifetimeID]?.type, .nonConsumable)
    for (id, unit) in [(Purchases.monthlyID, Product.SubscriptionPeriod.Unit.month), (Purchases.annualID, .year)] {
      let product = try XCTUnwrap(p.products[id])
      XCTAssertEqual(product.type, .autoRenewable)
      XCTAssertEqual(product.subscription?.subscriptionPeriod.unit, unit)
    }
    XCTAssertEqual(p.products[Purchases.monthlyID]?.subscription?.subscriptionGroupID, p.products[Purchases.annualID]?.subscription?.subscriptionGroupID)
    let page = ProView(frame: CGRect(x: 0, y: 0, width: 402, height: 874)); page.layoutIfNeeded()
    for card in page.planCards {
      let product = try XCTUnwrap(p.products[card.id])
      XCTAssertTrue((card.priceLabel.text ?? "").contains(product.displayPrice), "The screen's price comes from the store")
      XCTAssertTrue((card.accessibilityLabel ?? "").contains(product.displayPrice), "VoiceOver reads the full price")
    }
    // The chosen plan's own terms, with its store price, sit next to Get Pro.
    func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants($0) } }
    let terms = try XCTUnwrap(descendants(page).first { $0.accessibilityIdentifier == "pro-plan-terms" } as? UILabel)
    for card in page.planCards {
      card.sendActions(for: .touchUpInside); page.layoutIfNeeded()
      let product = try XCTUnwrap(p.products[card.id]), text = terms.text ?? ""
      if card.id == Purchases.lifetimeID { XCTAssertTrue(text.contains("for life"), text) }
      else { XCTAssertTrue(text.contains("Renews automatically") && text.contains(product.displayPrice), text) }
    }
  }
  /// A purchase reaching the app from the store (StoreKit's own sheet, another device, a
  /// restore) shows Pro on a page that is open. The page's own GET PRO key is driven by the UI
  /// tests (02, 08): a purchase it starts needs the foreground app's scene, which a unit-test host
  /// does not reliably give the purchase sheet.
  @MainActor func test02LifetimePurchaseShowsProOnTheOpenPage() async throws {
    let session = try await startSession()
    let page = ProView(frame: CGRect(x: 0, y: 0, width: 402, height: 874)), buy = try key("pro-buy", in: page)
    XCTAssertEqual(buy.title.text, "Get Pro")
    _ = try await session.buyProduct(identifier: Purchases.lifetimeID)
    try await eventually("The open page did not show the lifetime purchase") { Purchases.shared.entitled && buy.title.text == "Pro is active" }
    XCTAssertEqual(Purchases.shared.entitledProduct, Purchases.lifetimeID)
    XCTAssertTrue(page.planCards.allSatisfy(\.isHidden))
    func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0] + descendants($0) } }
    page.layoutIfNeeded()
    let thanks = try XCTUnwrap(descendants(page).first { $0.accessibilityIdentifier == "pro-active" } as? UILabel)
    XCTAssertFalse(thanks.isHidden); XCTAssertEqual(thanks.text, "Pro is active")
    XCTAssertFalse(buy.isEnabled)
    await assertLocalVerified(Purchases.lifetimeID)
  }
  @MainActor func test03RestoreIntoAFreshPurchasesInstance() async throws {
    let session = try await startSession()
    _ = try await session.buyProduct(identifier: Purchases.lifetimeID)
    try await eventually("The listener did not pick up the purchase") { Purchases.shared.entitled }
    // Cold launch must show the last verified plan before any store calls finish.
    let fresh = Purchases()
    XCTAssertTrue(fresh.entitled); XCTAssertTrue(fresh.available)
    XCTAssertEqual(fresh.entitledProduct, Purchases.lifetimeID)
    XCTAssertNil(fresh.proof, "Local presentation must not manufacture a relay credential")
    var repaints = 0, proofs = 0
    fresh.onChanged = { repaints += 1 }
    fresh.onProofChanged = { _ in proofs += 1 }
    try await fresh.restore()
    XCTAssertEqual(repaints, 0, "A matching store result should leave the live controller alone")
    XCTAssertEqual(proofs, 1)
    XCTAssertTrue(fresh.entitled); XCTAssertEqual(fresh.entitledProduct, Purchases.lifetimeID); XCTAssertNotNil(fresh.proof)
  }
  @MainActor func test04MonthlyExpiresAndRenews() async throws {
    let session = try await startSession()
    session.timeRate = .oneRenewalEveryTenSeconds
    _ = try await session.buyProduct(identifier: Purchases.monthlyID)
    try await eventually("The listener did not pick up the subscription") { Purchases.shared.entitled }
    XCTAssertEqual(Purchases.shared.entitledProduct, Purchases.monthlyID)
    let cold = Purchases()
    XCTAssertEqual(cold.entitledProduct, Purchases.monthlyID)
    XCTAssertTrue(cold.available); XCTAssertNil(cold.proof)
    // Let a short paid term actually end. Forcing expiry of a real-time product can
    // leave the simulator's currentEntitlements ahead of its local test store.
    let tx = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == Purchases.monthlyID })
    try session.disableAutoRenewForTransaction(identifier: tx.identifier)
    var published = false
    for _ in 0..<200 where !published {
      var live = false
      for await result in Transaction.currentEntitlements {
        if case .verified(let tx) = result, tx.productID == Purchases.monthlyID, tx.expirationDate.map({ $0 > Date() }) == true { live = true }
      }
      if live { try await Task.sleep(for: .milliseconds(100)) } else { published = true }
    }
    XCTAssertTrue(published)
    await Purchases.shared.restoreState()
    XCTAssertFalse(Purchases.shared.entitled); XCTAssertNil(Purchases.shared.proof)
    XCTAssertFalse(Purchases().available, "Verified expiry clears the next launch as well")
    _ = try await session.buyProduct(identifier: Purchases.monthlyID)
    try await eventually("Resubscribing did not bring Pro back") { Purchases.shared.entitled }
  }
  /// Scenario 5: a refund ends Pro on a Pro page that is open, without reopening it.
  @MainActor func test05RefundEndsProOnTheOpenPage() async throws {
    let session = try await startSession()
    let page = ProView(frame: CGRect(x: 0, y: 0, width: 402, height: 874)), buy = try key("pro-buy", in: page)
    _ = try await session.buyProduct(identifier: Purchases.lifetimeID)
    try await eventually("The open page did not show the purchase") { buy.title.text == "Pro is active" }
    let tx = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == Purchases.lifetimeID })
    try session.refundTransaction(identifier: tx.identifier)
    try await eventually("The refund did not end Pro") { !Purchases.shared.entitled }
    XCTAssertNil(Purchases.shared.proof)
    XCTAssertFalse(Purchases().available, "Refunded purchases must not survive a relaunch")
    try await eventually("The open page still says Pro is active after the refund", timeout: 2) { buy.title.text == "Get Pro" }
    XCTAssertFalse(page.planCards.contains(where: \.isHidden), "The plans are offered again")
  }
  /// Scenario 7: an Ask to Buy approval brings Pro to a Pro page that is open.
  @MainActor func test07AskToBuyApprovalShowsProOnTheOpenPage() async throws {
    let session = try await startSession()
    session.askToBuyEnabled = true
    let page = ProView(frame: CGRect(x: 0, y: 0, width: 402, height: 874)), buy = try key("pro-buy", in: page)
    let bought = try await Purchases.shared.buy(Purchases.lifetimeID)
    XCTAssertFalse(bought); XCTAssertFalse(Purchases.shared.entitled)
    XCTAssertEqual(buy.title.text, "Get Pro")
    let pending = try XCTUnwrap(session.allTransactions().first { $0.pendingAskToBuyConfirmation })
    try session.approveAskToBuyTransaction(identifier: pending.identifier)
    try await eventually("The approval did not grant Pro") { Purchases.shared.entitled }
    try await eventually("The open page still offers Get Pro after the approval", timeout: 2) { buy.title.text == "Pro is active" }
    await assertLocalVerified(Purchases.lifetimeID)
  }
  /// Scenario 8: the console's gold key follows Pro the moment it changes, both ways.
  @MainActor func test08TheConsoleProKeyFollowsPro() async throws {
    let session = try await startSession()
    let pad = ControllerPad(frame: CGRect(x: 0, y: 0, width: 874, height: 402))
    pad.console = true; pad.layoutIfNeeded()
    XCTAssertEqual(proKeyLabel(pad), "Get Pro")
    _ = try await session.buyProduct(identifier: Purchases.lifetimeID)
    try await eventually("The console's key still says Get Pro after the purchase", timeout: 12) { self.proKeyLabel(pad) == "Pro is active" }
    let tx = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == Purchases.lifetimeID })
    try session.refundTransaction(identifier: tx.identifier)
    try await eventually("The console's key still says Pro is active after the refund", timeout: 12) { self.proKeyLabel(pad) == "Get Pro" }
  }
}

final class ProLaunchTests: XCTestCase {
  @MainActor func testColdAccessOnlyAcceptsARecognizedCurrentPlan() throws {
    let name = "pro-launch-" + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let now = Date()
    func launch(_ product: String, _ expires: Date?) throws -> Purchases {
      let plan = Purchases.CachedPlan(product: product, expires: expires)
      defaults.set(try JSONEncoder().encode(plan), forKey: Purchases.cacheKey)
      return Purchases(defaults: defaults, now: now)
    }
    XCTAssertFalse(Purchases(defaults: defaults).entitled)
    XCTAssertTrue(Purchases(defaults: defaults).checkingSavedLook)
    for id in [Purchases.monthlyID, Purchases.annualID] {
      let cold = try launch(id, now.addingTimeInterval(120))
      XCTAssertTrue(cold.entitled)
      XCTAssertEqual(cold.entitledProduct, id)
      XCTAssertNil(cold.proof)
      XCTAssertFalse(try launch(id, now).entitled)
      XCTAssertFalse(try launch(id, now.addingTimeInterval(-1)).entitled)
      XCTAssertFalse(try launch(id, nil).entitled)
    }
    XCTAssertTrue(try launch(Purchases.lifetimeID, nil).entitled)
    XCTAssertFalse(try launch("unknown", nil).entitled)
    defaults.set(Data([1,2,3]), forKey: Purchases.cacheKey)
    XCTAssertFalse(Purchases(defaults: defaults).entitled)
    defaults.set(Data(), forKey: Purchases.cacheKey)
    XCTAssertFalse(Purchases(defaults: defaults).checkingSavedLook)
  }

  @MainActor func testFirstPaintAndReactivationKeepCustomColorsAndSparks() throws {
    let name = "pro-paint-" + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    let user = UserDefaults.standard
    let saved = ["controller-skin","controller-look","controller-pixel-fx"].map { ($0, user.object(forKey: $0)) }
    let preview = Purchases.previewOff
    defer {
      defaults.removePersistentDomain(forName: name)
      saved.forEach { user.set($0.1, forKey: $0.0) }
      Purchases.previewOff = preview
    }
    Purchases.previewOff = true
    let controller = GameViewController()
    let look = ControllerLook(body: "#9b5cff", buttons: "cobalt", screen: "paper", effect: "aurora")
    XCTAssertTrue(look.valid && look.needsPro)
    controller.lookStore.commit(look)
    user.set("stars", forKey: "controller-pixel-fx")
    let legacy = Purchases(defaults: defaults)
    controller.applySavedSkin(using: legacy)
    XCTAssertEqual(controller.pad.look, look)
    XCTAssertFalse(legacy.available, "An old saved finish cannot grant Pro")
    for paid in [true, false, true] {
      let store = Purchases.CachedPlan(product: Purchases.lifetimeID, expires: nil)
      let record = try JSONEncoder().encode(store)
      defaults.set(paid ? record : Data(), forKey: Purchases.cacheKey)
      let cold = Purchases(defaults: defaults)
      controller.applySavedSkin(using: cold)
      XCTAssertEqual(controller.pad.look, paid ? look : .matched("classic"))
      XCTAssertEqual(controller.pad.pixelFX, paid ? .stars : .off)
      XCTAssertEqual(controller.lookStore.committed, look)
      XCTAssertEqual(user.string(forKey: "controller-pixel-fx"), "stars")
      XCTAssertNil(cold.proof)
    }
    controller.session.close()
  }

  @MainActor func testCancelledCheckLeavesCachedAccessAndSoundChoiceIntact() async throws {
    let name = "pro-launch-" + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    let previous = UserDefaults.standard.object(forKey: "press.sound")
    defer {
      defaults.removePersistentDomain(forName: name)
      UserDefaults.standard.set(previous, forKey: "press.sound")
    }
    let plan = Purchases.CachedPlan(product: Purchases.lifetimeID, expires: nil)
    defaults.set(try JSONEncoder().encode(plan), forKey: Purchases.cacheKey)
    let access = Purchases(defaults: defaults)
    var changes = 0
    access.onChanged = { changes += 1 }
    let check = Task { @MainActor in await access.restoreState() }
    check.cancel()
    await check.value
    XCTAssertEqual(changes, 0)
    XCTAssertNil(access.proof)
    XCTAssertTrue(Purchases(defaults: defaults).entitled)
    PressFeedback.sound = .chime
    XCTAssertEqual(PressFeedback.effectiveSound(pro: false), .click)
    XCTAssertEqual(PressFeedback.effectiveSound(pro: true), .chime)
    XCTAssertEqual(PressFeedback.sound, .chime)
  }
}
