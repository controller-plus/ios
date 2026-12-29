import AdAttributionKit
import AdServices
import StoreKit
import UIKit

/// Usage counts and campaign measurement for controller.plus.
///
/// Events are batched, kept on disk until sent and posted in the background; nothing waits on
/// them. Recording an event only appends to memory. The queue is saved at most every few
/// seconds on a background queue, and batches are encoded to JSON off the main thread.
/// Each install is a random ID chosen here. Attribution:
/// - Apple Search Ads through AdServices (the server resolves the token);
/// - SKAdNetwork / AdAttributionKit conversion values at milestones;
/// No device advertising identifier or cross-company tracking is used.
/// Build options (docs/usage-data-builds.md): `CONTROLLER_PLUS_USAGE_REPORTING` and
/// `CONTROLLER_PLUS_ANALYTICS_URL` fill the Info.plist keys below. A copy built without them
/// records, stores and sends nothing: no usage events, campaign measurement or health reports.
@MainActor final class Analytics {
  /// How this build treats usage data, from Info.plist `ControllerPlusUsageReporting`.
  /// `off` (unset, the default for any self-built copy): nothing is recorded, saved or sent.
  /// `opt-in`: Usage data starts off; only the player turning it on starts collection.
  /// `first-party`: the official builds; Usage data starts on and the player can turn it off.
  enum Reporting: String { case off, optIn = "opt-in", firstParty = "first-party" }
  static var reporting = Reporting(rawValue: Bundle.main.object(forInfoDictionaryKey: "ControllerPlusUsageReporting") as? String ?? "") ?? .off
  static let shared = Analytics()
  static var endpoint: URL? = configuredEndpoint(Bundle.main.object(forInfoDictionaryKey: "ControllerPlusAnalyticsURL") as? String)
  /// Only a full https address counts; an unset build setting (empty or "$(...)") means none.
  nonisolated static func configuredEndpoint(_ raw: String?) -> URL? {
    guard let raw, !raw.contains("$("), let url = URL(string: raw), url.scheme == "https", let host = url.host, !host.isEmpty,
      url.user == nil, url.query == nil, url.fragment == nil else { return nil }
    return url
  }
  /// The chosen interface language's tag. The app points this at its catalog's tag.
  static var language: () -> String? = { nil }
  nonisolated static let maxBatch = 50, maxBytes = 32768, maxQueue = 300

  private let defaults: UserDefaults
  private let session: URLSession
  private let launchArguments: [String]
  /// A test, capture or demo run (any "--" launch argument): nothing is recorded, saved or sent,
  /// so such a run can never leave events in the queue for a later real launch.
  var demoRun: Bool
  private let attributionToken: () throws -> String
  private let reportMilestone: (Int, String) async -> Void
  private let store: AnalyticsStore
  private let clock: () -> Double
  private var sendGeneration = 0
  private var request: URLSessionDataTask?
  private var backgroundObserver: NSObjectProtocol?
  /// Called when app health reports start or stop, by either switch (health metrics follow it).
  var onHealthChange: ((Bool) -> Void)?

  init(defaults: UserDefaults = .standard, session: URLSession = .shared,
       launchArguments: [String] = ProcessInfo.processInfo.arguments,
       attributionToken: @escaping () throws -> String = { try AAAttribution.attributionToken() },
       reportMilestone: @escaping (Int, String) async -> Void = Analytics.updateConversion,
       clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) {
    self.defaults = defaults
    self.session = session
    self.launchArguments = launchArguments
    self.demoRun = launchArguments.contains(where: { $0.hasPrefix("--") })
    self.attributionToken = attributionToken
    self.reportMilestone = reportMilestone
    self.store = AnalyticsStore(defaults: defaults)
    self.clock = clock
  }

