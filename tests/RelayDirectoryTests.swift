import XCTest
@testable import ControllerPlus

/// A directory server that answers what the test sets and counts every fetch.
private final class DirectoryStub: @unchecked Sendable {
  private let lock = NSLock()
  private var count = 0, seen = [URLRequest](), wait = 0.0
  private var next: Result<RelayDirectory.Reply, Error>
  init(_ json: String) { next = .success(Self.reply(json)) }
  static func reply(_ json: String, status: Int = 200, url: URL? = RelayDirectory.address) -> RelayDirectory.Reply {
    RelayDirectory.Reply(status: status, url: url, body: Data(json.utf8))
  }
  func answer(_ json: String, status: Int = 200, url: URL? = RelayDirectory.address) {
    lock.withLock { next = .success(Self.reply(json, status: status, url: url)); wait = 0 }
  }
  func fail() { lock.withLock { next = .failure(URLError(.notConnectedToInternet)); wait = 0 } }
  func slow(_ seconds: Double) { lock.withLock { wait = seconds } }
  var calls: Int { lock.withLock { count } }
  var requests: [URLRequest] { lock.withLock { seen } }
  var fetch: RelayDirectory.Fetch {
    { [self] request in
      let (result, wait) = lock.withLock { () -> (Result<RelayDirectory.Reply, Error>, Double) in
        count += 1; seen.append(request); return (next, wait)
      }
      if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
      return try result.get()
    }
  }
}

private final class TestClock: @unchecked Sendable {
  private let lock = NSLock()
  private var value = Date(timeIntervalSince1970: 1_800_000_000)
  var now: Date { lock.withLock { value } }
  func advance(_ seconds: TimeInterval) { lock.withLock { value += seconds } }
  var read: @Sendable () -> Date { { [self] in now } }
}

/// A relay or computer socket that answers with queued frames and records what the phone sent.
private final class MoveSocket: SessionCandidate, @unchecked Sendable {
  let url: URL?
  private let lock = NSLock()
  private var queue = [String](), sentText = [String](), isClosed = false
  var maximumMessageSize = 0
  var closeCode = URLSessionWebSocketTask.CloseCode.normalClosure
  init(_ url: URL?, frames: [String]) { self.url = url; queue = frames }
  var closed: Bool { lock.withLock { isClosed } }
  var sent: [String] { lock.withLock { sentText } }
  var pending: Int { lock.withLock { queue.count } }
  func push(_ frame: String) { lock.withLock { queue.append(frame) } }
  func frames(_ type: String) -> [[String: Any]] {
    sent.compactMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any] }.filter { $0["type"] as? String == type }
  }
  func resume() {}
  func send(_ message: URLSessionWebSocketTask.Message, completionHandler: @escaping @Sendable (Error?) -> Void) {
    if case let .string(text) = message { lock.withLock { if !isClosed { sentText.append(text) } } }
    completionHandler(nil)
  }
  func cancel(with code: URLSessionWebSocketTask.CloseCode, reason: Data?) { lock.withLock { isClosed = true; closeCode = code } }
  func receive() async throws -> URLSessionWebSocketTask.Message {
    while true {
      let (done, frame) = lock.withLock { () -> (Bool, String?) in
        if isClosed { return (true, nil) }
        return (false, queue.isEmpty ? nil : queue.removeFirst())
      }
      if done { throw NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled) }
      if let frame { return .string(frame) }
      try await Task.sleep(for: .milliseconds(2))
    }
  }
  var hello: [String: Any]? {
    sent.lazy.compactMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any] }
      .first { $0["type"] as? String == "hello" }
  }
}

/// A session whose sockets go nowhere: each new socket gets the frames queued for its host.
@MainActor private final class Mover {
  let session = ControllerSession(observeNetwork: false)
  var sockets = [MoveSocket]()
  var replies = [String: [String]]()
  init() {
    session.socketFactory = { [unowned self] _, request in
      let socket = MoveSocket(request.url, frames: replies[request.url?.host ?? ""] ?? [])
      sockets.append(socket)
      return socket
    }
  }
  var hosts: [String?] { sockets.map { $0.url?.host } }
}

final class RelayDirectoryTests: XCTestCase {
  private var suites = [String]()
  private var original: RelayDirectory?
  private let welcome = #"{"v":1,"type":"welcome","role":"player","playerId":"p1","wire":1,"resume":"seat-1"}"#
  private let token = String(repeating: "t", count: 24), relayToken = String(repeating: "q", count: 24)
  private let secret = String(repeating: "s", count: 43), address = String(repeating: "r", count: 22)

