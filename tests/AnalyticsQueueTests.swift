import UIKit
import XCTest
@testable import ControllerPlus

/// Answers every analytics POST locally with the next queued status (202 when none are left).
private final class QueueProtocol: URLProtocol {
  static var statuses: [Int] = []
  static var bodies: [[String: Any]] = []
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    var data = request.httpBody ?? Data()
    if data.isEmpty, let stream = request.httpBodyStream {
      stream.open(); defer { stream.close() }
      var buffer = [UInt8](repeating: 0, count: 4096)
      while stream.hasBytesAvailable { let n = stream.read(&buffer, maxLength: buffer.count); if n <= 0 { break }; data.append(buffer, count: n) }
    }
    let status = DispatchQueue.main.sync { () -> Int in
      Self.bodies.append((try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:])
      return Self.statuses.isEmpty ? 202 : Self.statuses.removeFirst()
    }
    client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data())
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

/// Answers without the main queue, which waits while the app is being closed.
private final class LastSendProtocol: URLProtocol {
  private static let lock = NSLock()
  private static var status = 202, count = 0
  static func answer(_ status: Int) { lock.withLock { Self.status = status; count = 0 } }
  static var requests: Int { lock.withLock { count } }
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    let status = Self.lock.withLock { () -> Int in Self.count += 1; return Self.status }
    client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data())
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

@MainActor final class AnalyticsQueueTests: XCTestCase {
  private var suite = "", defaults: UserDefaults!, session: URLSession!, endpoint: URL?, language: (() -> String?)!
  private var now = 1000.0

  override func setUp() async throws {
    suite = "analytics-queue-" + UUID().uuidString
    defaults = UserDefaults(suiteName: suite)!
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [QueueProtocol.self]
    session = URLSession(configuration: config)
    endpoint = Analytics.endpoint
    language = Analytics.language
    Analytics.endpoint = URL(string: "https://analytics.invalid/api/events")!
    QueueProtocol.statuses = []; QueueProtocol.bodies = []
  }
  override func tearDown() async throws {
    session.invalidateAndCancel()
    defaults.removePersistentDomain(forName: suite)
    Analytics.endpoint = endpoint
    Analytics.language = language
  }
  private func make() -> Analytics {
    Analytics(defaults: defaults, session: session, launchArguments: [], attributionToken: { "campaign-token" },
              reportMilestone: { _, _ in }, clock: { [unowned self] in self.now })
  }
  private func until(_ what: String, _ condition: () -> Bool) async {
    for _ in 0..<300 where !condition() { try? await Task.sleep(nanoseconds: 10_000_000) }
    XCTAssertTrue(condition(), what)
  }
  private var savedCount: Int { defaults.array(forKey: "analytics.queue")?.count ?? -1 }

  func testClosingTheAppSendsItsLastEventsOnceOrKeepsThem() {
    for (status, delivered) in [(202, true), (503, false)] {
      defaults.removePersistentDomain(forName: suite)
      LastSendProtocol.answer(status)
      let config = URLSessionConfiguration.ephemeral
      config.protocolClasses = [LastSendProtocol.self]
      let direct = URLSession(configuration: config)
      let a = Analytics(defaults: defaults, session: direct, launchArguments: [], attributionToken: { "campaign-token" },
                        reportMilestone: { _, _ in }, clock: { 1000 })
      a.start()
      a.track("visit_end", ["rid": "abcdefgh", "s": 3])
      let waiting = a.pendingEvents.count
      a.closing()
      XCTAssertEqual(LastSendProtocol.requests, 1, "sent before it returned")
      XCTAssertEqual(a.pendingEvents.count, delivered ? 0 : waiting)
      XCTAssertEqual(savedCount, delivered ? 0 : waiting, "the phone keeps exactly what the server does not have")
      direct.invalidateAndCancel()
    }
  }
  func testLeavingTheForegroundKeepsWhatTheLastObserverAdds() async {
    Analytics.endpoint = nil
    let a = make()
    a.start()
    let before = a.pendingEvents.count
    a.backgrounded()
    a.track("visit_end", ["rid": "abcdefgh", "s": 3])
    await until("the event added in the same moment is saved too") { a.waitForSaves(); return self.savedCount == before + 1 }
    XCTAssertTrue(a.firstRun)
    XCTAssertFalse({ let again = make(); again.start(); return again.firstRun }(), "the second process is not the first one")
  }
  func testRecordingNeverWritesPerEventAndSavesCoalesce() {
    Analytics.endpoint = nil
    let a = make()
    a.start()
    let before = savedCount
    for i in 0..<15 { a.track("mode_change", ["mode": "wheel", "i": i]) }
    XCTAssertEqual(savedCount, before, "nothing is written while recording")
    XCTAssertEqual(defaults.integer(forKey: "analytics.seq"), 0, "the sequence is no longer saved per event")
    a.saveNow()
    a.waitForSaves()
    XCTAssertEqual(savedCount, 18)
    XCTAssertEqual(defaults.integer(forKey: "analytics.seq"), 18)
    // The next launch continues the order after an upgrade or a kill.
    let b = make()
    b.start()
    XCTAssertEqual(b.pendingEvents.compactMap { $0["s"] as? Int }, Array(1...19))
    XCTAssertEqual(b.pendingEvents.last?["n"] as? String, "app_open")
  }

