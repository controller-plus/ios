import Foundation

/// Controller+ wire format 1, the same bytes as the SDK's src/wire.mjs: compact binary input,
/// ping and pong. Input is 6 bytes for buttons only, 10 with sticks, 12 with analog triggers.
enum Wire {
  static let input: UInt8 = 1, ping: UInt8 = 2, pong: UInt8 = 3
  private static let sticks: UInt8 = 1, triggers: UInt8 = 2, gyro: UInt8 = 4, accel: UInt8 = 8, orientation: UInt8 = 16

  private static func int8(_ v: Double) -> Int8 { Int8(max(-127, min(127, (v.isFinite ? v : 0) * 127).rounded())) }
  private static func uint8(_ v: Double) -> UInt8 { UInt8(max(0, min(255, (v.isFinite ? v : 0) * 255).rounded())) }
  private static func int16(_ v: Double, _ scale: Double) -> Int16 { Int16(max(-32767, min(32767, (v.isFinite ? v : 0) * scale).rounded())) }

  static func encodeInput(_ c: Controls, seq: UInt16, at: Double? = nil) -> Data {
    var mask: UInt16 = 0
    for i in 0..<16 where i < c.buttons.count && c.buttons[i] >= 0.5 { mask |= 1 << UInt16(i) }
    let stickValues = (0..<4).map { int8($0 < c.axes.count ? c.axes[$0] : 0) }
    let lt = uint8(c.buttons.count > 6 ? c.buttons[6] : 0), rt = uint8(c.buttons.count > 7 ? c.buttons[7] : 0)
    func plain(_ v: UInt8, _ bit: UInt16) -> Bool { (v == 0 && mask & bit == 0) || (v == 255 && mask & bit != 0) }
    var flags: UInt8 = 0
    if stickValues.contains(where: { $0 != 0 }) { flags |= sticks }
    if !plain(lt, 64) || !plain(rt, 128) { flags |= triggers }
    if c.motion?["gyro"]?.count == 3 { flags |= gyro }
    if c.motion?["accel"]?.count == 3 { flags |= accel }
    if c.motion?["orientation"]?.count == 4 { flags |= orientation }
    let stamp = at.flatMap { $0.isFinite && $0 >= 0 && $0 <= 9007199254740991 ? UInt32($0.rounded(.down).truncatingRemainder(dividingBy: 4294967296)) : nil }
    if stamp != nil { flags |= 32 }
    var out = Data([input, UInt8(seq & 0xff), UInt8(seq >> 8), flags, UInt8(mask & 0xff), UInt8(mask >> 8)])
    if flags & sticks != 0 { out.append(contentsOf: stickValues.map { UInt8(bitPattern: $0) }) }
    if flags & triggers != 0 { out.append(contentsOf: [lt, rt]) }
    func vector(_ list: [Double], _ scale: Double) {
      for v in list {
        let x = UInt16(bitPattern: int16(v, scale))
        out.append(contentsOf: [UInt8(x & 0xff), UInt8(x >> 8)])
      }
    }
    if flags & gyro != 0 { vector(c.motion!["gyro"]!, 327) }
    if flags & accel != 0 { vector(c.motion!["accel"]!, 327) }
    if flags & orientation != 0 { vector(c.motion!["orientation"]!, 32767) }
    if let stamp { out.append(contentsOf: (0..<4).map { UInt8((stamp >> ($0 * 8)) & 255) }) }
    return out
  }
  static func encodePing(id: UInt16, roundTrip: Double?) -> Data {
    let rtt = roundTrip.map { UInt16(max(0, min(65534, $0.rounded()))) } ?? 65535
    return Data([ping, UInt8(id & 0xff), UInt8(id >> 8), UInt8(rtt & 0xff), UInt8(rtt >> 8)])
  }
  static func encodePong(id: UInt16) -> Data { Data([pong, UInt8(id & 0xff), UInt8(id >> 8)]) }
  /// The id of a ping or pong frame of the given kind.
  static func id(_ data: Data, kind: UInt8) -> UInt16? {
    let b = [UInt8](data)
    guard b.count == (kind == ping ? 5 : 3), b[0] == kind else { return nil }
    return UInt16(b[1]) | UInt16(b[2]) << 8
  }
  /// True when two input frames differ only by one quantization step on sticks or triggers.
  static func jitterOnly(_ a: Data, _ b: Data?) -> Bool {
    guard let b, a.count == b.count else { return false }
    let x = [UInt8](a), y = [UInt8](b)
    guard x[3] == y[3], x[3] & ~(sticks | triggers) == 0, x[4] == y[4], x[5] == y[5] else { return false }
    let stickBytes = x[3] & sticks != 0 ? 4 : 0
    for i in 6..<x.count {
      let p = i < 6 + stickBytes ? Int(Int8(bitPattern: x[i])) : Int(x[i])
      let q = i < 6 + stickBytes ? Int(Int8(bitPattern: y[i])) : Int(y[i])
      if abs(p - q) > 1 { return false }
    }
    return true
  }
}

