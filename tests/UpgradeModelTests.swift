import XCTest
@testable import ControllerPlus

private final class ModelSocket: SessionCandidate, @unchecked Sendable {
  var maximumMessageSize = 0, closeCode = URLSessionWebSocketTask.CloseCode.normalClosure
  var closed = false, incoming: [String] = [], frames: [Any] = []
  var opened: (@Sendable (SessionSocket) -> Void)?
  let output: (Any) -> Void
  init(_ output: @escaping (Any) -> Void) { self.output = output }
  func resume() { opened?(self) }
  func send(_ message: URLSessionWebSocketTask.Message, completionHandler: @escaping @Sendable (Error?) -> Void) {
    guard !closed else { completionHandler(NSError(domain: "model", code: 1)); return }
    switch message {
    case .data(let bytes): frames.append(bytes); output(bytes)
    case .string(let text): frames.append(text); output(text)
    @unknown default: break
    }
    completionHandler(nil)
  }
  func cancel(with code: URLSessionWebSocketTask.CloseCode, reason: Data?) { closed = true; closeCode = code }
  func receive() async throws -> URLSessionWebSocketTask.Message {
    while !closed {
      if !incoming.isEmpty { return .string(incoming.removeFirst()) }
      try await Task.sleep(for: .milliseconds(1))
    }
    throw NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
  }
}
@MainActor private final class ModelPeer: SessionPeer {
  let id = "model-peer", route: String? = "lan"
  var closed = false, fail = false, failControl = false
  var signals = 0, failedReliable = 0
  var isOpen: Bool { !closed }
  let output: (Any) -> Void
  init(_ output: @escaping (Any) -> Void) { self.output = output }
  func receive(_ data: [String: Any]) { signals += 1 }
  func sendInput(_ data: Data) -> Bool { if closed || fail { return false }; output(data); return true }
  func sendReliable(_ data: Data) -> Bool {
    if closed { return false }; if failControl { failedReliable += 1; return false }; output(data.first == 123 ? String(decoding: data, as: UTF8.self) as Any : data as Any); return true
  }
  func close(notify: Bool) { closed = true }
}