  func testOptOutWinsOverASaveAlreadyQueued() {
    Analytics.endpoint = nil
    let a = make()
    a.start()
    a.track("join")
    a.saveNow()
    a.enabled = false
    a.waitForSaves()
    XCTAssertEqual(savedCount, 0)
    a.track("join")
    a.saveNow()
    a.waitForSaves()
    XCTAssertEqual(savedCount, 0)
    XCTAssertTrue(a.pendingEvents.isEmpty)
    let b = make()
    b.start()
    XCTAssertTrue(b.pendingEvents.isEmpty, "a disabled install restores nothing")
  }

  func testBatchesStayWithinCountAndByteLimits() throws {
    let big = String(repeating: "x", count: 1000)
    let events = (1...60).map { ["n": "mode_change", "t": $0, "s": $0, "v": "1.0.0", "g": "abcdefgh", "p": ["v": big]] as [String: Any] }
    let encoded = AnalyticsBatch(install: "i", version: "1.0.0", session: "abcdefgh", events: Array(events.prefix(50))).encode()
    let data = try XCTUnwrap(encoded.data)
    XCTAssertLessThanOrEqual(data.count, Analytics.maxBytes)
    XCTAssertEqual(encoded.seqs, Array(1...25), "halved until the body fits")
    let body = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    XCTAssertEqual(body["session"] as? String, "abcdefgh")
    for key in ["s", "v", "g"] { XCTAssertNil((body["events"] as! [[String: Any]])[0][key], "\(key) stays on the phone") }
    XCTAssertNotNil(((body["events"] as! [[String: Any]])[0]["p"] as? [String: Any])?["v"], "an event's own props are untouched")
    let huge = AnalyticsBatch(install: "i", version: "1.0.0", session: nil, events: [["n": "x", "t": 1, "s": 9, "p": ["v": String(repeating: "y", count: 40000)]]]).encode()
    XCTAssertNil(huge.data)
    XCTAssertEqual(huge.seqs, [9])
  }

  func testOfflineSendsBackOffAndKeepEverything() async {
    QueueProtocol.statuses = [503]
    let a = make()
    a.start()
    a.flush()
    await until("the first send fails") { QueueProtocol.bodies.count == 1 }
    try? await Task.sleep(nanoseconds: 50_000_000)
    XCTAssertEqual(a.pendingEvents.count, 3, "kept for later")
    a.flush()
    try? await Task.sleep(nanoseconds: 100_000_000)
    XCTAssertEqual(QueueProtocol.bodies.count, 1, "no retry before the backoff ends")
    now += 16
    a.flush()
    await until("delivered after the backoff") { a.pendingEvents.isEmpty }
    XCTAssertEqual(QueueProtocol.bodies.count, 2)
    let names = (QueueProtocol.bodies[1]["events"] as? [[String: Any]])?.compactMap { $0["n"] as? String }
    XCTAssertEqual(names, ["first_open", "attribution", "app_open"])
  }

  func testOnlyThisProcessesEventsCarryTheSession() async throws {
    defaults.set(String(repeating: "b", count: 32), forKey: "analytics.install")
    defaults.set([["n": "join", "t": 1, "s": 1]], forKey: "analytics.queue")
    defaults.set(1, forKey: "analytics.seq")
    let a = make()
    a.start()
    a.flush()
    await until("restored batch sent") { a.pendingEvents.isEmpty }
    XCTAssertNil(QueueProtocol.bodies[0]["session"], "an earlier process's event is not this session")
    a.track("join")
    a.flush()
    await until("live batch sent") { QueueProtocol.bodies.count == 2 }
    let session = try XCTUnwrap(QueueProtocol.bodies[1]["session"] as? String)
    XCTAssertTrue(PerfLimits.isRid(session))
    XCTAssertEqual(session, a.processSession)
  }

