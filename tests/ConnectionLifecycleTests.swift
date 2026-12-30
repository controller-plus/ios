import XCTest
@testable import ControllerPlus

private final class LifecycleSocket: SessionCandidate, @unchecked Sendable {
  var maximumMessageSize = 0
  var closeCode = URLSessionWebSocketTask.CloseCode.normalClosure
  var closed = false
  var incoming: [String] = []
  var sent: [URLSessionWebSocketTask.Message] = []
  var opened: (@Sendable (SessionSocket) -> Void)?
  func resume() { opened?(self) }
  func send(_ message: URLSessionWebSocketTask.Message, completionHandler: @escaping @Sendable (Error?) -> Void) {
    if !closed { sent.append(message) }
    completionHandler(nil)
  }
  func cancel(with code: URLSessionWebSocketTask.CloseCode, reason: Data?) { closed = true; closeCode = code }
  func receive() async throws -> URLSessionWebSocketTask.Message {
    while !closed {
      if !incoming.isEmpty { return .string(incoming.removeFirst()) }
      try await Task.sleep(for: .milliseconds(2))
    }
    throw NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
  }
  private var texts: [[String: Any]] {
    sent.compactMap { message in
      guard case let .string(text) = message else { return nil }
      return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
    }
  }
  var events: [[String: Any]] { texts.filter { $0["type"] as? String == "event" } }
  var hello: [String: Any]? { texts.first { $0["type"] as? String == "hello" } }
}

final class ConnectionLifecycleTests: XCTestCase {
  @MainActor private final class Trial: NegotiatingPeer {
    let id: String
    init(_ id: String) { self.id = id }
    var route: String? { isOpen ? "lan" : nil }
    var state: PeerLink.State = .connecting
    var isOpen: Bool { state == .open }
    var onSignal: (([String: Any]) -> Void)?
    var onInput: ((Data) -> Void)?
    var onControl: (([String: Any]) -> Void)?
    var onState: ((PeerLink.State) -> Void)?
    func start() {}
    func receive(_ data: [String: Any]) {}
    func sendInput(_ bytes: Data) -> Bool { isOpen }
    func sendReliable(_ bytes: Data) -> Bool { isOpen }
    func signal(_ value: PeerLink.State) { state = value; onState?(value) }
    func close(notify: Bool) { signal(.closed) }
  }