final class UpgradeModelTests: XCTestCase {
  private struct Random {
    var x: UInt32
    mutating func next(_ n: Int) -> Int { x ^= x << 13; x ^= x >> 17; x ^= x << 5; return Int(x % UInt32(n)) }
  }
  @MainActor private final class Clock {
    var now = 10.0
    var queued: [(Double, DispatchWorkItem)] = []
    func advance(_ seconds: Double) {
      let end = now + seconds
      while true {
        queued.removeAll { $0.1.isCancelled }
        guard let index = queued.indices.min(by: { queued[$0].0 < queued[$1].0 }), queued[index].0 <= end else { break }
        let (at, work) = queued.remove(at: index); now = at; work.perform()
      }
      now = end
    }
  }
  private struct Packet {
    var connection: Int, order: Int, mask: Int, axis: Double, at: Double
  }
  private enum Failure: Error { case invariant(String) }
  @MainActor private func require(_ condition: Bool, _ text: String) throws { if !condition { throw Failure.invariant(text) } }
  @MainActor private func until(_ condition: () -> Bool) async throws {
    for _ in 0..<200 { if condition() { return }; try await Task.sleep(for: .milliseconds(1)) }
    throw Failure.invariant("connection transition did not complete")
  }
  @MainActor func testManualHeartbeatUsesTheInjectedWatchdogClock() async throws {
    let s = ControllerSession(observeNetwork: false, automaticHeartbeat: false)
    defer { s.close() }
    var now = 10_000.0
    s.clock = { now }
    s.pairing = try Pairing("http://127.0.0.1:49639/#v=1&room=MODEL&token=" + String(repeating: "t", count: 32))
    s.socketFactory = { _, _ in
      let socket = ModelSocket { _ in }
      socket.incoming = ["{\"v\":1,\"type\":\"welcome\",\"role\":\"player\",\"playerId\":\"p1\",\"wire\":1}"]
      return socket
    }
    s.closed = false; s.open(); try await until { s.ready }
    s.tick()
    XCTAssertTrue(s.ready, "Wall uptime must not expire a fresh simulated connection")
    now += 6501
    s.tick()
    XCTAssertEqual(s.connectionState, .retrying, "Simulated silence must expire on the same clock")
  }
  /// The real session/pacer/journal emit packets into a delayed recording
  /// receiver. Heartbeats run only at the explicit, simulated boundaries below.
  /// No network, audio, device input or real-time pacer/heartbeat timers.
  @MainActor func testThreeThousandSeededRunsPreserveDeliveryJournalAndConnectionOwnership() async throws {
    let selected = ProcessInfo.processInfo.environment["UPGRADE_SEED"].flatMap(Int.init)
    let computer = RememberedComputer(id: "upgrade-model", name: "Test", os: "macOS", host: "127.0.0.1", port: 49639,
      path: "/ws", fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:49631", lastUsed: Date(),
      relayOrigin: "https://controller.plus", relayID: String(repeating: "r", count: 22))
    ComputerStore.save(computer, secret: String(repeating: "s", count: 43))
    defer { ComputerStore.remove(computer.id) }
    let s = ControllerSession(observeNetwork: false, automaticHeartbeat: false)
    for seed in selected.map({ $0...$0 }) ?? 1...3000 {
      var rng = Random(x: UInt32(seed)), trace: [String] = []
      let clock = Clock(), journal = s.peerDrain, pacer = s.pacer
      pacer.clock = { clock.now }; pacer.schedule = { delay, work in clock.queued.append((clock.now + delay, work)) }
      s.clock = { clock.now * 1000 }
      var sockets: [ModelSocket] = [], peers: [ModelPeer] = [], candidate: ModelSocket?
      var connection = 0, live = false, remote = true, serial = 0, acknowledged = 0, lastMask: Int?
      var history: [Int] = [], identities: [Int: Packet] = [:], network: [Packet] = [], wireCopies: [Int:Data] = [:], wireAxes: [Int:[Double]] = [:], wireButtons: [Int:[Double]] = [:]
      var delivered: Packet?, sinkMask = 0, sinkAt = -Double.infinity, snapshotCount = 0
      var outputError: String?
      var receiverRevision = 0, received: [Int] = [], receivedValues: [[Double]] = []
      var lastButtons: [Double]?, historyValues: [[Double]] = []
      func output(_ raw: Any) {
        let bytes = raw as? Data
        let json = (raw as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        var packet: Packet?
        if let json, json["type"] as? String == "event", ["peer-buttons", "handoff-end"].contains(json["event"] as? String ?? ""),
          let payload = json["payload"] as? [String: Any], let epoch = payload["epoch"] as? String {
          if epoch != journal.epoch { outputError = "event epoch changed" }
          if let target = payload["revision"] as? Int, let entries = payload["buttons"] as? [[String: Any]] {
            if target > history.count { outputError = "event claimed a future revision" }
            for entry in entries {
              guard let r = entry["revision"] as? Int, r > 0, r <= historyValues.count,
                let values = entry["buttons"] as? [Double], values == historyValues[r-1]
              else { outputError = "serialized record changed its identified buttons"; continue }
              if r > receiverRevision {
                if r != receiverRevision + 1 { outputError = "reliable output omitted a predecessor" }
                receiverRevision = r; received.append(values.enumerated().reduce(0) { $0 | ($1.element >= 0.5 ? 1 << $1.offset : 0) }); receivedValues.append(values); sinkMask = received.last!; sinkAt = clock.now
              }
            }
            if target > receiverRevision { outputError = "event omitted its claimed suffix" }
          } else { outputError = "event omitted revision or records" }
        }
        if let bytes, bytes.first == 1 {
          let seq = Int(bytes[1]) | Int(bytes[2]) << 8
          if let expected = identities[seq] {
            if wireCopies[seq] != bytes { outputError = "binary transport changed packet contents" }
            let mask = Int(bytes[4]) | Int(bytes[5]) << 8
            let axis = bytes[3] & 1 != 0 ? Double(Int8(bitPattern: bytes[6])) / 127 : 0
            if mask != expected.mask || axis != expected.axis { outputError = "binary copy changed the identified packet" }
            packet = Packet(connection: expected.connection, order: expected.order, mask: mask, axis: axis, at: clock.now)
          } else { outputError = "unidentified binary packet" }
        } else if let json, json["type"] as? String == "input" {
          if let seq = json["inputSeq"] as? Int, let expected = identities[seq],
            let buttons = json["buttons"] as? [Double], let axes = json["axes"] as? [Double] {
            if wireAxes[seq] != axes || wireButtons[seq] != buttons { outputError = "JSON is not this packet's exact decoded wire state" }
            if wireCopies[seq] != Wire.encodeInput(Controls(axes:axes,buttons:buttons),seq:UInt16(seq)) { outputError = "JSON changed the common wire identity" }
            let mask = buttons.enumerated().reduce(0) { $0 | ($1.element >= 0.5 ? 1 << $1.offset : 0) }
            if json["inputEpoch"] as? String != journal.epoch || mask != expected.mask || abs(axes[0] - expected.axis) > 1 / 127.0 {
              outputError = "JSON copy changed the identified packet"
            }
            packet = Packet(connection: expected.connection, order: expected.order, mask: mask, axis: axes[0], at: clock.now)
          } else { outputError = "JSON copy omitted packet identity" }
        }
        if var packet {
          snapshotCount += 1
          if rng.next(5) != 0 { packet.at = clock.now + Double(rng.next(700)) / 1000; network.append(packet) }
          if rng.next(7) == 0 { packet.at = clock.now + Double(rng.next(700)) / 1000; network.append(packet) }
        }
      }
      s.socketFactory = { _, _ in
        let socket = ModelSocket(output); socket.incoming = ["{\"v\":1,\"type\":\"welcome\",\"role\":\"player\",\"playerId\":\"p1\",\"wire\":1}"]
        sockets.append(socket); return socket
      }
      s.candidateFactory = { _, _, opened in
        let socket = ModelSocket(output); socket.opened = opened; sockets.append(socket); candidate = socket; return socket
      }
      pacer.send = { bytes, isRepeat, edge in
        let seq = Int(bytes[1]) | Int(bytes[2]) << 8, mask = Int(bytes[4]) | Int(bytes[5]) << 8
        if !isRepeat || identities[seq]?.connection != connection { serial += 1 }
        wireCopies[seq] = bytes
        identities[seq] = Packet(connection: connection, order: serial, mask: mask,
          axis: bytes[3] & 1 != 0 ? Double(Int8(bitPattern: bytes[6])) / 127 : 0, at: clock.now)
        var values = (0..<16).map { mask & (1 << $0) == 0 ? 0.0 : 1.0 }
        if bytes[3] & 2 != 0 {
          let offset = 6 + (bytes[3] & 1 != 0 ? 4 : 0)
          values[6] = Double(bytes[offset]) / 255; values[7] = Double(bytes[offset+1]) / 255
        }
        wireAxes[seq] = (0..<4).map { bytes[3] & 1 != 0 ? Double(Int8(bitPattern:bytes[6+$0]))/127 : 0 }; wireButtons[seq] = values
        if live && remote && values != lastButtons { history.append(mask); historyValues.append(values); lastButtons = values; lastMask = mask }
        s.sendBytes(bytes, isRepeat: isRepeat, edge: edge)
      }
      func start() async throws {
        remote = true; live = true; connection += 1; acknowledged = 0; history = []; historyValues = []; lastButtons = nil; receiverRevision = 0; received = []; receivedValues = []; lastMask = nil; identities = [:]; wireCopies = [:]; wireAxes = [:]; wireButtons = [:]; delivered = nil; sinkMask = 0; sinkAt = -Double.infinity
        s.pairing = try Pairing(remembered: computer, secret: String(repeating: "s", count: 43)).relayFallback()
        let oldEpoch=journal.epoch
        s.computerID = computer.id; s.closed = false; s.open(); try await until { s.ready }
        try require(oldEpoch != journal.epoch,"new socket retained its previous epoch")
        let socketWire = rng.next(2) == 0
        s.wire = socketWire
        let peer = ModelPeer(output); peers.append(peer); s.peer = peer; s.inputOnPeer = true
        let legacy: [String:Any] = ["description":["type":"answer","sdp":"valid"]]
        s.receivePeerSignal(legacy,on:peer)
        s.receivePeerSignal(["description":["type":"answer","sdp":"valid"],"extensions":["peer-drain"],"peerDrain":["epoch":journal.epoch]],on:peer)
        try require(peer.signals == 1 && !journal.negotiated,"conflicting answers changed the input contract")
        peer.signals=0
        s.inputOnPeer=false; journal.negotiated=true
        s.receiveDesktopView(["peerInputAck":["epoch":journal.epoch,"revision":journal.revision+1]])
        try require(!journal.activated && journal.prefixPayload["revision"] as? Int == 0,"future receipt changed activation or the transferable prefix")
        s.usePeer(true);try require(!s.inputOnPeer,"peer used before activation")
        // Serialize JSON while its activation receipt is pending. Its common
        // identity must survive arrival after the newer peer snapshot.
        s.wire=false;s.controls.axes[0] = -0.25;s.controls.buttons[rng.next(16)]=1;s.sendInput(force:true)
        let queued=identities.values.max { $0.order < $1.order }!
        try require(!s.inputOnPeer,"pre-receipt JSON used the peer")
        network.removeAll { $0.connection==connection && $0.order==queued.order }
        s.receiveDesktopView(["peerInputAck":["epoch":journal.epoch,"revision":0]])
        clock.advance(0.02);s.controls.axes[0]=0.75;s.controls.buttons=Array(repeating:0,count:16);s.sendInput(force:true)
        var newest=identities.values.max { $0.order < $1.order }!;newest.at=clock.now;network.append(newest)
        var late=queued;late.at=clock.now+0.7;network.append(late)
        s.wire=socketWire
        try require(journal.activated && s.inputOnPeer,"valid activation did not promote the peer")
        // Every start/reconnect ticks while its simulated peer is freshly heard.
        // Wall time at an actor yield cannot schedule an extra watchdog check.
        s.tick()
        try require(s.ready && journal.activated, "heartbeat expired a fresh simulated connection")
        for data: [String: Any] in [["description": ["type": "answer", "sdp": rng.next(2)]],
          ["candidate": ["candidate": "ice", "sdpMid": true]], ["description": ["type": "answer", "sdp": "valid"]]] {
          s.receivePeerSignal(data, on: peer)
          try require(journal.negotiated && peer.signals == 0, "rejected signaling changed the contract or reached the peer")
        }
      }
      func receiveNetwork() throws {
        let due = network.filter { $0.at <= clock.now }.reversed()
        network.removeAll { $0.at <= clock.now }
        for packet in due where live && packet.connection == connection {
          if delivered == nil || packet.order >= delivered!.order {
            if delivered == nil || packet.order > delivered!.order { delivered = packet }
            // A numbered snapshot can refresh analog input, never its buttons.
            sinkMask = remote ? received.last ?? 0 : packet.mask; sinkAt = clock.now
          }
        }
        if clock.now - sinkAt > 1.2 { sinkMask = 0 }
        if live && remote && clock.now - sinkAt <= 1.2 { try require(sinkMask == (history.last ?? 0), "numbered output differs from accepted records") }
        if !live || clock.now - sinkAt > 1.2 { try require(sinkMask == 0, "silent output remained held") }
      }
      do {
        try await start()
        // Fail the reliable send itself; a failed unordered repeat alone would
        // never exercise this branch. Parse the socket's replacement records.
        peers.last!.failControl=true
        s.controls.buttons[15]=1;s.controls.axes[0] = -0.25;s.sendInput(force:true)
        try require(receivedValues == historyValues,"reliable fallback lost its numbered records")
        try require(peers.last!.failedReliable > 0,"reliable failure was never exercised")
        peers.last!.failControl=false;s.usePeer(true)
        for step in 0..<40 {
          let op = rng.next(13); trace.append("\(step):\(op)@\(clock.now)"); if selected == nil && trace.count > 24 { trace.removeFirst() }
          switch op {
          case 0...2 where live:
            s.controls.buttons[rng.next(16)] = Double(rng.next(2)); for trigger in 6...7 { s.controls.buttons[trigger] = [0.0, 0.25, 0.75, 1.0][rng.next(4)] }; s.controls.axes[rng.next(4)] = [-1.0, -0.5, -0.25, 0.0, 0.5, 0.75, 1.0][rng.next(7)]
            s.sendInput(force: op != 2)
          case 3:
            let attempt = s.directUpgrade.attempt, old = candidate
            clock.advance([0.005, 0.03, 0.4, 0.9, 1.6][rng.next(5)]); s.pollDirectUpgrade()
            if let attempt, clock.now >= attempt.deadline { try require(old?.closed == true, "expired candidate retained transport") }
            try receiveNetwork()
          case 4 where live && remote:
            peers.last!.fail = true; peers.last!.failControl = rng.next(2) == 0
            if let last = journal.last {
              let before = snapshotCount; s.sendBytes(last, isRepeat: true, edge: false)
              try require(snapshotCount > before && !s.inputOnPeer, "failed repeat was discarded")
            }
          case 5 where live && remote: peers.last!.fail = false; peers.last!.failControl = false; s.usePeer(true)
          case 6 where live && remote && s.directUpgrade.attempt == nil && s.connectionState != .draining:
            s.directUpgrade.start(address: DirectAddress(host: "127.0.0.1", port: 49639)!, seat: "p1", now: -1000); s.pollDirectUpgrade()
            try require(candidate != nil && candidate!.frames.allSatisfy { !($0 is Data) }, "candidate received input before welcome")
          case 7:
            if let attempt = s.directUpgrade.attempt {
              let old = candidate!; s.failedDirectUpgrade(attempt); try require(old.closed, "failed candidate stayed open")
              let epoch = journal.epoch
              old.incoming.append("{\"v\":1,\"type\":\"welcome\",\"role\":\"player\",\"playerId\":\"p1\",\"handoff\":true}")
              await Task.yield(); try require(journal.epoch == epoch, "stale candidate changed epoch")
            }
          case 8 where live && s.directUpgrade.attempt != nil:
            candidate!.incoming.append("{\"v\":1,\"type\":\"welcome\",\"role\":\"player\",\"playerId\":\"p1\",\"wire\":1,\"handoff\":true,\"handoffDrain\":\"model-token\",\"peerDrain\":true}")
            try await until { s.connectionState == .draining }; remote = false
          case 9 where s.connectionState == .draining:
            s.retryRetiringFence(at: .infinity, failed: true); s.closeRetiringRelay()
            history = []; historyValues = []; lastButtons = nil; receiverRevision = 0; received = []; receivedValues = []; lastMask = nil; acknowledged = 0
          case 10 where live:
            let previous = s.generation
            if rng.next(2) == 0 && s.directUpgrade.attempt == nil && s.connectionState != .draining { s.connectionLost() }
            else { s.close() }
            live = false; sinkMask = 0; history = []; historyValues = []; lastButtons = nil; receiverRevision = 0; received = []; receivedValues = []; lastMask = nil; acknowledged = 0
            s.receiveFailed(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost), closeCode: 4003, current: previous)
          case 11: s.close(); live = false; try await start()
          case 12 where live && remote && journal.revision > 0:
            acknowledged = max(acknowledged, rng.next(receiverRevision + 1))
            s.receiveDesktopView(["peerInputAck": ["epoch": journal.epoch, "revision": acknowledged]])
          default: break
          }
          try require(outputError == nil, outputError ?? "")
          if live && remote { try require(received == history && receivedValues == historyValues, "ordered transport lost or changed a transition") }
          try require(journal.revision == history.count, "revision lost or repeated")
          let pending = journal.inputs.map { edge in edge.buttons.enumerated().reduce(0) { $0 | ($1.element >= 0.5 ? 1 << $1.offset : 0) } }
          try require(pending == Array(history.dropFirst(acknowledged)), "pending journal differs from unacknowledged history")
          if !live { try require(!pacer.hasPendingWork && s.socket == nil && journal.last == nil, "departed connection retained work") }
          try receiveNetwork()
        }
        s.close(); live = false; sinkMask = 0
        let frames = snapshotCount; clock.advance(5); try receiveNetwork()
        try require(snapshotCount == frames && clock.queued.isEmpty && !pacer.hasPendingWork, "cleanup left timers or input")
        try require(journal.inputs.isEmpty && journal.last == nil && s.transportSession == nil && s.socket == nil, "cleanup retained journal or transport")
        try require(sockets.allSatisfy(\.closed) && peers.allSatisfy(\.closed) && s.directUpgrade.attempt == nil, "cleanup retained a connection")
        if selected != nil { print("UPGRADE_REPLAY seed=\(seed) actions=\(trace.joined(separator: " "))") }
      } catch {
        s.close(); XCTFail("UPGRADE_SEED=\(seed); replay with that environment variable\n\(trace.joined(separator: " "))\n\(error)"); return
      }
      await Task.yield()
    }
    s.pacer.send = nil; s.close()
  }
}