  func testAppOpenCarriesTheEnvironment() {
    Analytics.endpoint = nil
    Analytics.language = { "zh-Hant-HK" }
    let a = make()
    a.start()
    for name in ["first_open", "app_open"] {
      let p = a.pendingEvents.first { $0["n"] as? String == name }?["p"] as? [String: Any] ?? [:]
      XCTAssertEqual(p["lang"] as? String, "zh-Hant-HK", name)
      XCTAssertNotNil(p["env"] as? String, name)
      XCTAssertTrue(["ios", "mac"].contains(p["os"] as? String ?? ""), name)
      XCTAssertTrue(["phone", "tablet", "computer", "other"].contains(p["device"] as? String ?? ""), name)
      XCTAssertNil(p["screen"], "launch events have no screen")
    }
  }

  func testHealthFollowsUsageDataAndCarriesNoConnectionDetails() throws {
    Analytics.language = { "tr" }
    let a = make()
    a.start()
    a.healthEnabled = true
    var media = 50.0
    let perf = AppPerformance(analytics: a, defaults: defaults, now: { media })
    perf.applicationState = { .inactive }
    perf.screen = { "wheel" }
    perf.start()
    defer { perf.stop() }
    for ms in [40.0, 40, 200] { perf.roundTrip(ms, route: "local") }
    perf.roundTrip(10, route: "relay")
    perf.reconnected()
    perf.disconnected()
    let links = a.pendingEvents.filter { $0["n"] as? String == "perf_link" }.compactMap { $0["p"] as? [String: Any] }
    XCTAssertEqual(links.count, 2)
    XCTAssertEqual(links[0]["route"] as? String, "local")
    XCTAssertEqual(links[0]["samples"] as? Int, 3)
    XCTAssertEqual(links[0]["totalMs"] as? Int, 280)
    XCTAssertEqual(links[0]["slow"] as? Int, 1)
    XCTAssertEqual(links[1]["route"] as? String, "relay")
    XCTAssertEqual(links[1]["reconnects"] as? Int, 1)
    XCTAssertEqual(links[1]["screen"] as? String, "wheel")
    XCTAssertEqual(links[1]["lang"] as? String, "tr")
    let allowed: Set<String> = ["route", "samples", "totalMs", "maxMs", "slow", "reconnects", "rid", "build", "env", "os", "osMajor", "device", "lang", "screen"]
    XCTAssertTrue(Set(links[1].keys).isSubset(of: allowed), "\(links[1].keys)")

    // An OS report about a crash after Crash reports was turned on.
    let on = try XCTUnwrap(a.healthSince)
    let crash = ExitReport(cause: .crash, signal: 11, build: "7", version: "1.0.0", windowStart: on + 100, windowEnd: on + 200)
    perf.received([crash])
    perf.received([crash])
    let exits = a.pendingEvents.filter { $0["n"] as? String == "perf_exit" }.compactMap { $0["p"] as? [String: Any] }
    XCTAssertEqual(exits.count, 1, "redelivery is dropped")
    let exit = try XCTUnwrap(exits.first)
    XCTAssertTrue(PerfLimits.isRid(exit["rid"] as? String ?? ""))
    XCTAssertEqual(exit["affectedBuild"] as? String, "7")
    XCTAssertNil(exit["screen"], "an OS report is not tied to the current screen")

    a.enabled = false
    XCTAssertTrue(a.pendingEvents.isEmpty)
    perf.roundTrip(30, route: "local")
    perf.disconnected()
    perf.received([ExitReport(cause: .hang, durationMs: 900, windowStart: 300, windowEnd: 400)])
    XCTAssertTrue(a.pendingEvents.isEmpty, "nothing is measured while usage data is off")

    a.enabled = true
    XCTAssertFalse(a.healthEnabled, "Usage data back on leaves Crash reports off")
    perf.received([ExitReport(cause: .memory, count: 2, windowStart: 9e9, windowEnd: 9e9 + 5)])
    XCTAssertTrue(a.pendingEvents.filter { $0["n"] as? String == "perf_exit" }.isEmpty)
    a.healthEnabled = true
    let since = try XCTUnwrap(a.healthSince)
    perf.received([ExitReport(cause: .hang, durationMs: 900, windowStart: since - 3600, windowEnd: since + 1)])
    XCTAssertTrue(a.pendingEvents.filter { $0["n"] as? String == "perf_exit" }.isEmpty, "a report from before turning it back on stays unsent")
    perf.received([ExitReport(cause: .memory, count: 2, windowStart: since + 5, windowEnd: since + 10)])
    XCTAssertEqual(a.pendingEvents.filter { $0["n"] as? String == "perf_exit" }.count, 1)
    media += 1
  }