/// Decides when input leaves the phone (the SDK's InputPacer): button changes at once, analog
/// coalesced per route, jitter held back, a held state refreshed, a neutral phone silent.
@MainActor final class InputPacer {
  struct Pacing {
    var minInterval: Double, repeats: [Double], refresh: Double, ping: Double, reliableEdges: Bool, settle = 0.1
    static let socket = Pacing(minInterval: 0.016, repeats: [], refresh: 0.4, ping: 2, reliableEdges: false, settle: 0.05)
    /// Direct links cost nothing to use: every change goes out, up to 120 times a second, and
    /// tiny analog changes wait only 30 ms.
    static let lan = Pacing(minInterval: 0.008, repeats: [0.03], refresh: 0.4, ping: 2, reliableEdges: false, settle: 0.03)
    static let p2p = Pacing(minInterval: 0.008, repeats: [0.04], refresh: 0.4, ping: 2, reliableEdges: false, settle: 0.03)
    static let turn = Pacing(minInterval: 0.04, repeats: [], refresh: 0.45, ping: 4, reliableEdges: true)
    /// Pro sessions keep the full analog rate on paid relays.
    /// Pro: up to 120 updates a second on relays. Input goes out only when it changes, so the
    /// rate follows the phone (a 120 Hz screen reports touches 120 times a second).
    static let turnPro = Pacing(minInterval: 0.008, repeats: [], refresh: 0.4, ping: 2, reliableEdges: true)
    static let socketPro = Pacing(minInterval: 0.008, repeats: [], refresh: 0.4, ping: 2, reliableEdges: false, settle: 0.04)
    static func route(_ name: String?, premium: Bool = false) -> Pacing {
      name == "lan" ? .lan : name == "turn" ? (premium ? .turnPro : .turn) : .p2p
    }
  }
  /// bytes, repeat (a copy of the last frame), edge (a button changed).
  var send: ((Data, Bool, Bool) -> Void)?
  var pacing = Pacing.socket
  var timing = false
  private(set) var state = Controls()
  private(set) var snapshot = Controls(), snapshotAt = 0.0
  private(set) var snapshotWireAt = 0.0
  var eventTimebase = AppEventTimebase()
  private var stateAt = ProcessInfo.processInfo.systemUptime * 1000
  private var seq: UInt16 = 0
  private var sent: Data?, lastSentAt = -Double.infinity
  /// Whether the last state sent was neutral: letting go is sent with extra copies, so a lost
  /// packet never leaves a stick or button held on the computer.
  private var sentNeutral = true
  private var pending: DispatchWorkItem?, refresh: DispatchWorkItem?, copies = [DispatchWorkItem]()
  var hasPendingWork: Bool { pending != nil || refresh != nil || !copies.isEmpty }
  private var pendingAt = 0.0
  var clock: () -> Double = { ProcessInfo.processInfo.systemUptime }
  var schedule: (Double, DispatchWorkItem) -> Void = { delay, item in
    DispatchQueue.main.asyncAfter(deadline: .now() + max(0, delay), execute: item)
  }
  private var now: Double { clock() }
  private var neutral: Bool { state.axes.allSatisfy { $0 == 0 } && state.buttons.allSatisfy { $0 == 0 } && state.motion == nil }

