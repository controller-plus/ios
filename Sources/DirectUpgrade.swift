import Foundation

/// Written in the authenticated WebSocket-open callback, read on the session actor.
final class CandidateHelloEvidence: @unchecked Sendable {
  private let lock = NSLock()
  private var value = false
  var submitted: Bool { lock.lock(); defer { lock.unlock() }; return value }
  func submit() { lock.lock(); value = true; lock.unlock() }
}

/// Button revisions are independent of the 16-bit analog packet sequence. Only
/// contiguous revisions are acknowledged; transferring a suffix cannot replay a snapshot.
final class PeerInputDrain {
  struct Edge {
    let revision: Int
    let buttons: [Double]
    let index: Int
    var json: [String: Any] { ["revision": revision, "buttons": buttons] }
  }
  var negotiated = false
  private(set) var activated = false
  private(set) var epoch = UUID().uuidString
  private(set) var inputs: [Edge] = []
  private(set) var last: Data?
  private(set) var revision = 0
  private var index = 0, acknowledgedThrough = 0, omittedThrough: Int?
  private var lastButtons: [Double]?
  var safe: Bool { omittedThrough == nil && inputs.first.map { index - $0.index < 4096 } != false }
  var transferable: Bool { omittedThrough == nil }
  var payload: [String: Any] { ["epoch": epoch, "revision": revision, "buttons": inputs.map(\.json)] }
  var prefixPayload: [String: Any] { ["epoch": epoch, "revision": inputs.last?.revision ?? acknowledgedThrough, "buttons": inputs.map(\.json)] }
  /// Stay below the relay's 16 KiB JSON limit, including fractional triggers.
  var socketPayloads: [[String: Any]] {
    if inputs.isEmpty { return [["epoch": epoch, "revision": acknowledgedThrough, "buttons": []]] }
    return stride(from: 0, to: inputs.count, by: 64).map { start in
      let batch = Array(inputs[start..<min(start + 64, inputs.count)])
      return ["epoch": epoch, "revision": batch.last!.revision, "buttons": batch.map(\.json)]
    }
  }
  static func sequence(_ bytes: Data) -> Int { Int(bytes[1]) | Int(bytes[2]) << 8 }
  /// The exact axes/buttons identified by a wire packet, for common JSON copies.
  static func snapshot(_ bytes: Data) -> Controls? {
    guard bytes.count >= 6, bytes[0] == 1 else { return nil }
    let mask = Int(bytes[4]) | Int(bytes[5]) << 8
    var state = Controls(buttons: (0..<16).map { mask & (1 << $0) == 0 ? 0 : 1 }), at = 6
    if bytes[3] & 1 != 0 {
      guard bytes.count >= at + 4 else { return nil }
      for i in 0..<4 { state.axes[i] = max(-1, min(1, Double(Int8(bitPattern: bytes[at])) / 127)); at += 1 }
    }
    if bytes[3] & 2 != 0 {
      guard bytes.count >= at + 2 else { return nil }
      state.buttons[6] = Double(bytes[at]) / 255; state.buttons[7] = Double(bytes[at+1]) / 255
    }
    return state
  }
  @discardableResult func sent(_ bytes: Data, edge: Bool) -> Edge? {
    guard bytes.count >= 6, bytes[0] == 1 else { return nil }
    if let last { index += (Self.sequence(bytes) - Self.sequence(last)) & 0xffff }
    last = bytes
    let mask = Int(bytes[4]) | Int(bytes[5]) << 8
    var buttons = (0..<16).map { mask & (1 << $0) == 0 ? 0.0 : 1.0 }
    if bytes[3] & 2 != 0 {
      let offset = 6 + (bytes[3] & 1 != 0 ? 4 : 0)
      guard bytes.count >= offset + 2 else { return nil }
      buttons[6] = Double(bytes[offset]) / 255; buttons[7] = Double(bytes[offset + 1]) / 255
    }
    guard buttons != lastButtons else { return nil }
    lastButtons = buttons
    revision += 1
    let change = Edge(revision: revision, buttons: buttons, index: index)
    if inputs.count < 256 { inputs.append(change) } else { omittedThrough = revision }
    return change
  }
  /// This exact revision certifies a contiguous prefix, never a later full state.
  func acknowledge(_ revision: Int) {
    guard revision >= 0, revision <= self.revision else { return }
    if negotiated { activated = true }
    acknowledgedThrough = max(acknowledgedThrough, revision)
    inputs.removeAll { $0.revision <= revision }
    if let omittedThrough, revision >= omittedThrough { self.omittedThrough = nil }
  }
  func reset() {
    inputs.removeAll(); last = nil; revision = 0; index = 0; acknowledgedThrough = 0; omittedThrough = nil
    lastButtons = nil; negotiated = false; activated = false; epoch = UUID().uuidString
  }
}