  func testRecordingCostOnTheMainThread() {
    Analytics.endpoint = nil
    let a = make()
    a.start()
    a.healthEnabled = true
    let n = 5000
    let begin = ProcessInfo.processInfo.systemUptime
    for i in 0..<n { a.track("perf_link", ["route": "local", "samples": i, "totalMs": i * 20, "maxMs": 90, "slow": 0]) }
    let perEvent = (ProcessInfo.processInfo.systemUptime - begin) / Double(n) * 1e6
    let batch = AnalyticsBatch(install: a.install, version: "1.0.0", session: nil, events: Array(a.pendingEvents.prefix(50)))
    let begin2 = ProcessInfo.processInfo.systemUptime
    let encoded = batch.encode()
    let encodeMs = (ProcessInfo.processInfo.systemUptime - begin2) * 1000
    print(String(format: "PERF track %.2f us per event on the main thread; 50-event batch encoded off-main in %.2f ms (%d bytes)", perEvent, encodeMs, encoded.data?.count ?? 0))
    XCTAssertEqual(a.pendingEvents.count, Analytics.maxQueue)
    XCTAssertLessThan(perEvent, 200)
  }

  // MARK: QA corrections (version per event, rid per record, launch and demo gating, background order)

  private func names(_ body: [String: Any]) -> [String] { (body["events"] as? [[String: Any]] ?? []).compactMap { $0["n"] as? String } }
  /// The i-th posted body, empty when there is none (a failure, not a crash).
  private func sent(_ i: Int) -> [String: Any] { QueueProtocol.bodies.indices.contains(i) ? QueueProtocol.bodies[i] : [:] }

  func testQueuedEventsKeepTheirVersionAndABatchNeverMixesVersionsOrProcesses() async throws {
    defaults.set(String(repeating: "c", count: 32), forKey: "analytics.install")
    // A run of 1.0.0 saves its events, then the app is updated before they are sent.
    Analytics.endpoint = nil
    let old = make()
    old.appVersion = "1.0.0"
    old.start()
    old.healthEnabled = true
    old.track("perf_link", ["route": "local", "samples": 3, "rid": "oldrecord1"])
    old.saveNow()
    old.waitForSaves()
    let oldProcess = old.processSession
    // Rows from before versions were saved (none, or a malformed one) and another 1.0.0 process.
    var saved = defaults.array(forKey: "analytics.queue") as! [[String: Any]]
    saved.insert(["n": "join", "t": 1, "s": 80, "g": 5], at: 0)
    saved.insert(["n": "join", "t": 1], at: 0)
    saved.append(["n": "join", "t": 2, "s": 90, "v": "1.0.0", "g": "anotherprocess"])
    defaults.set(saved, forKey: "analytics.queue")
    defaults.set(90, forKey: "analytics.seq")

    Analytics.endpoint = URL(string: "https://analytics.invalid/api/events")!
    let new = make()
    new.appVersion = "1.1.0"
    new.start()
    let restored = new.pendingEvents
    XCTAssertEqual(restored.compactMap { $0["v"] as? String }, ["1.0.0", "1.0.0", "1.0.0", "1.1.0"], "versions survive the restore; legacy rows get none")
    XCTAssertNil(restored[1]["g"], "a malformed process key is dropped")
    new.flush()
    await until("every group sent") { new.pendingEvents.isEmpty && QueueProtocol.bodies.count == 4 }
    let bodies = QueueProtocol.bodies
    XCTAssertEqual(bodies.map(names), [["join", "join"], ["app_open", "perf_link"], ["join"], ["app_open"]])
    XCTAssertEqual(bodies.compactMap { $0["version"] as? String }, ["1.1.0", "1.0.0", "1.0.0", "1.1.0"],
                   "only legacy rows, which saved no version, fall back to this build's")
    XCTAssertEqual(bodies.map { $0["session"] as? String }, [nil, nil, nil, new.processSession], "a restored batch never gets the new process's session")
    XCTAssertNotEqual(oldProcess, new.processSession)
    for body in bodies {
      for event in body["events"] as! [[String: Any]] {
        XCTAssertTrue(Set(event.keys).isSubset(of: ["n", "t", "p"]), "\(event.keys)")
      }
    }
    // Batching itself, without the transport.
    let queue: [[String: Any]] = [["n": "a", "s": 1, "v": "2.0.0", "g": "p1"], ["n": "b", "s": 2, "v": "2.0.0", "g": "p1"],
                                  ["n": "c", "s": 3, "v": "2.0.1", "g": "p1"]]
    let first = Analytics.nextBatch(queue, process: "p1")
    XCTAssertEqual(first.events.count, 2)
    XCTAssertEqual(first.version, "2.0.0")
    XCTAssertTrue(first.live)
    XCTAssertFalse(Analytics.nextBatch(Array(queue.dropFirst(2)), process: "p2").live)
  }