  private func after(_ delay: Double, _ work: @escaping @MainActor () -> Void) -> DispatchWorkItem {
    let item = DispatchWorkItem { MainActor.assumeIsolated { work() } }
    schedule(delay, item)
    return item
  }
  private func untimed(_ d: Data) -> Data {
    guard d[3] & 32 != 0 else { return d }
    var copy = d.dropLast(4); copy[3] &= ~32; return Data(copy)
  }
  private func key(_ d: Data) -> Data { let d = untimed(d); return d.subdata(in: 3..<d.count) }
  private func emit(_ bytes: Data, repeat isRepeat: Bool, edge: Bool) {
    lastSentAt = now
    send?(bytes, isRepeat, edge)
    refresh?.cancel()
    refresh = neutral ? nil : after(pacing.refresh) { [weak self] in
      guard let self, let sent = self.sent else { return }
      self.emit(sent, repeat: true, edge: false)
    }
  }
  private func sendNow() {
    pending?.cancel()
    pending = nil
    seq &+= 1
    snapshot = state
    snapshotAt = stateAt
    snapshotWireAt = eventTimebase.elapsed(stateAt)
    let bytes = Wire.encodeInput(state, seq: seq, at: timing ? snapshotWireAt : nil)
    let edge = sent.map { $0[4] != bytes[4] || $0[5] != bytes[5] } ?? true
    let releasing = neutral && !sentNeutral
    sentNeutral = neutral
    sent = bytes
    emit(bytes, repeat: false, edge: edge)
    copies.forEach { $0.cancel() }
    copies = (releasing ? [0.03, 0.1, 0.25] : pacing.repeats).map { delay in
      after(delay) { [weak self] in
        guard let self, self.sent == bytes else { return }
        self.emit(bytes, repeat: true, edge: false)
      }
    }
  }
  func update(_ controls: Controls, at: Double? = nil) {
    let probe = Wire.encodeInput(controls, seq: 0)
    // Heartbeats and display frames cannot replace the time of a queued touch.
    if key(probe) != key(Wire.encodeInput(state, seq: 0)) {
      let supplied = at ?? controls.at ?? now * 1000
      stateAt = supplied.isFinite && supplied >= 0 && supplied <= 9007199254740991 ? supplied : now * 1000
    }
    state = controls
    if let sent, key(probe) == key(sent) { return }
    let buttonsChanged = sent.map { $0[4] != probe[4] || $0[5] != probe[5] } ?? true
    let wait = (Wire.jitterOnly(probe, sent.map(untimed)) ? pacing.settle : pacing.minInterval) - (now - lastSentAt)
    // Release a stick or pedal independently of other held controls.
    let urgent = (snapshot.motion != nil && controls.motion == nil)
      || [0,2].contains { i in controls.axes[i] == 0 && controls.axes[i+1] == 0 &&
        (snapshot.axes[i] != 0 || snapshot.axes[i+1] != 0) }
      || [6,7].contains { controls.buttons[$0] == 0 && snapshot.buttons[$0] > 0 }
      || (0..<4).contains { i in
        let a = controls.axes[i], b = snapshot.axes[i]
        return a*b < 0 && min(abs(a),abs(b)) >= 0.08
      }
    if buttonsChanged || urgent || wait <= 0 { return sendNow() }
    // A real move never waits behind a jitter hold-back that is already pending.
    if let item = pending, pendingAt > now + wait + 0.001 {
      item.cancel()
      pending = nil
    }
    if pending == nil {
      pendingAt = now + wait
      pending = after(wait) { [weak self] in
        guard let self else { return }
        self.pending = nil
        if let sent = self.sent, self.key(Wire.encodeInput(self.state, seq: 0)) == self.key(sent) { return }
        self.sendNow()
      }
    }
  }
  /// Sends the current state now, for example after a route change.
  func flush(at: Double? = nil) {
    if let at, at.isFinite, at >= 0, at <= 9007199254740991 { stateAt = at }
    else { stateAt = now * 1000 }
    sendNow()
  }
  /// Begin a new route with one current snapshot, discarding the old route's queued copies.
  func replay(_ controls: Controls) {
    reset()
    update(controls)
  }
  /// Forget what was sent, so the next update goes out as new.
  func reset() {
    stop()
    sent = nil
    sentNeutral = true
    state = Controls()
    snapshot = Controls()
    snapshotAt = 0
    snapshotWireAt = 0
    stateAt = now * 1000
    lastSentAt = -Double.infinity
  }
  func stop() {
    pending?.cancel()
    refresh?.cancel()
    copies.forEach { $0.cancel() }
    pending = nil
    refresh = nil
    copies = []
  }
}
