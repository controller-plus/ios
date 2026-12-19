import Foundation

/// Fixed-size health counters behind the perf_* events (docs in README › Usage data).
/// Everything here is plain arithmetic with no allocation per sample, so collecting a frame or
/// a ping costs a few comparisons. Nothing stores a controller input, a URL or a host.
enum PerfLimits {
  static let count = 1_000_000
  static func clamp(_ value: Int, _ upper: Int = count) -> Int { min(max(0, value), upper) }
  static func ms(_ seconds: Double) -> Int {
    guard seconds.isFinite, seconds > 0 else { return 0 }
    return Int(min(seconds * 1000, 1e9).rounded())
  }
  /// [A-Za-z0-9_-], 22 characters: a random record ID that stays with the record across retries.
  static func rid() -> String {
    var bytes = [UInt8](repeating: 0, count: 16)
    for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255) }
    return Data(bytes).base64EncodedString().replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }
  static func isRid(_ s: String) -> Bool {
    (8...64).contains(s.utf8.count) && s.utf8.allSatisfy { c in
      (48...57).contains(c) || (65...90).contains(c) || (97...122).contains(c) || c == 45 || c == 95
    }
  }
  /// 1 to 18 ASCII digits, else nil.
  static func build(_ s: String?) -> String? {
    guard let s, (1...18).contains(s.utf8.count), s.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
    return s
  }
  /// Dotted x.y.z of small non-negative integers, else nil.
  static func version(_ s: String?) -> String? {
    guard let s else { return nil }
    let parts = s.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 3, parts.allSatisfy({ (1...6).contains($0.count) && $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
    return s
  }
}

/// Display refresh callbacks of a short foreground sample window. A gap longer than the refresh
/// interval the previous callback asked for is a late frame; slow means over 50 ms and frozen
/// 700 ms or more. Missed refreshes are an estimate from that interval, not GPU presents.
struct FrameCounter: Equatable {
  private(set) var frames = 0, late = 0, slow = 0, frozen = 0, missed = 0
  private(set) var longest = 0.0, elapsed = 0.0
  private var previous: Double?, budget = 0.0

  /// `time` and `target` are a display link's timestamp and targetTimestamp (seconds).
  mutating func tick(_ time: Double, target: Double) {
    defer { previous = time; budget = target - time }
    guard let last = previous, time > last, budget >= 1.0 / 500, budget <= 0.2 else { return }
    let gap = time - last
    frames += 1
    elapsed += gap
    if gap > longest { longest = gap }
    let lost = Int((gap / budget).rounded()) - 1
    if lost > 0 { late += 1; missed += lost }
    if gap > 0.05 { slow += 1 }
    if gap >= 0.7 { frozen += 1 }
  }
  /// A window ends: the next callback starts a new interval (pauses are never counted).
  mutating func pause() { previous = nil; budget = 0 }
  mutating func reset() { self = FrameCounter() }

  /// perf_frames p, or nil when the windows are too small to say anything.
  func fields(minimumFrames: Int = 60) -> [String: Int]? {
    guard frames >= max(1, minimumFrames) else { return nil }
    let n = PerfLimits.clamp(frames)
    return ["frames": n, "late": min(n, late), "slow": min(n, slow), "frozen": min(n, frozen),
            "missed": PerfLimits.clamp(missed), "maxMs": PerfLimits.clamp(PerfLimits.ms(longest)),
            "elapsedMs": PerfLimits.clamp(PerfLimits.ms(elapsed))]
  }
}

/// Round trips measured by the session's existing ping probes on one route.
struct LinkCounter: Equatable {
  private(set) var samples = 0, totalMs = 0, maxMs = 0, slow = 0, reconnects = 0
  var route = "unknown"

  mutating func add(_ milliseconds: Double) {
    guard milliseconds.isFinite, milliseconds >= 0, samples < PerfLimits.count else { return }
    let ms = Int(min(milliseconds, 600_000).rounded())
    samples += 1
    totalMs = min(1_000_000_000, totalMs + ms)
    if ms > maxMs { maxMs = ms }
    if ms >= 150 { slow += 1 }
  }
  mutating func reconnected() { reconnects = min(PerfLimits.count, reconnects + 1) }
  /// Reconnects carry over to the next summary that has samples.
  mutating func drain() -> [String: Any]? {
    guard samples > 0 else { return nil }
    let p: [String: Any] = ["route": route, "samples": samples, "totalMs": totalMs, "maxMs": maxMs,
                            "slow": min(samples, slow), "reconnects": reconnects]
    let keep = route
    self = LinkCounter()
    route = keep
    return p
  }
}

/// Active foreground time between checkpoints, on the monotonic media clock.
struct VisitClock: Equatable {
  private(set) var since: Double?
  private(set) var banked = 0.0

  mutating func activate(_ now: Double) { if since == nil { since = now } }
  mutating func deactivate(_ now: Double) {
    if let since, now > since { banked += min(now - since, 3600) }
    since = nil
  }
  /// The banked delta in ms (1...3600000), clearing it. Running time keeps counting from `now`.
  mutating func take(_ now: Double) -> Int? {
    let running = since != nil
    deactivate(now)
    if running { since = now }
    let ms = PerfLimits.ms(banked)
    banked = 0
    return ms >= 1 ? min(ms, 3_600_000) : nil
  }
  func pending(_ now: Double) -> Double { banked + (since.map { max(0, now - $0) } ?? 0) }
}

/// One OS diagnostic reduced to contract fields. Built from MetricKit's summary values only
/// (no call stacks, exception text or diagnostic objects).
struct ExitReport: Equatable {
  enum Cause: String, CaseIterable { case crash, native, hang, anr, memory, cpu, disk, js_error, promise, uncaught }
  var cause: Cause
  var count = 1
  var signal: Int?
  var durationMs: Int?
  var build: String?
  var version: String?
  /// The OS report window (seconds since 1970), local dedup only. Never sent.
  var windowStart: Double, windowEnd: Double

  /// Local fingerprint of one incident in one delivery window, used to drop redeliveries.
  var fingerprint: String {
    [cause.rawValue, String(Int(windowStart)), String(Int(windowEnd)), signal.map(String.init) ?? "-",
     durationMs.map(String.init) ?? "-", build ?? "-", String(count)].joined(separator: ":")
  }

  /// Identical incidents in one report become one record with a count.
  static func merged(_ reports: [ExitReport]) -> [ExitReport] {
    var out: [ExitReport] = []
    for r in reports {
      if let i = out.firstIndex(where: { var same = $0; same.count = r.count; return same == r }) {
        out[i].count = min(1000, out[i].count + r.count)
      } else { out.append(r) }
    }
    return out
  }

  func fields(rid: String) -> [String: Any] {
    var p: [String: Any] = ["cause": cause.rawValue, "count": min(1000, max(1, count)), "rid": rid]
    if let signal, (0...255).contains(signal) { p["signal"] = signal }
    if let durationMs { p["durationMs"] = PerfLimits.clamp(durationMs, 3_600_000) }
    if let build = PerfLimits.build(build) { p["affectedBuild"] = build }
    if let version = PerfLimits.version(version) { p["affectedVersion"] = version }
    return p
  }

  /// Drops reports already seen, repeated ones in the same delivery, and ones from before
  /// usage data was last turned on. Returns the new reports and the updated seen list.
  static func accept(_ reports: [ExitReport], seen: [String], notBefore: Double?, keep: Int = 64) -> (new: [ExitReport], seen: [String]) {
    var known = Set(seen), order = seen, fresh: [ExitReport] = []
    for r in reports {
      if let notBefore, r.windowStart < notBefore { continue }
      guard known.insert(r.fingerprint).inserted else { continue }
      order.append(r.fingerprint)
      fresh.append(r)
    }
    return (fresh, Array(order.suffix(keep)))
  }
}

/// Maps the connection the session reports to the contract's route names.
enum LinkRoute {
  /// - Parameters: peerRoute is the WebRTC pair (lan/p2p/turn) when input runs on it, socketRoute
  ///   the welcome's connection.route, premium the Pro tier, local a private socket address.
  static func name(peerRoute: String?, socketRoute: String, premium: Bool, local: Bool) -> String {
    if let peerRoute { return peerRoute == "lan" ? "local" : peerRoute == "turn" ? "relay" : "direct" }
    switch socketRoute {
    case "local": return "local"
    case "developer": return "game"
    case "peer": return "direct"
    case "relay": return premium ? "pro" : "relay"
    default: return local ? "local" : "game"
    }
  }
}