  func testEveryHealthRecordKeepsOneRidAcrossResendsAndRestarts() async throws {
    // No launch time: a test host started moments ago would add one while the batch is sent.
    let launch = AppPerformance.launchStart
    AppPerformance.launchStart = nil
    defer { AppPerformance.launchStart = launch }
    QueueProtocol.statuses = [503]
    let a = make()
    a.start()
    a.healthEnabled = true
    let on = try XCTUnwrap(a.healthSince)
    let perf = AppPerformance(analytics: a, defaults: defaults, now: { 50 })
    perf.applicationState = { .inactive }
    perf.start()
    defer { perf.stop() }
    perf.roundTrip(40, route: "local")
    perf.roundTrip(20, route: "relay")
    perf.disconnected()
    perf.received([ExitReport(cause: .crash, signal: 11, windowStart: on + 100, windowEnd: on + 200)])
    func rids(_ events: [[String: Any]]) -> [String: String] {
      var out: [String: String] = [:]
      for e in events where (e["n"] as? String ?? "").hasPrefix("perf_") {
        let p = e["p"] as? [String: Any] ?? [:]
        out[(e["n"] as? String ?? "") + "/" + ((p["route"] as? String) ?? (p["cause"] as? String) ?? "")] = p["rid"] as? String
      }
      return out
    }
    let queued = rids(a.pendingEvents)
    XCTAssertEqual(queued.count, 3)
    XCTAssertTrue(queued.values.allSatisfy(PerfLimits.isRid))
    XCTAssertEqual(Set(queued.values).count, 3, "each record has its own rid")
    a.flush()
    await until("first send lost") { QueueProtocol.bodies.count == 1 }
    // The batch never arrives: the next launch restores the saved queue and sends it again.
    a.saveNow()
    a.waitForSaves()
    let b = make()
    b.start()
    XCTAssertEqual(rids(b.pendingEvents), queued, "the saved records keep their rid")
    b.flush()
    await until("resent") { b.pendingEvents.isEmpty }
    let sentAgain = QueueProtocol.bodies.dropFirst().flatMap { $0["events"] as? [[String: Any]] ?? [] }
    XCTAssertEqual(rids(sent(0)["events"] as? [[String: Any]] ?? []), queued)
    XCTAssertEqual(rids(sentAgain), queued, "a resend is the same records, so the server can count them once")
  }

  func testLaunchIsNotMeasuredWhenUsageDataIsTurnedOnLater() async {
    let start = AppPerformance.launchStart
    defer { AppPerformance.launchStart = start }
    AppPerformance.launchStart = CACurrentMediaTime() - 600
    let a = make()
    a.enabled = false
    a.start()
    let perf = AppPerformance(analytics: a, defaults: defaults)
    perf.applicationState = { .inactive }
    perf.start()
    defer { perf.stop() }
    XCTAssertFalse(perf.launchPending, "not collecting at launch: there is no launch to measure")
    a.enabled = true
    a.healthEnabled = true
    XCTAssertTrue(a.healthCollecting)
    XCTAssertFalse(perf.launchPending, "turning usage data on much later never measures time since launch as a launch")
    try? await Task.sleep(nanoseconds: 200_000_000)
    XCTAssertTrue(a.pendingEvents.filter { $0["n"] as? String == "perf_launch" }.isEmpty)

    // Control: collecting from launch (both switches saved on) still measures it.
    AppPerformance.launchStart = CACurrentMediaTime()
    let other = make()
    other.start()
    let measured = AppPerformance(analytics: other, defaults: defaults)
    measured.applicationState = { .inactive }
    measured.start()
    XCTAssertTrue(measured.launchPending)
    measured.stop()
  }

