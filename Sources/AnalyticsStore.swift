import Foundation

/// The analytics queue on disk. Writes run on one background queue in order; turning usage
/// data off bumps a generation under the same lock, so a save already queued can never bring
/// cleared events back.
final class AnalyticsStore: @unchecked Sendable {
  static let encoder = DispatchQueue(label: "controller.plus.analytics.encode", qos: .utility)
  private let defaults: UserDefaults
  private let io = DispatchQueue(label: "controller.plus.analytics.store", qos: .utility)
  private let lock = NSLock()
  private var generation = 0

  init(defaults: UserDefaults) { self.defaults = defaults }

  func write(_ queue: [[String: Any]], seq: Int) {
    let box = Events(queue)
    let current = lock.withLock { generation }
    io.async { [self] in
      lock.withLock {
        guard current == generation else { return }
        defaults.set(box.value, forKey: "analytics.queue")
        defaults.set(seq, forKey: "analytics.seq")
      }
    }
  }
  /// Once after an upgrade cleaned the saved queue: written before anything is sent.
  func writeNow(_ queue: [[String: Any]], seq: Int) {
    lock.withLock {
      defaults.set(queue, forKey: "analytics.queue")
      defaults.set(seq, forKey: "analytics.seq")
    }
  }
  /// Usage data off: cleared at once and for good.
  func clear() {
    lock.withLock {
      generation += 1
      defaults.set([[String: Any]](), forKey: "analytics.queue")
    }
  }
  func drain() { io.sync {} }

  private struct Events: @unchecked Sendable {
    let value: [[String: Any]]
    init(_ value: [[String: Any]]) { self.value = value }
  }
}

/// One POST /api/events body: at most 50 events and 32768 bytes. Encoded off the main thread;
/// a batch over the byte limit is halved until it fits.
struct AnalyticsBatch: @unchecked Sendable {
  let install: String, version: String, session: String?
  let events: [[String: Any]]

  struct Encoded: @unchecked Sendable {
    /// nil: the first event alone cannot be sent, and `seqs` names it for removal.
    let data: Data?
    let seqs: [Int]
  }

  func encode(maxBytes: Int = Analytics.maxBytes) -> Encoded {
    var count = min(events.count, Analytics.maxBatch)
    while count > 0 {
      let slice = events.prefix(count)
      var body: [String: Any] = ["install": install, "platform": "ios", "version": version,
                                 "events": slice.map { $0.filter { !Analytics.localKeys.contains($0.key) } }]
      if let session { body["session"] = session }
      let seqs = slice.compactMap { $0["s"] as? Int }
      if let data = try? JSONSerialization.data(withJSONObject: body), data.count <= maxBytes {
        return Encoded(data: data, seqs: seqs)
      }
      if count == 1 { return Encoded(data: nil, seqs: seqs) }
      count /= 2
    }
    return Encoded(data: nil, seqs: [])
  }
}