  override func tearDown() {
    if let original { RelayDirectory.shared = original }
    for name in suites { UserDefaults().removePersistentDomain(forName: name) }
    super.tearDown()
  }
  private func store() -> UserDefaults {
    let name = "relay-directory-tests-" + UUID().uuidString
    suites.append(name)
    return UserDefaults(suiteName: name)!
  }
  private func directory(_ stub: DirectoryStub?, store: UserDefaults? = nil, clock: TestClock = TestClock(),
    timeout: TimeInterval = 2, listed: [String] = []) -> RelayDirectory
  {
    RelayDirectory(defaults: store ?? self.store(), key: "relays", listed: listed, fetch: stub?.fetch, timeout: timeout, clock: clock.read)
  }
  private func install(_ directory: RelayDirectory) {
    if original == nil { original = RelayDirectory.shared }
    RelayDirectory.shared = directory
  }
  private func json(_ origins: [String], v: Any = 1, maxAge: Any? = nil) -> String {
    let relays = origins.enumerated().map { ["id": "r\($0.offset)", "region": "eu", "name": "Relay \($0.offset)", "origin": $0.element] }
    var body: [String: Any] = ["v": v, "relays": relays, "default": "r0"]
    if let maxAge { body["maxAgeSeconds"] = maxAge }
    return String(data: try! JSONSerialization.data(withJSONObject: body), encoding: .utf8)!
  }
  private func moved(_ origin: String) -> String { #"{"type":"relay-moved","origin":""# + origin + #""}"# }
  private func roomLink(_ host: String = "controller.plus") -> String {
    "https://\(host)/join#v=1&room=ABCD&token=\(token)&path=/relay/ws"
  }
  private func computer(relay: String?, port: Int = 49402) -> RememberedComputer {
    RememberedComputer(id: "relay-directory-" + UUID().uuidString, name: "Desk", os: "macOS", host: "127.0.0.1", port: port,
      path: "/ws", fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:\(port)", lastUsed: Date(),
      relayOrigin: relay, relayID: relay == nil ? nil : address)
  }
  @MainActor private func until(_ seconds: Double = 3, _ condition: () -> Bool) async throws {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
      if condition() { return }
      try await Task.sleep(for: .milliseconds(5))
    }
    XCTFail("Condition not met within \(seconds) s")
  }

  // MARK: Validation

  func testOriginsAreHttpsHostsWithAnOptionalPortOnly() {
    XCTAssertEqual(RelayDirectory.origin("https://controller.plus"), "https://controller.plus")
    XCTAssertEqual(RelayDirectory.origin("https://Asia.Controller.Plus/"), "https://asia.controller.plus")
    XCTAssertEqual(RelayDirectory.origin("https://relay.example:443"), "https://relay.example")
    XCTAssertEqual(RelayDirectory.origin("https://relay.example:8443"), "https://relay.example:8443")
    XCTAssertEqual(RelayDirectory.origin("https://127.0.0.1:49401"), "https://127.0.0.1:49401")
    let backslash = "https://relay.example" + String(UnicodeScalar(92)) + "@evil.example"
    for bad in ["http://relay.example", "wss://relay.example", "relay.example", "https://", "", "https://relay.example/relay",
      "https://relay.example/relay/ws", "https://relay.example?x=1", "https://relay.example/?x=1", "https://relay.example#top",
      "https://user@relay.example", "https://user:pw@relay.example", "https://relay.example:0", "https://relay.example:70000",
      " https://relay.example", "https://relay.example ", "https://relay.example:", "javascript:alert(1)", backslash,
      "https://" + String(repeating: "a", count: 300) + ".example"]
    {
      XCTAssertNil(RelayDirectory.origin(bad), bad)
    }
  }

  func testDirectoryKeepsValidRelaysAndIgnoresUnknownFieldsAndBadEntries() throws {
    // Built at run time so no invisible character sits in the source.
    let bell = String(UnicodeScalar(92)) + "u0007"
    let body = """
      {"v":1,"future":{"x":1},"default":"eu-fsn","maxAgeSeconds":600,"relays":[
       {"id":"eu-fsn","region":"eu","name":"Europe","origin":"https://controller.plus","weight":3},
       {"id":"us-east","region":"na","origin":"https://us-east.relay.test"},
       {"id":"Upper","region":"asia","origin":"https://upper.relay.test"},
       {"id":"\(String(repeating: "a", count: 33))","region":"asia","origin":"https://long-id.relay.test"},
       {"id":"","region":"asia","origin":"https://empty-id.relay.test"},
       {"id":"ap-1","region":"asia1","origin":"https://digit-region.relay.test"},
       {"id":"ap-2","region":"\(String(repeating: "a", count: 17))","origin":"https://long-region.relay.test"},
       {"id":"ap-3","region":"asia","name":"\(String(repeating: "n", count: 41))","origin":"https://long-name.relay.test"},
       {"id":"ap-4","region":"asia","name":7,"origin":"https://number-name.relay.test"},
       {"id":"ap-5","region":"asia","name":"Bell\(bell)","origin":"https://control-name.relay.test"},
       {"id":"ap-6","region":"asia","origin":"http://plain.relay.test"},
       {"id":"ap-7","region":"asia","origin":"https://path.relay.test/relay"},
       {"id":"ap-8","region":"asia","origin":"https://query.relay.test?x=1"},
       {"id":"ap-9","region":"asia"},
       {"id":"ap-10","origin":"https://no-region.relay.test"},
       {"id":7,"region":"asia","origin":"https://number-id.relay.test"},
       {"id":"ap-11","region":"asia","origin":"https://US-EAST.relay.test/"},
       "https://string.relay.test", 7, null, [],
       {"id":"ap-12","region":"asia","name":"Tokyo (2)","origin":"https://ap-northeast.relay.test:8443"}
      ]}
      """
    let parsed = try XCTUnwrap(RelayDirectory.parse(Data(body.utf8)))
    XCTAssertEqual(parsed.origins, ["https://controller.plus", "https://us-east.relay.test", "https://ap-northeast.relay.test:8443"])
    XCTAssertEqual(parsed.maxAge, 600)
  }