  func testDemoRunsRecordSaveAndSendNothing() async {
    let earlier: [[String: Any]] = [["n": "join", "t": 1, "s": 1, "v": "1.0.0", "g": "earlierprocess"]]
    defaults.set(true, forKey: "analytics.health")
    defaults.set(earlier, forKey: "analytics.queue")
    defaults.set(1, forKey: "analytics.seq")
    var tokens = 0, milestones = 0
    let a = Analytics(defaults: defaults, session: session, launchArguments: ["ControllerPlus", "--demo"],
                      attributionToken: { tokens += 1; return "campaign-token" },
                      reportMilestone: { _, _ in milestones += 1 }, clock: { [unowned self] in self.now })
    a.track("join")
    a.start()
    XCTAssertNil(Analytics.endpoint, "a demo run has nowhere to send")
    // Later calls in the same run, as the app makes them, including with an endpoint put back.
    Analytics.endpoint = URL(string: "https://analytics.invalid/api/events")!
    a.track("mode_change", ["mode": "wheel"])
    a.milestone(.joined)
    a.saveNow()
    a.flush()
    a.waitForSaves()
    let perf = AppPerformance(analytics: a, defaults: defaults)
    perf.applicationState = { .inactive }
    perf.start()
    perf.roundTrip(30, route: "local")
    perf.disconnected()
    perf.background(reason: "background")
    perf.stop()
    try? await Task.sleep(nanoseconds: 200_000_000)
    a.waitForSaves()
    XCTAssertTrue(a.pendingEvents.isEmpty)
    XCTAssertEqual(tokens, 0, "no campaign token is read")
    XCTAssertEqual(milestones, 0, "no conversion value is reported")
    XCTAssertNil(a.accountToken)
    XCTAssertTrue(QueueProtocol.bodies.isEmpty)
    let after = defaults.array(forKey: "analytics.queue") as? [[String: Any]] ?? []
    XCTAssertEqual(after.compactMap { $0["g"] as? String }, ["earlierprocess"], "the saved queue is left exactly as it was for the next real launch")
    XCTAssertEqual(defaults.integer(forKey: "analytics.seq"), 1)
  }

  func testLastHealthSummariesAreSavedWhicheverBackgroundObserverRunsFirst() async {
    let a = make()
    a.start()
    a.healthEnabled = true
    let perf = AppPerformance(analytics: a, defaults: defaults, now: { 50 })
    perf.applicationState = { .inactive }
    perf.start()
    defer { perf.stop() }
    func savedNames() -> [String] { (defaults.array(forKey: "analytics.queue") as? [[String: Any]] ?? []).compactMap { $0["n"] as? String } }

    // Analytics handles the notification first, health second.
    perf.roundTrip(40, route: "local")
    a.backgrounded()
    perf.background(reason: "background")
    a.waitForSaves()
    XCTAssertTrue(savedNames().contains("perf_link"), "health's last summary is on disk although analytics saved first")
    await until("the deferred send includes it") { QueueProtocol.bodies.count == 1 }
    XCTAssertTrue(names(sent(0)).contains("perf_link"), "the background send waits for every observer")
    await until("delivered") { a.pendingEvents.isEmpty }

    // Health first, analytics second.
    perf.roundTrip(25, route: "relay")
    perf.background(reason: "background")
    a.backgrounded()
    a.waitForSaves()
    XCTAssertTrue(savedNames().contains("perf_link"))
    await until("sent") { QueueProtocol.bodies.count == 2 }
    XCTAssertEqual(names(sent(1)), ["perf_link"])
    await until("delivered") { a.pendingEvents.isEmpty }

    // The real notification, with both observers registered.
    perf.roundTrip(30, route: "local")
    NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
    a.waitForSaves()
    XCTAssertTrue(savedNames().contains("perf_link"))
    await until("sent after the notification") { QueueProtocol.bodies.count == 3 }
    XCTAssertEqual(names(sent(2)), ["perf_link"])
  }
}