  deinit {
    timer?.invalidate()
    playTimer?.invalidate()
    practiceTimer?.invalidate()
    request?.cancel()
    if let observer = backgroundObserver { NotificationCenter.default.removeObserver(observer) }
  }
  /// Settings › Usage data. Off: nothing is recorded or sent, attribution and health included,
  /// and Crash reports goes off with it.
  var enabled: Bool {
    get {
      switch Self.reporting {
      case .off: return false
      case .optIn: return defaults.object(forKey: "analytics.enabled") as? Bool ?? false
      case .firstParty: return defaults.object(forKey: "analytics.enabled") as? Bool ?? true
      }
    }
    set {
      // A build without usage reporting has nothing to turn on.
      guard Self.reporting != .off else { return }
      let was = enabled, hadHealth = healthEnabled
      defaults.set(newValue, forKey: "analytics.enabled")
      if !newValue {
        // In-flight sends, pending saves and encodes of the old generation are all void.
        sendGeneration += 1; request?.cancel(); request = nil; sending = false
        queue.removeAll(); saveScheduled = false; failures = 0; retryAt = 0
        store.clear()
        // Turning Usage data back on later leaves Crash reports off until the player turns it on.
        defaults.set(false, forKey: "analytics.health")
      } else if !was {
        // OS reports covering time before this moment are never sent.
        defaults.set(Date().timeIntervalSince1970, forKey: "analytics.enabledAt")
      }
      if hadHealth != healthEnabled { onHealthChange?(healthEnabled) }
    }
  }
  /// When usage data was last turned back on (seconds since 1970), nil if never turned off.
  var enabledSince: Double? { defaults.object(forKey: "analytics.enabledAt") as? Double }
  /// Started for real: not a test or capture run, usage data on and an endpoint to send to.
  var collecting: Bool { started && enabled && Self.endpoint != nil }

  /// Settings › Crash reports: the app health records (perf_launch, perf_frames, perf_visit,
  /// perf_link, perf_exit). Off until the player turns it on, in every build and on every install:
  /// no release before 1.22.0 saved this key, so an upgrade starts with it off too. It needs Usage
  /// data, and Usage data off turns it off. Off: health records waiting to be sent are deleted.
  var healthEnabled: Bool {
    get { enabled && defaults.bool(forKey: "analytics.health") }
    set {
      // Nothing to report through without Usage data (or in a build without usage reporting).
      guard Self.reporting != .off, enabled || !newValue else { return }
      let was = healthEnabled
      defaults.set(newValue, forKey: "analytics.health")
      if !newValue { dropHealth() }
      // OS reports covering time before this moment are never sent.
      else if !was { defaults.set(Date().timeIntervalSince1970, forKey: "analytics.healthAt") }
      if was != newValue { onHealthChange?(newValue) }
    }
  }
  /// When Crash reports was last turned on (seconds since 1970), nil if never.
  var healthSince: Double? { defaults.object(forKey: "analytics.healthAt") as? Double }
  /// Health is measured: collecting, and Crash reports is on.
  var healthCollecting: Bool { collecting && healthEnabled }
  nonisolated static func isHealth(_ event: [String: Any]) -> Bool { (event["n"] as? String)?.hasPrefix("perf_") == true }
  /// Crash reports off: the health records not sent yet are deleted (a batch already on its way is
  /// left to finish).
  private func dropHealth() {
    let before = queue.count
    queue.removeAll(where: Self.isHealth)
    if queue.count != before { saveNow() }
  }
  private var queue: [[String: Any]] = []
  private var timer: Timer?, playTimer: Timer?, practiceTimer: Timer?
  private var sending = false, saveScheduled = false, started = false
  private var nextSeq = 0
  private var failures = 0, retryAt = 0.0
  private(set) var install = ""
  /// Random per process, sent with batches made only of this process's events.
  let processSession = PerfLimits.rid()
  /// This process is the install's first: its first visit is the one that decides.
  private(set) var firstRun = false
  /// This build's version, saved with each event so a later version never relabels it.
  var appVersion = AppVersion.current
  /// Keys kept with a queued event on the phone and never sent: order number, the app version
  /// that recorded it and the process that recorded it.
  nonisolated static let localKeys: Set<String> = ["s", "v", "g"]
  private(set) lazy var context = AnalyticsContext.current()
  /// The queued events in order (tests and the debugger only; nothing reads it to send).
  var pendingEvents: [[String: Any]] { queue }

  /// Milestones for SKAdNetwork / AdAttributionKit (fine value bits; coarse low / medium / high).
  enum Milestone: Int { case opened = 1, joined = 2, played10 = 4, purchased = 8, scanned = 16 }