/// An address is a hint, never authority: the saved certificate still authenticates it.
struct DirectAddress: Equatable {
  let host: String
  let port: Int
  init?(host: String, port: Int) {
    guard (1...65535).contains(port), !host.isEmpty, host.count <= 253,
      host.range(of: "^[A-Za-z0-9._:-]+$", options: .regularExpression) != nil
    else { return nil }
    self.host = host
    self.port = port
  }
  init?(_ value: Any?) {
    guard let fields = value as? [String: Any], let host = fields["host"] as? String,
      let port = SurfaceModel.integer(fields["port"])
    else { return nil }
    self.init(host: host, port: port)
  }
}

/// Monotonic seconds. Polled by the session's existing heartbeat; no second input loop.
@MainActor final class DirectUpgrade {
  enum Response: Equatable { case waiting, rejected, welcome }
  static func response(_ frame: [String: Any]) -> Response {
    guard frame["v"] as? Int == 1 else { return .waiting }
    if frame["type"] as? String == "error" { return .rejected }
    guard frame["type"] as? String == "welcome" else { return .waiting }
    return frame["role"] as? String == "player" && !(frame["playerId"] as? String ?? "").isEmpty ? .welcome : .rejected
  }
  struct Attempt: Equatable {
    let serial: Int
    let address: DirectAddress
    let seat: String?
    let deadline: Double
  }
  private(set) var attempt: Attempt?
  private(set) var address: DirectAddress?
  private var seat: String?
  private var serial = 0, failures = 0
  private(set) var nextAt = Double.infinity
  private var retryAddress: DirectAddress?
  private var retryAt = Double.infinity
  private var deferredEnd: (() -> Void)?
  private var helloEvidence = CandidateHelloEvidence()
  var candidateHelloSent: Bool { helloEvidence.submitted }

  func preparingHello(_ candidate: Attempt) -> CandidateHelloEvidence? {
    candidate == attempt ? helloEvidence : nil
  }

  func sentHello(_ candidate: Attempt) {
    if candidate == attempt { helloEvidence.submit() }
  }

  func start(address: DirectAddress, seat: String?, now: Double) {
    pause()
    guard seat?.isEmpty != true else { return }
    self.address = address
    self.seat = seat
    if retryAddress != address { failures = 0; retryAddress = nil }
    nextAt = retryAddress == address ? max(now, retryAt) : now + 0.5
  }
  func update(address: DirectAddress, seat: String? = nil, now: Double) {
    guard self.address != nil else { return }
    if let seat, !seat.isEmpty { self.seat = seat }
    guard self.address != address else { return }
    self.address = address
    failures = 0
    retryAddress = nil
    nextAt = now + 0.25
  }
  func due(now: Double) -> Attempt? {
    guard attempt == nil, let address, now >= nextAt else { return nil }
    serial += 1
    let next = Attempt(serial: serial, address: address, seat: seat, deadline: now + 3)
    attempt = next
    helloEvidence = CandidateHelloEvidence()
    return next
  }
  func failed(_ candidate: Attempt, now: Double) {
    guard candidate == attempt else { return }
    attempt = nil
    helloEvidence = CandidateHelloEvidence()
    // A new address learned during a probe is tried next, without waiting on the old address.
    if candidate.address == address {
      nextAt = now + [10.0, 30, 60, 120][min(failures, 3)]
      failures = min(failures + 1, 3)
      retryAddress = address
      retryAt = nextAt
    }
    let end = deferredEnd
    deferredEnd = nil
    end?()
  }
  /// The desktop may remove the relay seat just before its direct welcome reaches the phone.
  func deferRelayEnd(_ end: @escaping () -> Void) -> Bool {
    guard attempt != nil else { return false }
    if deferredEnd == nil { deferredEnd = end }
    return true
  }
  func accept(_ candidate: Attempt, seat: String) -> Bool {
    guard candidate == attempt, !seat.isEmpty, self.seat == nil || seat == self.seat else { return false }
    stop()
    return true
  }
  func networkChanged(now: Double) {
    failures = 0; retryAddress = nil
    if address != nil { nextAt = now + 0.25 }
  }
  func pause() {
    attempt = nil
    helloEvidence = CandidateHelloEvidence()
    address = nil
    seat = nil
    nextAt = .infinity
    deferredEnd = nil
  }
  func stop() {
    pause()
    failures = 0; retryAddress = nil; retryAt = .infinity
  }
}