  func testOnlyAVersionOneDirectoryCounts() {
    for body in [#"{"v":2,"relays":[]}"#, #"{"v":"1","relays":[]}"#, #"{"relays":[]}"#, #"{"v":true,"relays":[]}"#,
      #"{"v":1.5,"relays":[]}"#, #"{"v":1}"#, #"{"v":1,"relays":{}}"#, "[]", "not json", ""]
    {
      XCTAssertNil(RelayDirectory.parse(Data(body.utf8)), body)
    }
    XCTAssertEqual(RelayDirectory.parse(Data(#"{"v":1,"relays":[]}"#.utf8))?.origins, [])
    XCTAssertNil(RelayDirectory.parse(Data(repeating: 32, count: RelayDirectory.maxBytes + 1)))
    // The contract's own example.
    let example = #"{"v":1,"relays":[{"id":"eu-fsn","region":"eu","name":"Europe","origin":"https://controller.plus"}],"default":"eu-fsn","maxAgeSeconds":21600}"#
    XCTAssertEqual(RelayDirectory.parse(Data(example.utf8))?.origins, ["https://controller.plus"])
    XCTAssertEqual(RelayDirectory.parse(Data(example.utf8))?.maxAge, 21600)
  }

  func testMaxAgeDefaultsToSixHours() {
    XCTAssertEqual(RelayDirectory.maxAge(nil), 21600)
    XCTAssertEqual(RelayDirectory.maxAge(-5), 21600)
    XCTAssertEqual(RelayDirectory.maxAge("600"), 21600)
    XCTAssertEqual(RelayDirectory.maxAge(true), 21600)
    XCTAssertEqual(RelayDirectory.maxAge(Double.nan), 21600)
    XCTAssertEqual(RelayDirectory.maxAge(600), 600)
    XCTAssertEqual(RelayDirectory.maxAge(0), 0)
    XCTAssertEqual(RelayDirectory.maxAge(1e12), 30 * 86_400)
  }

  func testAtMostSixtyFourRelaysAreTrusted() async throws {
    let origins = (0..<70).map { "https://r\($0).relay.test" }
    XCTAssertEqual(RelayDirectory.parse(Data(json(origins).utf8))?.origins, Array(origins.prefix(64)))
    let stub = DirectoryStub(json(origins)), d = directory(stub)
    let saved = await d.refresh()
    XCTAssertTrue(saved)
    XCTAssertTrue(d.trusts("https://r63.relay.test"))
    XCTAssertFalse(d.trusts("https://r64.relay.test"))
    XCTAssertFalse(d.trusts("https://r69.relay.test"))
  }

  // MARK: Trust and fetching

  func testTrustBeforeAndAfterAFetch() async {
    let stub = DirectoryStub(json(["https://controller.plus", "https://asia.relay.test"]))
    let d = RelayDirectory(defaults: store(), key: "relays", listed: ["https://build.relay.test"], fetch: stub.fetch, clock: TestClock().read)
    XCTAssertTrue(d.trusts("https://controller.plus"))
    XCTAssertTrue(d.trusts("https://CONTROLLER.plus/"))
    XCTAssertTrue(d.trusts("https://build.relay.test"), "a build's own list still counts")
    XCTAssertFalse(d.trusts("https://asia.relay.test"))
    XCTAssertFalse(d.trusts("http://controller.plus"))
    XCTAssertFalse(d.trusts("https://controller.plus/relay"))
    XCTAssertFalse(d.trusts("https://controller.plus.evil.example"))
    XCTAssertTrue(d.isStale)
    var saved = await d.refresh()
    XCTAssertTrue(saved)
    XCTAssertTrue(d.trusts("https://asia.relay.test"))
    XCTAssertTrue(d.trusts("https://ASIA.relay.test:443"))
    XCTAssertFalse(d.isStale)
    let request = stub.requests.first
    XCTAssertEqual(request?.url, URL(string: "https://controller.plus/api/relays"))
    XCTAssertEqual(request?.httpMethod, "GET")
    XCTAssertEqual(request?.cachePolicy, .reloadIgnoringLocalCacheData)
    XCTAssertEqual(request?.timeoutInterval, 5, "five seconds by default")
    // The newest directory replaces the last: a relay it no longer lists is no longer trusted.
    stub.answer(json(["https://controller.plus"]))
    saved = await d.refresh()
    XCTAssertTrue(saved)
    XCTAssertFalse(d.trusts("https://asia.relay.test"))
    // An empty directory leaves controller.plus and the build's list.
    stub.answer(#"{"v":1,"relays":[]}"#)
    saved = await d.refresh()
    XCTAssertTrue(saved)
    XCTAssertTrue(d.trusts("https://controller.plus"))
    XCTAssertTrue(d.trusts("https://build.relay.test"))
  }

  func testOnDemandLookAtMostOnceAMinute() async {
    let clock = TestClock(), stub = DirectoryStub(json(["https://controller.plus"]))
    let d = directory(stub, clock: clock)
    var trusted = await d.checkAgain("https://new.relay.test")
    XCTAssertFalse(trusted)
    XCTAssertEqual(stub.calls, 1)
    clock.advance(30)
    stub.answer(json(["https://new.relay.test"]))
    trusted = await d.checkAgain("https://new.relay.test")
    XCTAssertFalse(trusted, "no second look within a minute")
    XCTAssertEqual(stub.calls, 1)
    // Trusted and malformed origins never cost a look.
    trusted = await d.checkAgain("https://controller.plus")
    XCTAssertTrue(trusted)
    trusted = await d.checkAgain("http://new.relay.test")
    XCTAssertFalse(trusted)
    XCTAssertEqual(stub.calls, 1)
    clock.advance(30)
    trusted = await d.checkAgain("https://new.relay.test")
    XCTAssertTrue(trusted, "a minute later the look is made")
    XCTAssertEqual(stub.calls, 2)
    // Callers at the same moment share one fetch.
    clock.advance(61)
    stub.answer(json(["https://other.relay.test"]))
    stub.slow(0.5)
    async let a = d.checkAgain("https://other.relay.test")
    async let b = d.checkAgain("https://third.relay.test")
    async let c = d.refresh()
    let results = await [a, b, c]
    XCTAssertEqual(results, [true, false, true])
    XCTAssertEqual(stub.calls, 3)
  }

  func testTheSavedCopySurvivesARestartAndIsFetchedAgainOnlyWhenOld() async {
    let clock = TestClock(), defaults = store()
    let stub = DirectoryStub(json(["https://asia.relay.test"], maxAge: 600))
    let first = directory(stub, store: defaults, clock: clock)
    let fetched = await first.refreshIfStale()?.value
    XCTAssertEqual(fetched, true)
    XCTAssertEqual(stub.calls, 1)
    // Launch again before the copy is 600 s old: read back, nothing fetched.
    clock.advance(599)
    let offline = DirectoryStub("{}")
    offline.fail()
    let second = directory(offline, store: defaults, clock: clock)
    XCTAssertTrue(second.trusts("https://asia.relay.test"))
    XCTAssertEqual(second.copy?.maxAge, 600)
    XCTAssertFalse(second.isStale)
    XCTAssertNil(second.refreshIfStale())
    XCTAssertEqual(offline.calls, 0)
    // Old now: fetched at launch, and the failure keeps the copy.
    clock.advance(1)
    XCTAssertTrue(second.isStale)
    let failed = await second.refreshIfStale()?.value
    XCTAssertEqual(failed, false)
    XCTAssertEqual(offline.calls, 1)
    XCTAssertTrue(second.trusts("https://asia.relay.test"))
    let third = directory(nil, store: defaults, clock: clock)
    XCTAssertTrue(third.trusts("https://asia.relay.test"), "still there after the failed fetch and another restart")
    // Without maxAgeSeconds the copy is kept fresh for six hours.
    let plain = directory(DirectoryStub(json(["https://asia.relay.test"])), clock: clock)
    _ = await plain.refresh()
    XCTAssertEqual(plain.copy?.maxAge, 21600)
    clock.advance(21599)
    XCTAssertFalse(plain.isStale)
    clock.advance(1)
    XCTAssertTrue(plain.isStale)
  }

  func testAFailedFetchKeepsTheCopy() async {
    let clock = TestClock(), stub = DirectoryStub(json(["https://asia.relay.test"]))
    let d = directory(stub, clock: clock, timeout: 0.3)
    _ = await d.refresh()
    let saved = d.copy
    XCTAssertNotNil(saved)
    let newer = json(["https://other.relay.test"])
    let failures: [(String, () -> Void)] = [
      ("offline", { stub.fail() }),
      ("server error", { stub.answer(newer, status: 500) }),
      ("not found", { stub.answer(newer, status: 404) }),
      ("not JSON", { stub.answer("<html></html>") }),
      ("version 2", { stub.answer(self.json(["https://other.relay.test"], v: 2)) }),
      ("answered by another host", { stub.answer(newer, url: URL(string: "https://evil.example/api/relays")) }),
      ("answered over http", { stub.answer(newer, url: URL(string: "http://controller.plus/api/relays")) }),
      ("too slow", { stub.answer(newer); stub.slow(3) }),
    ]
    for (name, setUp) in failures {
      setUp()
      clock.advance(10)
      let started = Date()
      let ok = await d.refresh()
      XCTAssertFalse(ok, name)
      XCTAssertEqual(d.copy, saved, name)
      XCTAssertTrue(d.trusts("https://asia.relay.test"), name)
      XCTAssertFalse(d.trusts("https://other.relay.test"), name)
      XCTAssertLessThan(Date().timeIntervalSince(started), 2, name)
    }
  }

  func testWithoutNetworkNothingIsFetched() async {
    // Tests, captures and demo runs never reach the network.
    XCTAssertNil(RelayDirectory.defaultFetch)
    let d = directory(nil)
    let refreshed = await d.refresh()
    XCTAssertFalse(refreshed)
    let looked = await d.checkAgain("https://asia.relay.test")
    XCTAssertFalse(looked)
    XCTAssertNil(d.refreshIfStale())
    XCTAssertEqual(d.fetchesStarted, 0)
  }

  /// Against a running stub (tests/relay_directory_fixture.py): the network fetch reads the
  /// directory, does not follow redirects, and reports errors.
  func testTheNetworkFetchReadsTheDirectoryAndRefusesRedirects() async throws {
    guard let raw = ProcessInfo.processInfo.environment["IOS_RELAY_FIXTURE"], let base = URL(string: raw) else {
      throw XCTSkip("Set TEST_RUNNER_IOS_RELAY_FIXTURE to the fixture's address, for example http://127.0.0.1:49401.")
    }
    let ok = try await RelayDirectory.network(URLRequest(url: base.appendingPathComponent("api/relays")))
    XCTAssertEqual(ok.status, 200)
    XCTAssertEqual(RelayDirectory.parse(ok.body)?.origins, ["https://controller.plus", "https://us-east.relay.test", "https://ap-tokyo.relay.test"])
    let redirected = try await RelayDirectory.network(URLRequest(url: base.appendingPathComponent("redirect")))
    XCTAssertEqual(redirected.status, 302)
    XCTAssertEqual(redirected.url?.path, "/redirect")
    let failed = try await RelayDirectory.network(URLRequest(url: base.appendingPathComponent("error")))
    XCTAssertEqual(failed.status, 500)
    if let server = ProcessInfo.processInfo.environment["IOS_RELAY_SERVER"].flatMap(URL.init(string:)) {
      // The controller.plus server's own directory code, run locally.
      let reply = try await RelayDirectory.network(URLRequest(url: server))
      XCTAssertEqual(reply.status, 200)
      let expected = ProcessInfo.processInfo.environment["IOS_RELAY_SERVER_EXPECT"]?.split(separator: ",").map(String.init)
      XCTAssertEqual(RelayDirectory.parse(reply.body)?.origins, expected)
    }
  }

  // MARK: Pairings name relays; they count once trusted

  @MainActor func testAScannedRelayCountsOnceTheDirectoryListsIt() async throws {
    install(directory(DirectoryStub(json(["https://asia.relay.test"]))))
    let pin = String(repeating: "a", count: 64)
    let raw = "https://192.168.1.20:49400/#v=1&room=ABCD&token=\(token)&tlsPort=49401&pin=\(pin)&relay=WXYZ~\(relayToken)&relayorigin=https://asia.relay.test"
    let pairing = try Pairing(raw)
    XCTAssertNil(pairing.relayFallback())
    XCTAssertEqual(pairing.untrustedRelay, "https://asia.relay.test")
    let looked = await RelayDirectory.shared.checkAgain("https://asia.relay.test")
    XCTAssertTrue(looked)
    let relay = try XCTUnwrap(pairing.relayFallback())
    XCTAssertEqual(relay.endpoint.absoluteString, "wss://asia.relay.test/relay/ws")
    XCTAssertEqual(relay.room, "WXYZ")
    XCTAssertEqual(relay.token, relayToken)
    XCTAssertNil(pairing.untrustedRelay)
    // Without relayorigin the relay is controller.plus, trusted from the start.
    let plain = try Pairing(raw.replacingOccurrences(of: "&relayorigin=https://asia.relay.test", with: ""))
    XCTAssertEqual(plain.relayFallback()?.endpoint.absoluteString, "wss://controller.plus/relay/ws")
    XCTAssertNil(plain.untrustedRelay)
    // A relay origin that is not an https origin is ignored as before, without a look.
    for bad in ["http://asia.relay.test", "https://asia.relay.test/relay", "https://user@asia.relay.test"] {
      let p = try Pairing(raw.replacingOccurrences(of: "https://asia.relay.test", with: bad))
      XCTAssertNil(p.relayFallback(), bad)
      XCTAssertNil(p.untrustedRelay, bad)
    }
  }

  @MainActor func testARememberedComputersRelayCountsOnceTrusted() async throws {
    install(directory(DirectoryStub(json(["https://asia.relay.test"]))))
    let pairing = try Pairing(remembered: computer(relay: "https://asia.relay.test"), secret: secret)
    XCTAssertNil(pairing.relayFallback())
    XCTAssertEqual(pairing.untrustedRelay, "https://asia.relay.test")
    _ = await RelayDirectory.shared.refresh()
    let relay = try XCTUnwrap(pairing.relayFallback())
    XCTAssertEqual(relay.endpoint.absoluteString, "wss://asia.relay.test/relay/ws")
    XCTAssertEqual(relay.computerAddress, address)
    XCTAssertTrue(relay.viaRelay)
    XCTAssertNil(try Pairing(remembered: computer(relay: "http://asia.relay.test"), secret: secret).relayFallback())
  }

  @MainActor func testAScanNamingANewRelayLooksOnceAndUsesItWhenTheComputerDoesNotAnswer() async throws {
    let stub = DirectoryStub(json(["https://asia.relay.test"]))
    install(directory(stub))
    let m = Mover(), s = m.session
    addTeardownBlock { @MainActor in s.close() }
    m.replies["asia.relay.test"] = [welcome]
    let pin = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    try s.join("https://127.0.0.1:49403/#v=1&room=ABCD&token=\(token)&tlsPort=49404&pin=\(pin)&relay=WXYZ~\(relayToken)&relayorigin=https://asia.relay.test", name: "Ada")
    try await until(6) { s.ready }
    XCTAssertEqual(stub.calls, 1)
    XCTAssertEqual(m.hosts, ["127.0.0.1", "asia.relay.test"])
    XCTAssertEqual(m.sockets[1].hello?["room"] as? String, "WXYZ")
    XCTAssertEqual(m.sockets[1].hello?["token"] as? String, relayToken)
  }

  @MainActor func testARememberedComputerOnANewRelayLooksOnceAndUsesIt() async throws {
    let stub = DirectoryStub(json(["https://asia.relay.test"]))
    install(directory(stub))
    let c = computer(relay: "https://asia.relay.test", port: 49405)
    ComputerStore.save(c, secret: secret)
    let m = Mover(), s = m.session
    addTeardownBlock { @MainActor in s.close(); ComputerStore.remove(c.id) }
    m.replies["asia.relay.test"] = [welcome]
    try s.connect(to: c, name: "Ada")
    try await until(6) { s.ready }
    XCTAssertEqual(stub.calls, 1)
    XCTAssertEqual(m.hosts, ["127.0.0.1", "asia.relay.test"])
    let hello = try XCTUnwrap(m.sockets[1].hello)
    XCTAssertEqual((hello["computer"] as? [String: Any])?["id"] as? String, address)
    XCTAssertFalse(m.sockets[1].sent.joined().contains(secret), "the pairing key never goes to a relay")
  }

  @MainActor func testAComputerNamingANewRelayHasItSavedAfterOneLook() async throws {
    let stub = DirectoryStub(json(["https://asia.relay.test"]))
    install(directory(stub))
    let c = computer(relay: "https://controller.plus")
    ComputerStore.save(c, secret: secret)
    let m = Mover(), s = m.session
    addTeardownBlock { @MainActor in s.close(); ComputerStore.remove(c.id) }
    m.replies["controller.plus"] = [#"{"v":1,"type":"welcome","role":"player","playerId":"p1","wire":1,"computer":{"name":"Desk","relay":{"origin":"https://asia.relay.test","id":""# + address + #""}}}"#]
    s.computerID = c.id
    s.pairing = try Pairing(remembered: c, secret: secret).relayFallback()
    s.closed = false
    s.open()
    try await until { ComputerStore.all().first { $0.id == c.id }?.relayOrigin == "https://asia.relay.test" }
    XCTAssertEqual(stub.calls, 1)
  }

  // MARK: Rule 4: a relay sends the phone to another relay

  @MainActor func testAMovedRoomIsFollowedToATrustedRelayAndPlaysThere() async throws {
    let stub = DirectoryStub(json(["https://asia.relay.test"]))
    install(directory(stub))
    _ = await RelayDirectory.shared.refresh()
    let m = Mover(), s = m.session
    addTeardownBlock { @MainActor in s.close() }
    m.replies["controller.plus"] = [moved("https://asia.relay.test")]
    m.replies["asia.relay.test"] = [welcome]
    try s.join(roomLink(), name: "Ada")
    try await until { s.ready }
    XCTAssertEqual(m.sockets.map { $0.url?.absoluteString }, ["wss://controller.plus/relay/ws", "wss://asia.relay.test/relay/ws"])
    XCTAssertEqual(m.sockets[1].hello?["room"] as? String, "ABCD")
    XCTAssertEqual(m.sockets[1].hello?["token"] as? String, token)
    XCTAssertTrue(m.sockets[0].closed)
    XCTAssertEqual(stub.calls, 1, "no look needed for a relay already trusted")
  }

  @MainActor func testOnlyOneMoveAConnectionAttempt() async throws {
    install(directory(DirectoryStub(json(["https://asia.relay.test", "https://us.relay.test"]))))
    _ = await RelayDirectory.shared.refresh()
    let m = Mover(), s = m.session
    addTeardownBlock { @MainActor in s.close() }
    m.replies["controller.plus"] = [moved("https://asia.relay.test")]
    m.replies["asia.relay.test"] = [moved("https://us.relay.test")]
    try s.join(roomLink(), name: "Ada")
    try await until { s.pairing == nil }
    XCTAssertEqual(m.hosts, ["controller.plus", "asia.relay.test"])
    XCTAssertEqual(s.issue?.code, "S3", "fails as an unknown room always has")
    XCTAssertTrue(m.sockets.allSatisfy(\.closed))
    // A relay naming itself is no move either.
    let again = Mover()
    addTeardownBlock { @MainActor in again.session.close() }
    again.replies["controller.plus"] = [moved("https://controller.plus")]
    try again.session.join(roomLink(), name: "Ada")
    try await until { again.session.pairing == nil }
    XCTAssertEqual(again.hosts, ["controller.plus"])
    XCTAssertEqual(again.session.issue?.code, "S3")
  }

  @MainActor func testAMoveToANewlyListedRelayIsFollowedAfterOneLook() async throws {
    let stub = DirectoryStub(json(["https://asia.relay.test"]))
    install(directory(stub))
    XCTAssertFalse(Pairing.trustedRelay("https://asia.relay.test"))
    let m = Mover(), s = m.session
    addTeardownBlock { @MainActor in s.close() }
    m.replies["controller.plus"] = [moved("https://asia.relay.test")]
    m.replies["asia.relay.test"] = [welcome]
    try s.join(roomLink(), name: "Ada")
    try await until { s.ready }
    XCTAssertEqual(stub.calls, 1)
    XCTAssertEqual(m.hosts, ["controller.plus", "asia.relay.test"])
  }

  @MainActor func testAMoveToARelayTheDirectoryDoesNotListFailsAfterOneLook() async throws {
    let stub = DirectoryStub(json(["https://us.relay.test"]))
    install(directory(stub))
    let m = Mover(), s = m.session
    addTeardownBlock { @MainActor in s.close() }
    m.replies["controller.plus"] = [moved("https://rogue.relay.test")]
    try s.join(roomLink(), name: "Ada")
    try await until { s.pairing == nil }
    XCTAssertEqual(stub.calls, 1)
    XCTAssertEqual(m.hosts, ["controller.plus"])
    XCTAssertEqual(s.issue?.code, "S3")
    // Malformed or plain-http targets are refused without a look.
    for target in ["http://asia.relay.test", "https://asia.relay.test/relay", "not a url"] {
      let other = Mover()
      addTeardownBlock { @MainActor in other.session.close() }
      other.replies["controller.plus"] = [moved(target)]
      try other.session.join(roomLink(), name: "Ada")
      try await until { other.session.pairing == nil }
      XCTAssertEqual(other.hosts, ["controller.plus"], target)
      XCTAssertEqual(other.session.issue?.code, "S3", target)
    }
    XCTAssertEqual(stub.calls, 1)
  }

  @MainActor func testARememberedComputerMovedToAnotherRelayIsFoundThereNextTime() async throws {
    install(directory(DirectoryStub(json(["https://asia.relay.test"]))))
    _ = await RelayDirectory.shared.refresh()
    let c = computer(relay: "https://controller.plus")
    ComputerStore.save(c, secret: secret)
    let m = Mover(), s = m.session
    addTeardownBlock { @MainActor in s.close(); ComputerStore.remove(c.id) }
    m.replies["controller.plus"] = [moved("https://asia.relay.test")]
    s.computerID = c.id
    s.pairing = try Pairing(remembered: c, secret: secret).relayFallback()
    s.closed = false
    s.open()
    try await until { m.sockets.count == 2 }
    XCTAssertEqual(m.sockets[1].url?.absoluteString, "wss://asia.relay.test/relay/ws")
    XCTAssertEqual(ComputerStore.all().first { $0.id == c.id }?.relayOrigin, "https://asia.relay.test")
    try await until { m.sockets[1].hello != nil }
    let hello = try XCTUnwrap(m.sockets[1].hello)
    let asked = try XCTUnwrap(hello["computer"] as? [String: Any])
    XCTAssertEqual(asked["id"] as? String, address)
    XCTAssertEqual(asked["pairing"] as? String, c.id)
    XCTAssertNil(hello["pairing"])
    XCTAssertFalse(m.sockets.flatMap(\.sent).joined().contains(secret), "the pairing key never travels")
    let saved = try XCTUnwrap(ComputerStore.all().first { $0.id == c.id })
    XCTAssertEqual(try Pairing(remembered: saved, secret: secret).relayFallback()?.endpoint.host, "asia.relay.test")
  }

  @MainActor func testARememberedComputerMovedToAnUnknownRelayFailsAsAnOfflineComputer() async throws {
    install(directory(nil))
    let c = computer(relay: "https://controller.plus")
    ComputerStore.save(c, secret: secret)
    let m = Mover(), s = m.session
    addTeardownBlock { @MainActor in s.close(); ComputerStore.remove(c.id) }
    m.replies["controller.plus"] = [moved("https://rogue.relay.test")]
    s.computerID = c.id
    s.pairing = try Pairing(remembered: c, secret: secret).relayFallback()
    s.closed = false
    s.open()
    try await until { s.issue?.code == "N5" }
    XCTAssertEqual(s.connectionState, .retrying)
    XCTAssertFalse(m.hosts.contains("rogue.relay.test"))
    XCTAssertEqual(ComputerStore.all().first { $0.id == c.id }?.relayOrigin, "https://controller.plus")
  }

  @MainActor func testMovesAreIgnoredOnPinnedLinksAfterTheWelcomeAndInOtherVersions() async throws {
    install(directory(DirectoryStub(json(["https://asia.relay.test"]))))
    _ = await RelayDirectory.shared.refresh()
    // A pinned computer link: its hello carries the pairing key, so it never follows a move.
    let c = computer(relay: nil)
    ComputerStore.save(c, secret: secret)
    let pinned = Mover()
    addTeardownBlock { @MainActor in pinned.session.close(); ComputerStore.remove(c.id) }
    pinned.replies["127.0.0.1"] = [moved("https://asia.relay.test"), welcome]
    pinned.session.computerID = c.id
    pinned.session.pairing = try Pairing(remembered: c, secret: secret)
    pinned.session.closed = false
    pinned.session.open()
    try await until { pinned.session.ready }
    XCTAssertEqual(pinned.hosts, ["127.0.0.1"])
    // After the welcome a move is not an answer to the hello.
    let late = Mover()
    addTeardownBlock { @MainActor in late.session.close() }
    late.replies["controller.plus"] = [welcome, moved("https://asia.relay.test")]
    try late.session.join(roomLink(), name: "Ada")
    try await until { late.session.ready && late.sockets.first?.pending == 0 }
    try await Task.sleep(for: .milliseconds(100))
    XCTAssertTrue(late.session.ready)
    XCTAssertEqual(late.hosts, ["controller.plus"])
    // A frame with another version is not this contract's.
    let other = Mover()
    addTeardownBlock { @MainActor in other.session.close() }
    other.replies["controller.plus"] = [#"{"v":2,"type":"relay-moved","origin":"https://asia.relay.test"}"#, welcome]
    try other.session.join(roomLink(), name: "Ada")
    try await until { other.session.ready }
    XCTAssertEqual(other.hosts, ["controller.plus"])
    // With "v":1 it is.
    let versioned = Mover()
    addTeardownBlock { @MainActor in versioned.session.close() }
    versioned.replies["controller.plus"] = [#"{"v":1,"type":"relay-moved","origin":"https://asia.relay.test"}"#]
    versioned.replies["asia.relay.test"] = [welcome]
    try versioned.session.join(roomLink(), name: "Ada")
    try await until { versioned.session.ready }
    XCTAssertEqual(versioned.hosts, ["controller.plus", "asia.relay.test"])
  }

  // MARK: Pro proofs follow the relay trust rule; the relay's purchase answers stay in details

  private let relayWelcome = #"{"v":1,"type":"welcome","role":"player","playerId":"p1","wire":1,"connection":{"route":"relay"}}"#
  private let proof = #"{"provider":"apple","jws":"test.proof.value"}"#

  @MainActor private func proofSent(to host: String, scheme: String = "https", welcome: String) async throws -> Bool {
    let m = Mover(), s = m.session
    addTeardownBlock { @MainActor in s.close() }
    m.replies[host] = [welcome]
    try s.join("\(scheme)://\(host)/join#v=1&room=ABCD&token=\(token)&path=/relay/ws", name: "Ada")
    try await until { s.ready }
    s.submitEntitlement(proof)
    s.submitEntitlement(proof)
    let sent = m.sockets.last?.frames("entitlement") ?? []
    XCTAssertLessThanOrEqual(sent.count, 1, "one proof a connection")
    if let first = sent.first { XCTAssertEqual(first["proof"] as? String, proof) }
    return sent.count == 1
  }

  @MainActor func testProProofsGoOnlyToTrustedRelaysOverTLS() async throws {
    install(RelayDirectory(defaults: store(), key: "relays", listed: ["https://build.relay.test"],
      fetch: DirectoryStub(json(["https://asia.relay.test"])).fetch, clock: TestClock().read))
    _ = await RelayDirectory.shared.refresh()
    for host in ["controller.plus", "asia.relay.test", "build.relay.test"] {
      let sent = try await proofSent(to: host, welcome: relayWelcome)
      XCTAssertTrue(sent, "\(host) is a trusted relay")
    }
    let rogue = try await proofSent(to: "rogue.relay.test", welcome: relayWelcome)
    XCTAssertFalse(rogue, "a relay nobody trusts never gets the proof")
    let plain = try await proofSent(to: "controller.plus", scheme: "http", welcome: relayWelcome)
    XCTAssertFalse(plain, "never without TLS")
    let notRelay = try await proofSent(to: "controller.plus", welcome: welcome)
    XCTAssertFalse(notRelay, "only on a relay route")
  }

  /// The reply is kept in Connection details (the journal), shown nowhere on the controller, and
  /// ends nothing, before or after the welcome; an ordinary refusal still shows.
  @MainActor private func purchaseReplyStaysInConnectionDetails(_ code: String, says text: String) async throws {
    let m = Mover(), s = m.session
    addTeardownBlock { @MainActor in s.close() }
    // The relay's own words, told apart before and after the welcome.
    let early = text + " Before the welcome.", late = text + " After the welcome."
    let reply = { (message: String) in #"{"v":1,"type":"error","code":""# + code + #"","message":""# + message + #""}"# }
    m.replies["controller.plus"] = [reply(early), relayWelcome]
    var shown = [ConnectionIssue]()
    s.onIssue = { if let issue = $0 { shown.append(issue) } }
    try s.join(roomLink(), name: "Ada")
    try await until { s.ready }
    let socket = try XCTUnwrap(m.sockets.first)
    socket.push(reply(late))
    socket.push(reply(late))
    socket.push(#"{"v":1,"type":"state","room":{"host":true}}"#)
    try await until { s.hostPresent == true }
    XCTAssertTrue(s.ready, code)
    XCTAssertEqual(m.sockets.count, 1, code)
    for message in [early, late] {
      XCTAssertEqual(s.journal.steps.filter { $0.text == message }.count, 1, "\(code): kept once in Connection details")
      XCTAssertFalse(shown.contains { $0.text.contains(message) }, "\(code): never on the controller")
    }
    XCTAssertNotEqual(s.issue?.code, "C1", code)
    socket.push(#"{"v":1,"type":"error","code":"text_unavailable","message":"Typing is unavailable here."}"#)
    try await until { s.issue?.code == "C1" }
    XCTAssertEqual(s.issue?.text, "Typing is unavailable here.")
  }
  @MainActor func testPurchaseUnavailableStaysInConnectionDetails() async throws {
    try await purchaseReplyStaysInConnectionDetails("purchase_unavailable", says: "Purchase verification is not configured.")
  }
  @MainActor func testInvalidEntitlementStaysInConnectionDetails() async throws {
    try await purchaseReplyStaysInConnectionDetails("invalid_entitlement", says: "The purchase could not be verified.")
  }
  @MainActor func testPremiumUnavailableStaysInConnectionDetails() async throws {
    try await purchaseReplyStaysInConnectionDetails("premium_unavailable", says: "Premium service is unavailable. Your session remains connected.")
  }
}