  func start() {
    // Test, capture and demo runs (any "--" launch argument) send nothing.
    // The saved queue is left untouched for the next real launch.
    if demoRun || Self.reporting == .off {
      Self.endpoint = nil
      return
    }
    started = true
    nextSeq = defaults.integer(forKey: "analytics.seq")
    let stored = (defaults.array(forKey: "analytics.queue") as? [[String: Any]]) ?? []
    if enabled {
      // Older releases queued permission state and identifiers in attribution events. Keep only
      // the currently supported fields before any restored event can leave the phone.
      var changed = false
      for saved in stored { if let s = saved["s"] as? Int, s > nextSeq { nextSeq = s } }
      queue = stored.compactMap { saved in
        guard var event = AnalyticsEvent.clean(saved) else { changed = true; return nil }
        if event["s"] as? Int == nil { nextSeq += 1; event["s"] = nextSeq; changed = true }
        // Rows from before versions were saved keep no version or process: they are sent in
        // their own batches, never with another version's events or this process's session.
        for key in ["v", "g"] where event[key] != nil {
          if let value = event[key] as? String, (1...64).contains(value.utf8.count) { continue }
          event[key] = nil; changed = true
        }
        if (event["p"] as? [String: Any])?.count != (saved["p"] as? [String: Any])?.count { changed = true }
        return event
      }
      // Health records queued while Crash reports was on, or by a release before it had its own
      // switch, are deleted unless it is on now.
      if !healthEnabled, queue.contains(where: Self.isHealth) { queue.removeAll(where: Self.isHealth); changed = true }
      // Only an upgrade's cleanup is saved here, before anything can be sent.
      if changed { store.writeNow(queue, seq: nextSeq) }
    } else if !stored.isEmpty {
      store.clear()
    }
    if let saved = defaults.string(forKey: "analytics.install") {
      install = saved
    } else {
      install = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
      defaults.set(install, forKey: "analytics.install")
      firstRun = true
      track("first_open", environment())
      sendAttribution()
    }
    track("app_open", environment())
    milestone(.opened)
    timer?.invalidate()
    timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in Task { @MainActor in self?.flush() } }
    timer?.tolerance = 5
    if backgroundObserver == nil {
      backgroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.backgrounded() }
      }
    }
  }

  /// The common environment fields, with the current screen for health events.
  func environment(screen: String? = nil) -> [String: Any] { context.fields(lang: Self.language(), screen: screen) }

  /// Leaving the foreground: save now, then save and send once every observer of the same
  /// notification (the visit's end and app health's last summaries among them) has added its events.
  /// iOS is asked to let that request finish. Whoever never opens the app again is exactly who the
  /// last visit is about, and it would otherwise wait on the phone for a next one.
  func backgrounded() {
    saveNow()
    finishLastSend()
    lastSend = UIApplication.shared.beginBackgroundTask(withName: "usage-data") { [weak self] in
      MainActor.assumeIsolated { self?.finishLastSend() }
    }
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      saveNow()
      flush()
      if !sending { finishLastSend() }
    }
  }
  private var lastSend = UIBackgroundTaskIdentifier.invalid
  private func finishLastSend() {
    guard lastSend != .invalid else { return }
    UIApplication.shared.endBackgroundTask(lastSend)
    lastSend = .invalid
  }
  /// The app is being closed from the front: there is no later. Saved at once, and one last batch
  /// is sent while iOS waits, two seconds at most.
  func closing(wait: Double = 2) {
    guard enabled, !demoRun else { return }
    store.writeNow(queue, seq: nextSeq)
    guard let endpoint = Self.endpoint, !sending, !queue.isEmpty, !install.isEmpty, clock() >= retryAt else { return }
    let next = Self.nextBatch(queue, process: processSession)
    let encoded = AnalyticsBatch(install: install, version: next.version ?? appVersion,
                                 session: next.live ? processSession : nil, events: next.events).encode()
    guard let data = encoded.data else { return }
    let answer = LastAnswer(), done = DispatchSemaphore(value: 0)
    session.dataTask(with: Self.request(data, to: endpoint)) { _, response, _ in
      answer.status = (response as? HTTPURLResponse)?.statusCode ?? 0
      done.signal()
    }.resume()
    guard done.wait(timeout: .now() + wait) == .success, [202, 400, 413].contains(answer.status) else { return }
    let gone = Set(encoded.seqs)
    queue.removeAll { gone.contains($0["s"] as? Int ?? 0) }
    store.writeNow(queue, seq: nextSeq)
  }
  /// Written once by the request's own queue before the wait ends, read after it.
  private final class LastAnswer: @unchecked Sendable { var status = 0 }

  /// Records an event (names match the server's list) with small, plain props.
  func track(_ name: String, _ props: [String: Any] = [:]) {
    guard enabled, !demoRun, !name.hasPrefix("perf_") || healthEnabled else { return }
    nextSeq += 1
    var event: [String: Any] = ["n": name, "t": Int(Date().timeIntervalSince1970 * 1000), "s": nextSeq,
                                "v": appVersion, "g": processSession]
    if !props.isEmpty { event["p"] = props }
    guard let clean = AnalyticsEvent.clean(event) else { return }
    queue.append(clean)
    if queue.count > Self.maxQueue { queue.removeFirst(queue.count - Self.maxQueue) }
    scheduleSave()
    if queue.count >= 20 { flush() }
  }

  func flush() {
    guard enabled, !demoRun, let endpoint = Self.endpoint, !sending, !queue.isEmpty, !install.isEmpty, clock() >= retryAt else { return }
    let next = Self.nextBatch(queue, process: processSession)
    let batch = AnalyticsBatch(install: install, version: next.version ?? appVersion,
                               session: next.live ? processSession : nil, events: next.events)
    let generation = sendGeneration
    sending = true
    AnalyticsStore.encoder.async { [weak self] in
      let encoded = batch.encode()
      Task { @MainActor [weak self] in self?.post(encoded, to: endpoint, generation: generation) }
    }
  }

  /// The oldest events that share one app version and one recording process (at most 50).
  /// The session goes only with this process's own events. Rows saved before versions were
  /// kept have neither and go together under this build's version, without a session.
  nonisolated static func nextBatch(_ queue: [[String: Any]], process: String) -> (events: [[String: Any]], version: String?, live: Bool) {
    guard let first = queue.first else { return ([], nil, false) }
    let version = first["v"] as? String, origin = first["g"] as? String
    var events: [[String: Any]] = []
    for event in queue.prefix(maxBatch) {
      guard event["v"] as? String == version, event["g"] as? String == origin else { break }
      events.append(event)
    }
    return (events, version, origin == process)
  }

  private func post(_ encoded: AnalyticsBatch.Encoded, to endpoint: URL, generation: Int) {
    guard generation == sendGeneration, enabled else { return }
    guard let data = encoded.data else {
      // Nothing in this batch can ever be sent (an event over the size limit): drop it.
      sending = false
      guard !encoded.seqs.isEmpty else { return }
      forget(encoded.seqs)
      return flush()
    }
    request = session.dataTask(with: Self.request(data, to: endpoint)) { [weak self] _, response, _ in
      let status = (response as? HTTPURLResponse)?.statusCode ?? 0
      Task { @MainActor in self?.sent(encoded.seqs, status: status, generation: generation) }
    }
    request?.resume()
  }
  private static func request(_ data: Data, to endpoint: URL) -> URLRequest {
    var request = URLRequest(url: endpoint, timeoutInterval: 15)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = data
    return request
  }

  private func sent(_ seqs: [Int], status: Int, generation: Int) {
    guard generation == sendGeneration else { return }
    sending = false
    request = nil
    // Accepted or refused as invalid: either way this batch is done. Offline or a server
    // problem: keep it and wait longer each time (15 s doubling to 5 minutes).
    if status == 202 || status == 400 || status == 413 {
      failures = 0; retryAt = 0
      forget(seqs)
      if status == 202, !queue.isEmpty { flush() }
    } else {
      failures = min(failures + 1, 6)
      retryAt = clock() + min(300, 15 * pow(2, Double(failures - 1)))
    }
    if !sending { finishLastSend() }
  }

  private func forget(_ seqs: [Int]) {
    let done = Set(seqs)
    queue.removeAll { done.contains($0["s"] as? Int ?? 0) }
    scheduleSave()
  }
  /// Saves coalesce: one background write a few seconds after the first change.
  private func scheduleSave() {
    guard !saveScheduled else { return }
    saveScheduled = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
      guard let self, self.saveScheduled else { return }
      self.saveNow()
    }
  }
  /// Hands the current queue to the background writer (also on leaving the foreground).
  func saveNow() {
    saveScheduled = false
    guard enabled, !demoRun else { return }
    store.write(queue, seq: nextSeq)
  }
  /// Tests: waits until queued saves reach UserDefaults.
  func waitForSaves() { store.drain() }

  // MARK: Play time

  /// While a game is connected: 2 minutes of play every 2 minutes, and the 10-minute milestone.
  private var playBanked: TimeInterval = 0, playSince: Date?
  func playing(_ on: Bool) {
    if let since = playSince { playBanked += Date().timeIntervalSince(since) }
    playSince = on ? Date() : nil
    playTimer?.invalidate()
    playTimer = nil
    guard on else { return }
    // Time played keeps counting across reconnects: every full 2 minutes is reported once.
    playTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { _ in
      Task { @MainActor in
        let a = Analytics.shared
        if let since = a.playSince { a.playBanked += Date().timeIntervalSince(since); a.playSince = Date() }
        while a.playBanked >= 120 {
          a.playBanked -= 120
          a.track("play_minutes", ["minutes": 2])
          let total = a.defaults.integer(forKey: "analytics.minutes") + 2
          a.defaults.set(total, forKey: "analytics.minutes")
          if total >= 10 { a.milestone(.played10) }
        }
      }
    }
  }
  func practicing(_ on: Bool, mode: String = "") {
    practiceTimer?.invalidate()
    practiceTimer = nil
    guard on else { return }
    track("practice_start", ["mode": mode])
    milestone(.joined)
    practiceTimer = Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { _ in
      Task { @MainActor in Analytics.shared.track("practice_minutes", ["minutes": 2, "mode": mode]) }
    }
  }

  // MARK: Purchases

  /// The random install ID as the App Store's account token for a purchase (nil when usage data is
  /// off), so the store's later renewals and refunds can be counted with this install.
  var accountToken: UUID? {
    guard enabled, !demoRun, install.count == 32 else { return nil }
    let c = Array(install)
    return UUID(uuidString: [c[0..<8], c[8..<12], c[12..<16], c[16..<20], c[20..<32]].map { String($0) }.joined(separator: "-"))
  }

  /// A completed purchase with the store's transaction IDs; a later transaction of the same
  /// subscription (seen while the app runs) is a renewal, not a new purchase.
  func purchased(_ product: Product, transaction: UInt64, original: UInt64) {
    guard !demoRun else { return }
    var reported = defaults.array(forKey: "analytics.purchases") as? [String] ?? []
    guard !reported.contains(String(transaction)) else { return }
    reported.append(String(transaction))
    defaults.set(Array(reported.suffix(20)), forKey: "analytics.purchases")
    track("purchase", ["product": product.id, "price": NSDecimalNumber(decimal: product.price).doubleValue, "currency": product.priceFormatStyle.currencyCode,
                       "tx": String(transaction), "otx": String(original), "renewal": transaction != original])
    milestone(.purchased)
    flush()
  }

  // MARK: Attribution

  /// Apple Ads' first-party campaign token; no permission prompt or device identifier.
  private func sendAttribution() {
    guard enabled, !demoRun, let token = try? attributionToken() else { return }
    track("attribution", ["adservicesToken": token])
  }

  /// Raises the install's conversion value (bits only ever add), for ad networks' install postbacks.
  func milestone(_ m: Milestone) {
    guard enabled, !demoRun else { return }
    let reached = defaults.integer(forKey: "analytics.skan") | m.rawValue
    guard reached != defaults.integer(forKey: "analytics.skan") || m == .opened else { return }
    defaults.set(reached, forKey: "analytics.skan")
    let coarse: String = reached & Milestone.purchased.rawValue != 0 ? "high" : reached & (Milestone.joined.rawValue | Milestone.played10.rawValue) != 0 ? "medium" : "low"
    let generation = sendGeneration
    Task { [weak self] in
      guard let self, self.enabled, self.sendGeneration == generation else { return }
      await self.reportMilestone(reached, coarse)
    }
  }

  nonisolated private static func updateConversion(_ reached: Int, _ coarse: String) async {
    if #available(iOS 17.4, *) {
      let value: CoarseConversionValue = coarse == "high" ? .high : coarse == "medium" ? .medium : .low
      try? await Postback.updateConversionValue(reached, coarseConversionValue: value, lockPostback: false)
    } else {
      let value: SKAdNetwork.CoarseConversionValue = coarse == "high" ? .high : coarse == "medium" ? .medium : .low
      try? await SKAdNetwork.updatePostbackConversionValue(reached, coarseValue: value, lockWindow: false)
    }
  }
}
