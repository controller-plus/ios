import XCTest
@testable import ControllerPlus

private final class AnalyticsProtocol: URLProtocol {
  static var receive: ((URLRequest) -> Void)?
  static func body(_ request: URLRequest) -> Data {
    if let body = request.httpBody { return body }
    guard let stream = request.httpBodyStream else { return Data() }
    stream.open()
    defer { stream.close() }
    var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
      let count = stream.read(&buffer, maxLength: buffer.count)
      if count <= 0 { break }
      data.append(buffer, count: count)
    }
    return data
  }
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    Self.receive?(request)
    client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 202, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data())
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

final class AnalyticsPrivacyTests: XCTestCase {
  @MainActor func testLegacyAttributionIsCleanedBeforeUsageIsSent() async throws {
    let suite = "analytics-test-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    let endpoint = Analytics.endpoint
    defer { defaults.removePersistentDomain(forName: suite); Analytics.endpoint = endpoint; AnalyticsProtocol.receive = nil }
    let install = String(repeating: "a", count: 32)
    defaults.set(install, forKey: "analytics.install")
    // These unused legacy values can have any type; they must never restart ID collection.
    defaults.set("old-value", forKey: "analytics.asked")
    defaults.set(true, forKey: "analytics.sent")
    defaults.set([
      ["n": "attribution", "t": 1, "p": ["adid": "old-id", "attStatus": "allowed"]],
      ["n": "attribution", "t": 2, "p": ["adservicesToken": "campaign-token", "attStatus": "denied"]],
      ["n": "join", "t": 3]
    ], forKey: "analytics.queue")
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [AnalyticsProtocol.self]
    let session = URLSession(configuration: config)
    defer { session.invalidateAndCancel() }
    let analytics = Analytics(defaults: defaults, session: session, launchArguments: [], attributionToken: {
      XCTFail("An existing install must not request attribution again"); return "unexpected"
    }, reportMilestone: { _, _ in })
    Analytics.endpoint = URL(string: "https://analytics.invalid/api/events")!
    // The saved rows predate per-event versions: they go in their own batch, then this run's.
    let sent = expectation(description: "usage reaches the transport")
    sent.expectedFulfillmentCount = 2
    let lock = NSLock()
    var bodies: [(json: [String: Any], text: String)] = []
    AnalyticsProtocol.receive = { request in
      XCTAssertEqual(request.url?.host, "analytics.invalid")
      let data = AnalyticsProtocol.body(request)
      let body = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
      lock.withLock { bodies.append((body, String(decoding: data, as: UTF8.self))) }
      sent.fulfill()
    }
    analytics.start()
    let saved = defaults.array(forKey: "analytics.queue") as! [[String: Any]]
    XCTAssertEqual(saved.count, 2, "Migration must be saved before the first flush")
    analytics.track("practice_start", ["mode": "wheel"])
    analytics.flush()
    await fulfillment(of: [sent], timeout: 3)
    let received = lock.withLock { bodies }
    XCTAssertEqual(received.map { ($0.json["events"] as! [[String: Any]]).compactMap { $0["n"] as? String } },
                   [["attribution", "join"], ["app_open", "practice_start"]])
    guard received.count == 2 else { return XCTFail("expected two batches, got \(received.count)") }
    for body in received {
      XCTAssertEqual(body.json["install"] as? String, install)
      XCTAssertFalse(body.text.contains("attStatus"))
      XCTAssertFalse(body.text.contains("adid"))
    }
    XCTAssertEqual((received[0].json["events"] as! [[String: Any]])[0]["p"] as? [String: String], ["adservicesToken": "campaign-token"])
    XCTAssertNil(received[0].json["session"], "legacy rows never carry this process's session")
    XCTAssertEqual(received[1].json["session"] as? String, analytics.processSession)
    XCTAssertEqual(analytics.install, install)
  }

  @MainActor func testUsageDataOffClearsQueueAndStopsEventsAndAttribution() async {
    let suite = "analytics-test-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    let endpoint = Analytics.endpoint
    defer { defaults.removePersistentDomain(forName: suite); Analytics.endpoint = endpoint; AnalyticsProtocol.receive = nil }
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [AnalyticsProtocol.self]
    let session = URLSession(configuration: config)
    defer { session.invalidateAndCancel() }
    let forbidden = expectation(description: "disabled analytics never sends")
    forbidden.isInverted = true
    AnalyticsProtocol.receive = { _ in forbidden.fulfill() }
    var tokens = 0, milestones = 0
    let analytics = Analytics(defaults: defaults, session: session, launchArguments: [], attributionToken: {
      tokens += 1; return "campaign-token"
    }, reportMilestone: { _, _ in milestones += 1 })
    Analytics.endpoint = URL(string: "https://analytics.invalid/api/events")!
    analytics.enabled = false
    // An old queue on a disabled installation is discarded, including otherwise valid usage.
    defaults.set([["n": "join", "t": 1]], forKey: "analytics.queue")
    analytics.start()
    analytics.track("join")
    analytics.flush()
    XCTAssertEqual(tokens, 0)
    XCTAssertEqual(milestones, 0)
    XCTAssertNil(analytics.accountToken)
    XCTAssertEqual(defaults.array(forKey: "analytics.queue")?.count, 0)
    analytics.enabled = true
    analytics.track("join")
    analytics.enabled = false
    analytics.flush()
    XCTAssertEqual(defaults.array(forKey: "analytics.queue")?.count, 0)
    await fulfillment(of: [forbidden], timeout: 0.2)
  }

  @MainActor func testNewAttributionContainsOnlyAppleCampaignToken() async throws {
    let suite = "analytics-test-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    let endpoint = Analytics.endpoint
    defer { defaults.removePersistentDomain(forName: suite); Analytics.endpoint = endpoint; AnalyticsProtocol.receive = nil }
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [AnalyticsProtocol.self]
    let session = URLSession(configuration: config)
    defer { session.invalidateAndCancel() }
    var calls = 0
    let analytics = Analytics(defaults: defaults, session: session, launchArguments: [], attributionToken: {
      calls += 1; return "campaign-token"
    }, reportMilestone: { _, _ in })
    Analytics.endpoint = URL(string: "https://analytics.invalid/api/events")!
    let sent = expectation(description: "first launch sends only the campaign token")
    AnalyticsProtocol.receive = { request in
      let body = try! JSONSerialization.jsonObject(with: AnalyticsProtocol.body(request)) as! [String: Any]
      let events = body["events"] as! [[String: Any]]
      XCTAssertEqual(events.compactMap { $0["n"] as? String }, ["first_open", "attribution", "app_open"])
      XCTAssertEqual(events[1]["p"] as? [String: String], ["adservicesToken": "campaign-token"])
      sent.fulfill()
    }
    analytics.start()
    analytics.flush()
    await fulfillment(of: [sent], timeout: 3)
    XCTAssertEqual(calls, 1)
    XCTAssertEqual(analytics.install.count, 32)
    XCTAssertNotNil(analytics.accountToken)
    analytics.enabled = false
  }

  @MainActor func testDisablingUsageCancelsAMilestoneWaitingToRun() async {
    let suite = "analytics-test-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    var calls = 0
    let analytics = Analytics(defaults: defaults, launchArguments: [], attributionToken: { "token" },
                              reportMilestone: { _, _ in calls += 1 })
    analytics.milestone(.joined)
    analytics.enabled = false
    analytics.enabled = true
    await Task.yield()
    XCTAssertEqual(calls, 0, "A queued milestone stays cancelled even after re-enabling")
  }

}