  @MainActor func testBrowserGameRecoveryKeepsTheRelayAndTheSeat() async throws {
    let s = ControllerSession(observeNetwork: false, automaticHeartbeat: false)
    let socket = LifecycleSocket()
    s.pairing = try Pairing("https://controller.plus/join#v=1&room=TEST&token=" + String(repeating:"t",count:24))
    s.socketFactory = { _, _ in socket }
    var peers: [Trial] = []
    s.peerFactory = { ice in
      XCTAssertTrue(ice.isEmpty)
      let trial = Trial("trial" + String(peers.count))
      peers.append(trial)
      return trial
    }
    var now = 10000.0
    s.clock = { now }
    s.closed = false
    s.open()
    defer { s.close() }
    socket.incoming = [#"{"v":1,"type":"welcome","role":"player","playerId":"p1","wire":1,"connection":{"route":"relay"},"peer":{"ice":[]}}"#]
    try await until { s.ready && peers.count == 1 }
    s.networkPathChanged("wifi", available:true)
    func advance(_ elapsed: Double) async throws {
      now += elapsed
      socket.incoming.append(#"{"v":1,"type":"ping","at":1}"#)
      try await until { socket.incoming.isEmpty }
      s.tick()
    }
    try await advance(7000)
    peers.first?.signal(.failed)
    socket.incoming.append(#"{"v":1,"type":"ice","iceServers":[]}"#)
    try await until { socket.incoming.isEmpty }
    try await advance(1999)
    XCTAssertEqual(peers.count, 1)
    try await advance(1)
    XCTAssertEqual(peers.count, 2)
    s.retryDirect()
    try await advance(2001)
    XCTAssertEqual(peers.count, 2)
    peers.last?.signal(.failed)
    try await advance(2500)
    XCTAssertEqual(peers.count, 2)
    s.networkPathChanged("cellular",available:true)
    s.networkPathChanged("wifi",available:true)
    try await advance(1)
    XCTAssertEqual(peers.count, 3)
    peers.last?.signal(.open)
    peers.first?.signal(.closed)
    socket.incoming.append(#"{"v":1,"type":"ice","iceServers":[{"urls":["turn:unused.example"]}]}"#)
    try await advance(1)
    XCTAssertTrue(s.inputOnPeer)
    XCTAssertFalse(s.canRetryDirect)
    XCTAssertEqual(peers.count, 3)
    peers.last?.signal(.interrupted)
    try await advance(3001)
    try await advance(2001)
    XCTAssertEqual(peers.count, 4)
    peers.last?.signal(.failed)
    try await advance(2001)
    s.retryDirect()
    try await advance(1)
    XCTAssertEqual(peers.count, 5)
    XCTAssertEqual(s.playerID, "p1")
    XCTAssertFalse(socket.closed)
    XCTAssertEqual(socket.sent.compactMap { if case .string(let line) = $0 { return line }; return nil }
      .filter { $0.contains("\"ice\"") }.count, 1)
    socket.incoming.append(#"{"v":1,"type":"peer","available":false}"#)
    try await advance(60000)
    XCTAssertFalse(s.canRetryDirect)
    XCTAssertEqual(peers.count, 5)
    socket.incoming.append(#"{"v":1,"type":"peer","ice":[]}"#)
    try await until { peers.count == 6 }
    s.suspend()
    now += 60000
    s.tick()
    XCTAssertFalse(s.canRetryDirect)
    XCTAssertEqual(peers.count, 6)
  }

  @MainActor private final class Fixture {
    let session = ControllerSession()
    let computer = RememberedComputer(id: "lifecycle-" + UUID().uuidString, name: "Review", os: "macOS", host: "127.0.0.1", port: 49639,
      path: "/ws", fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:49631", lastUsed: Date(),
      relayOrigin: "https://controller.plus", relayID: String(repeating: "r", count: 22))
    let peer = RecordingDrainPeer(route: "lan")
    var sockets: [LifecycleSocket] = [], candidates: [LifecycleSocket] = []
  }
  private let welcome = "{\"v\":1,\"type\":\"welcome\",\"role\":\"player\",\"playerId\":\"p1\",\"wire\":1,\"resume\":\"kept-seat\"}"
  private let promotedWelcome = "{\"v\":1,\"type\":\"welcome\",\"role\":\"player\",\"playerId\":\"p1\",\"wire\":1,\"resume\":\"direct-seat\",\"handoff\":true,\"handoffDrain\":\"lifecycle-token\",\"peerDrain\":true}"
  @MainActor private func until(_ condition: () -> Bool) async throws {
    for _ in 0..<200 { if condition() { return }; try await Task.sleep(for: .milliseconds(5)) }
    XCTFail("Lifecycle transition did not complete")
  }
  @MainActor private func fixture() throws -> Fixture {
    let f = Fixture(), s = f.session
    ComputerStore.save(f.computer, secret: String(repeating: "s", count: 43))
    s.computerID = f.computer.id
    s.pairing = try Pairing(remembered: f.computer, secret: String(repeating: "s", count: 43)).relayFallback()
    let welcome = welcome
    // Both factories intercept before URLSession creates any WebSocket task.
    s.socketFactory = { _, _ in
      let socket = LifecycleSocket(); socket.incoming = [welcome]
      f.sockets.append(socket); return socket
    }
    s.candidateFactory = { _, _, opened in
      let socket = LifecycleSocket(); socket.opened = opened
      f.sockets.append(socket); f.candidates.append(socket); return socket
    }
    addTeardownBlock { @MainActor in s.close(); ComputerStore.remove(f.computer.id) }
    return f
  }
  @MainActor private func start(_ f: Fixture) async throws {
    let s = f.session
    s.closed = false; s.open()
    try await until { s.ready }
    s.receiveDesktopView(["playerId": "p1"])
    s.peer = f.peer; s.inputOnPeer = true
    s.peerDrain.negotiated = true; s.peerDrain.acknowledge(0)
    s.controls.buttons[0] = 1; s.sendInput(force: true)
    s.controls.buttons[0] = 0; s.sendInput(force: true)
  }
  @MainActor private func probe(_ f: Fixture) throws -> LifecycleSocket {
    let s = f.session
    s.directUpgrade.start(address: DirectAddress(host: "127.0.0.1", port: 49639)!, seat: "p1", now: -1000)
    s.pollDirectUpgrade()
    return try XCTUnwrap(f.candidates.last)
  }

  @MainActor func testRepeatedUnknownRefusalIsLoggedOnceAndShownAgainAfterAnotherStatus() async throws {
    let f=try fixture(), s=f.session
    try await start(f)
    let socket=try XCTUnwrap(s.socket as? LifecycleSocket)
    var shown=[ConnectionIssue](), received=0
    s.onIssue={ if let issue=$0 { shown.append(issue) } }
    s.onFrame={ type,_ in if type == "error" { received += 1 } }
    let refusal="{\"v\":1,\"type\":\"error\",\"code\":\"text_unavailable\",\"message\":\"Typing is unavailable here.\"}"
    for n in 1...3 {
      if n == 3 { s.showIssue(.make("D3")) }
      socket.incoming.append(refusal)
      try await until { received == n }
      XCTAssertEqual(s.issue?.text,"Typing is unavailable here.")
      XCTAssertEqual(s.journal.steps.filter { $0.code == "C1" && $0.text == "Typing is unavailable here." }.count,1)
      XCTAssertTrue(s.ready);XCTAssertFalse(s.closed)
    }
    XCTAssertEqual(shown.map(\.code),["C1","D3","C1"])
  }

  @MainActor func testWalkWelcomeProbeFailurePromotionReceiptHandoffRetrySuspendResumeAndStop() async throws {
    let f = try fixture(), s = f.session
    var states = [s.connectionState]
    s.closed = false; s.open(); states.append(s.connectionState)
    try await until { s.ready }; states.append(s.connectionState)
    s.receiveDesktopView(["playerId": "p1"])
    s.peer = f.peer; s.inputOnPeer = true; s.peerDrain.negotiated = true; s.peerDrain.acknowledge(0)
    s.controls.buttons[0] = 1; s.sendInput(force: true)
    s.controls.buttons[0] = 0; s.sendInput(force: true)
    let epoch = s.peerDrain.epoch
    let first = try probe(f); states.append(s.connectionState)
    s.pollDirectUpgrade(); XCTAssertEqual(f.candidates.count, 1)
    let failed = try XCTUnwrap(s.directUpgrade.attempt)
    s.failedDirectUpgrade(failed); states.append(s.connectionState)
    XCTAssertTrue(first.closed); XCTAssertFalse(f.peer.closed); XCTAssertEqual(s.peerDrain.inputs.count, 2)
    first.incoming.append(promotedWelcome)
    s.directUpgrade.networkChanged(now: -1000)
    let second = try probe(f); states.append(s.connectionState)
    second.incoming.append(promotedWelcome)
    try await until { s.connectionState == .draining }; states.append(s.connectionState)
    XCTAssertFalse(f.peer.closed); XCTAssertEqual(s.peerDrain.epoch, epoch)
    s.receiveDesktopView(["peerInputAck": ["epoch": epoch, "revision": 1]])
    XCTAssertEqual(s.peerDrain.inputs.map(\.revision), [2])
    let old = try XCTUnwrap(f.sockets.first)
    old.sent.removeAll()
    s.retryRetiringFence(at: .infinity)
    XCTAssertEqual(old.events.compactMap { $0["event"] as? String }, ["peer-buttons", "handoff-end"])
    let changes = (old.events.first?["payload"] as? [String: Any])?["buttons"] as? [[String: Any]]
    XCTAssertEqual(changes?.compactMap { $0["revision"] as? Int }, [2])
    second.incoming.append("{\"v\":1,\"type\":\"handoff\"}")
    try await until { s.connectionState == .ready }; states.append(s.connectionState)
    XCTAssertTrue(old.closed); XCTAssertTrue(f.peer.closed); XCTAssertTrue(s.peerDrain.inputs.isEmpty)
    let afterAck = s.peerDrain.epoch
    s.closeRetiringRelay(); XCTAssertEqual(s.peerDrain.epoch, afterAck, "Duplicate handoff is inert")
    let departed = s.generation
    s.controls.buttons[0] = 1; s.sendInput(force: true)
    s.receiveFailed(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost), closeCode: 0, current: departed)
    states.append(s.connectionState)
    XCTAssertTrue(second.closed); XCTAssertTrue(s.controls.buttons.allSatisfy { $0 == 0 })
    s.receiveFailed(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost), closeCode: 4003, current: departed)
    XCTAssertEqual(s.connectionState, .retrying)
    s.suspend(); states.append(s.connectionState); XCTAssertNil(s.retryTask)
    s.resumeConnection(); states.append(s.connectionState)
    try await until { s.ready }; states.append(s.connectionState)
    s.receiveDesktopView(["peerInputAck": ["epoch": epoch, "revision": 2]])
    XCTAssertFalse(s.peerDrain.activated); XCTAssertEqual(s.peerDrain.revision, 0)
    s.close(); states.append(s.connectionState)
    XCTAssertTrue(f.sockets.allSatisfy(\.closed))
    let counts = f.sockets.map { $0.sent.count }
    try await Task.sleep(for: .milliseconds(500)); s.sendInput(force: true)
    XCTAssertEqual(f.sockets.map { $0.sent.count }, counts)
    XCTAssertEqual(states, [.stopped, .connecting, .ready, .probing, .ready, .probing, .draining, .ready, .retrying, .suspended, .connecting, .ready, .stopped])
  }

  @MainActor func testTerminalEventsDisposeReadyProbingAndDrainingConnections() async throws {
    let terminalErrors = ["invalid_resume", "unauthorized", "room_expired", "kicked", "moved", "room_full", "pairing_revoked", "secure_phone_required", "app_update_required"]
    for state in [ControllerSession.ConnectionState.ready, .probing, .draining] {
      for event in ["4001", "4003", "1009", "TLS", "identity"] + terminalErrors {
        if event == "identity", state == .draining { continue } // Direct sockets have no relay identity challenge.
        let f = try fixture(), s = f.session
        try await start(f)
        if state != .ready {
          let candidate = try probe(f)
          if state == .draining { candidate.incoming.append(promotedWelcome); try await until { s.connectionState == .draining } }
        }
        XCTAssertEqual(s.connectionState, state)
        s.controls.buttons[0] = 1; s.sendInput(force: true)
        let current = s.generation
        if let code = Int(event) {
          s.directUpgrade.stop() // An authoritative owner removal cancels takeover evidence.
          s.receiveFailed(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost), closeCode: code, current: current)
        } else if event == "TLS" {
          s.receiveFailed(NSError(domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted), closeCode: 0, current: current)
          if let attempt = s.directUpgrade.attempt { s.failedDirectUpgrade(attempt) }
        } else if event == "identity" {
          s.answerChallenge(["nonce": String(repeating: "n", count: 22), "proof": "wrong"])
        } else {
          let active = try XCTUnwrap(s.socket as? LifecycleSocket)
          active.incoming.append("{\"v\":1,\"type\":\"error\",\"code\":\"\(event)\"}")
          try await until { s.closed }
        }
        XCTAssertEqual(s.connectionState, .stopped, "\(state) / \(event)")
        XCTAssertTrue(f.peer.closed); XCTAssertTrue(f.sockets.allSatisfy(\.closed))
        XCTAssertTrue(s.peerDrain.inputs.isEmpty); XCTAssertNil(s.peerDrain.last)
        XCTAssertTrue(s.controls.buttons.allSatisfy { $0 == 0 }); XCTAssertFalse(s.wire)
        XCTAssertNil(s.retryTask)
        let counts = f.sockets.map { $0.sent.count }, peerCount = f.peer.sentInput.count + f.peer.sentReliable.count
        s.sendInput(force: true)
        XCTAssertEqual(f.sockets.map { $0.sent.count }, counts)
        XCTAssertEqual(f.peer.sentInput.count + f.peer.sentReliable.count, peerCount)
        s.close()
      }
    }
  }

  /// A seat is kept for five minutes. After a longer break the code is still good: the phone joins with it
  /// once more by itself, as a new player, and shows nothing of it.
  @MainActor func testAnExpiredSeatJoinsOnceMoreWithTheSameInvitation() async throws {
    let token = String(repeating: "t", count: 24), secret = String(repeating: "s", count: 43)
    let computer = RememberedComputer(id: "expired-" + UUID().uuidString, name: "Review", os: "macOS", host: "127.0.0.1", port: 49639,
      path: "/ws", fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:49631", lastUsed: Date())
    ComputerStore.save(computer, secret: secret)
    addTeardownBlock { @MainActor in ComputerStore.remove(computer.id) }
    let expired = #"{"v":1,"type":"error","code":"invalid_resume","message":"Scan the current game QR."}"#
    let invitations: [(what: String, start: (ControllerSession) throws -> Void)] = [
      ("a scanned game", { try $0.join("https://controller.plus/join#v=1&room=SEAT15&token=" + token, name: "Ada", method: "qr") }),
      ("a game on this Wi-Fi", { try $0.join("http://127.0.0.1:49581/#v=1&room=SEAT15&token=" + token, name: "Ada") }),
      ("a remembered computer", { try $0.connect(to: computer, name: "Ada") }),
    ]
    for (what, start) in invitations {
      let s = ControllerSession(observeNetwork: false, automaticHeartbeat: false)
      var sockets = [LifecycleSocket](), failures = [String]()
      // N6 and N3 say that the phone is connecting, G1 that it waits for the game.
      s.onIssue = { if let issue = $0, !["N6", "N3", "G1"].contains(issue.code) { failures.append(issue.code) } }
      s.socketFactory = { _, _ in let socket = LifecycleSocket(); sockets.append(socket); return socket }
      try start(s)
      let p = try XCTUnwrap(s.pairing), key = p.endpoint.absoluteString + "/" + p.room + "#" + (p.fingerprint ?? "system-trust")
      defer { s.close(); SeatStore.write(key, nil) }
      func resume(_ n: Int) -> String? { sockets[n].hello?["resume"] as? String }
      func welcome(_ n: Int, player: String, seat: String) async throws {
        sockets[n].incoming = [#"{"v":1,"type":"welcome","role":"player","playerId":"\#(player)","wire":1,"resume":"\#(seat)"}"#]
        try await until { s.ready }
      }
      try await welcome(0, player: "p1", seat: "first-seat")

      // The phone slept longer than the seat was kept.
      s.suspend(); s.resumeConnection()
      XCTAssertEqual(resume(1), "first-seat", what)
      sockets[1].incoming = [expired]
      try await until { sockets.count == 3 }
      XCTAssertTrue(sockets[1].closed, what)
      XCTAssertNil(resume(2), what)
      for part in ["room", "token"] { XCTAssertEqual(sockets[2].hello?[part] as? String, sockets[0].hello?[part] as? String, what) }
      XCTAssertEqual((sockets[2].hello?["pairing"] as? [String: String])?["id"], (sockets[0].hello?["pairing"] as? [String: String])?["id"], what)
      XCTAssertNil(SeatStore.read(key), what)
      try await welcome(2, player: "p4", seat: "second-seat")
      XCTAssertEqual(s.playerID, "p4", what)
      XCTAssertEqual(SeatStore.read(key), "second-seat", what)

      // Left, and joined again after a longer break: the same.
      s.close(); try start(s)
      XCTAssertEqual(resume(3), "second-seat", what)
      sockets[3].incoming = [expired]
      try await until { sockets.count == 5 }
      XCTAssertNil(resume(4), what)
      XCTAssertEqual(failures, [], what)
      XCTAssertEqual(s.journal.steps.filter { $0.text == "The saved seat expired. Joining again with the same code." }.count, 2, what)

      // Refused once more: that is the answer.
      sockets[4].incoming = [expired]
      try await until { s.closed }
      XCTAssertEqual(failures, ["S3"], what)
      try await Task.sleep(for: .milliseconds(50))
      XCTAssertEqual(sockets.count, 5, what)
    }
  }

  /// A relay that is updated closes every connection with 1012 and keeps the seats. The player reads that
  /// the phone is reconnecting, not that the game closed the connection.
  @MainActor func testAServerThatRestartsIsADroppedConnectionThatComesBack() async throws {
    let f = try fixture(), s = f.session
    try await start(f)
    s.directUpgrade.stop()
    s.receiveFailed(NSError(domain: NSPOSIXErrorDomain, code: 57), closeCode: 1012, current: s.generation, reason: "Server restarting")
    XCTAssertEqual(s.connectionState, .retrying)
    XCTAssertNotNil(s.retryTask)
    XCTAssertEqual(s.issue?.code, "N3")
    XCTAssertNotNil(s.pairing)
    s.close()
  }

  /// A handshake that is cut off reports NSURLErrorSecureConnectionFailed, a drop during play
  /// NSURLErrorNetworkConnectionLost. Neither says anything about the certificate.
  @MainActor func testASecureConnectionThatBreaksReconnectsOnTheSameSeat() async throws {
    for code in [NSURLErrorSecureConnectionFailed, NSURLErrorNetworkConnectionLost] {
      let f = try fixture(), s = f.session
      try await start(f)
      s.directUpgrade.stop()
      s.receiveFailed(NSError(domain: NSURLErrorDomain, code: code), closeCode: 0, current: s.generation)
      XCTAssertEqual(s.connectionState, .retrying, "\(code)")
      XCTAssertNotNil(s.retryTask)
      XCTAssertFalse(["L3", "L5"].contains(s.issue?.code ?? ""), "\(code): \(s.issue?.code ?? "-")")
      XCTAssertNotNil(s.pairing)
      s.close()
    }
  }

  /// The computer slept and there is no internet: once it is awake the phone finds it on the same
  /// Wi-Fi by itself, instead of asking controller.plus forever.
  @MainActor func testTheComputerOnThisWiFiIsTriedAgainWhenControllerPlusFails() async throws {
    let f = try fixture()
    let s = ControllerSession(observeNetwork: false, automaticHeartbeat: false)
    s.computerID = f.computer.id
    s.pairing = f.session.pairing
    var hosts: [String] = []
    s.socketFactory = { _, request in
      hosts.append(request.url?.host ?? "")
      let socket = LifecycleSocket(); f.sockets.append(socket); return socket
    }
    defer { s.close() }
    func fail() {
      s.receiveFailed(NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotConnectToHost), closeCode: 0, current: s.generation)
    }
    s.networkPathChanged("wifi", available: true)
    s.closed = false
    s.open()
    fail(); await s.retryTask?.value
    XCTAssertEqual(hosts, ["controller.plus", "controller.plus"], "One failure is not a reason to wait for the computer")
    fail(); await s.retryTask?.value
    XCTAssertEqual(hosts.last, "127.0.0.1")
    XCTAssertEqual(s.connectionState, .connecting)
    fail()
    XCTAssertEqual(hosts, ["controller.plus", "controller.plus", "127.0.0.1", "controller.plus"], "Not there: controller.plus at once")
    // On mobile data the computer's own address is out of reach.
    s.networkPathChanged("cellular", available: true)
    fail(); await s.retryTask?.value
    XCTAssertEqual(hosts.last, "controller.plus")
    XCTAssertEqual(hosts.count, 5)
  }
}
