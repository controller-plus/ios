import Foundation

/// The relays this app may join (relay directory contract, rule 2): controller.plus, any a build
/// lists in `ControllerPlusTrustedRelayOrigins`, and every relay in the latest directory fetched
/// from https://controller.plus/api/relays. A relay added later in another region needs no app
/// update. A QR code, computer, game or relay can name a relay, but only the directory adds one.
///
/// The copy is kept on the phone. It is fetched again at launch once it is older than the age the
/// directory gives (six hours by default), and at once (at most once a minute) when something
/// names a relay that is not trusted yet. A failed fetch keeps the saved copy.
final class RelayDirectory: @unchecked Sendable {
  static let builtIn = "https://controller.plus"
  static let address = URL(string: "https://controller.plus/api/relays")!
  static let defaultMaxAge: TimeInterval = 21_600
  static let onDemandSpacing: TimeInterval = 60
  static let maxRelays = 64
  static let maxBytes = 65_536

  /// The directory every pairing and session checks. Tests swap in their own.
  static var shared = RelayDirectory()

  struct Copy: Codable, Equatable {
    var origins: [String]
    var fetchedAt: Date
    var maxAge: TimeInterval
  }
  struct Reply: Sendable {
    var status: Int
    var url: URL?
    var body: Data
  }
  typealias Fetch = @Sendable (URLRequest) async throws -> Reply

  private let lock = NSLock()
  private let defaults: UserDefaults
  private let key: String
  private let listed: Set<String>
  private let fetch: Fetch?
  private let timeout: TimeInterval
  private let clock: @Sendable () -> Date
  private var saved: Copy?
  private var running: (id: Int, task: Task<Bool, Never>)?
  private var serial = 0
  private var lastOnDemand: Date?
  private var started = 0

  init(defaults: UserDefaults = .standard, key: String = "relay-directory",
    listed: [String] = Bundle.main.object(forInfoDictionaryKey: "ControllerPlusTrustedRelayOrigins") as? [String] ?? [],
    fetch: Fetch? = RelayDirectory.defaultFetch, timeout: TimeInterval = 5,
    clock: @escaping @Sendable () -> Date = { Date() })
  {
    self.defaults = defaults
    self.key = key
    self.listed = Set(listed.compactMap(Self.origin))
    self.fetch = fetch
    self.timeout = timeout
    self.clock = clock
    saved = Self.load(defaults.data(forKey: key))
  }

  /// Test, capture and demo runs (any "--" launch argument) and unit tests never reach the network.
  static var defaultFetch: Fetch? {
    let info = ProcessInfo.processInfo
    if info.arguments.dropFirst().contains(where: { $0.hasPrefix("--") }) || info.environment["XCTestConfigurationFilePath"] != nil {
      return nil
    }
    return network
  }

  // MARK: Trust

  func trusts(_ raw: String) -> Bool {
    guard let origin = Self.origin(raw) else { return false }
    if origin == Self.builtIn || listed.contains(origin) { return true }
    return lock.withLock { saved?.origins.contains(origin) ?? false }
  }
  var copy: Copy? { lock.withLock { saved } }
  /// Directory fetches started by this instance (launch, on demand or explicit).
  var fetchesStarted: Int { lock.withLock { started } }
  var isStale: Bool {
    lock.withLock {
      guard let saved else { return true }
      let age = clock().timeIntervalSince(saved.fetchedAt)
      // A clock set back by more than a few minutes counts as stale too.
      return age >= saved.maxAge || age < -300
    }
  }

  // MARK: Fetching

  /// At launch and on returning to the app: fetch when the saved copy is too old.
  @discardableResult func refreshIfStale() -> Task<Bool, Never>? {
    guard isStale else { return nil }
    return lock.withLock { running?.task ?? startLocked() }
  }
  /// Fetches now, or waits for the fetch already under way. True when a new copy was saved.
  @discardableResult func refresh() async -> Bool {
    guard let task = lock.withLock({ running?.task ?? startLocked() }) else { return false }
    return await task.value
  }
  /// A QR code, join link, remembered computer or redirect named this relay: true when it is
  /// trusted now, or after one fresh look at the directory (at most one such look a minute).
  func checkAgain(_ raw: String) async -> Bool {
    if trusts(raw) { return true }
    guard Self.origin(raw) != nil else { return false }
    let task: Task<Bool, Never>? = lock.withLock {
      if let running { return running.task }
      let now = clock()
      if let last = lastOnDemand, now >= last, now.timeIntervalSince(last) < Self.onDemandSpacing { return nil }
      guard fetch != nil else { return nil }
      lastOnDemand = now
      return startLocked()
    }
    guard let task else { return false }
    _ = await task.value
    return trusts(raw)
  }
  /// Call with `lock` held.
  private func startLocked() -> Task<Bool, Never>? {
    guard let fetch else { return nil }
    serial += 1
    started += 1
    let id = serial
    let task = Task.detached { [self] () -> Bool in
      let saved = await self.fetchOnce(fetch)
      self.lock.withLock { if self.running?.id == id { self.running = nil } }
      return saved
    }
    running = (id, task)
    return task
  }
  private func fetchOnce(_ fetch: @escaping Fetch) async -> Bool {
    var request = URLRequest(url: Self.address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    let sent = request
    guard let reply = try? await Self.within(timeout, { try await fetch(sent) }), reply.status == 200,
      reply.url.map({ $0.scheme == "https" && $0.host == Self.address.host && $0.path == Self.address.path }) ?? true,
      let parsed = Self.parse(reply.body)
    else { return false }
    let copy = Copy(origins: parsed.origins, fetchedAt: clock(), maxAge: parsed.maxAge)
    lock.withLock { saved = copy }
    if let data = try? JSONEncoder().encode(copy) { defaults.set(data, forKey: key) }
    return true
  }
  private static func within(_ seconds: TimeInterval, _ work: @escaping @Sendable () async throws -> Reply) async throws -> Reply {
    try await withThrowingTaskGroup(of: Reply.self) { group in
      group.addTask { try await work() }
      group.addTask {
        try await Task.sleep(for: .seconds(seconds))
        throw URLError(.timedOut)
      }
      defer { group.cancelAll() }
      guard let first = try await group.next() else { throw URLError(.timedOut) }
      return first
    }
  }

  /// HTTPS only, nothing cached, no cookies, and no redirects: the directory comes from
  /// controller.plus itself or not at all.
  static let network: Fetch = { request in
    let (body, response) = try await RelayDirectory.transport.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    guard body.count <= RelayDirectory.maxBytes else { throw URLError(.dataLengthExceedsMaximum) }
    return Reply(status: http.statusCode, url: http.url, body: body)
  }
  private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
      newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void)
    { completionHandler(nil) }
  }
  private static let transport: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = 5
    c.timeoutIntervalForResource = 5
    c.waitsForConnectivity = false
    c.urlCache = nil
    c.requestCachePolicy = .reloadIgnoringLocalCacheData
    c.httpCookieStorage = nil
    c.httpShouldSetCookies = false
    return URLSession(configuration: c, delegate: NoRedirects(), delegateQueue: nil)
  }()

  // MARK: Validation

  /// `https://host[:port]` in one spelling (lower case, no default port), or nil when the text is
  /// anything else: another scheme, a path, query, fragment or user name.
  static func origin(_ raw: String) -> String? {
    guard raw.utf8.count <= 300, !raw.contains(where: { $0.isWhitespace || $0 == "\\" }),
      let c = URLComponents(string: raw), c.scheme?.lowercased() == "https",
      c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
      c.path.isEmpty || c.path == "/", let host = c.host?.lowercased(), !host.isEmpty,
      host.range(of: #"\A(\[[0-9a-f:.]+\]|[a-z0-9.-]+|[0-9a-f:.]+)\z"#, options: .regularExpression) != nil
    else { return nil }
    if let port = c.port, !(1...65535).contains(port) { return nil }
    if raw.hasSuffix(":") || raw.hasSuffix(":/") { return nil }
    let shown = host.contains(":") && !host.hasPrefix("[") ? "[" + host + "]" : host
    let port = c.port.flatMap { $0 == 443 ? nil : $0 }
    return "https://" + shown + (port.map { ":\($0)" } ?? "")
  }
  /// The relays' origins from a directory response, in order: at most 64, each valid and listed
  /// once. Nil when the response is not a version 1 directory.
  static func parse(_ data: Data) -> (origins: [String], maxAge: TimeInterval)? {
    guard data.count <= maxBytes,
      let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
      SurfaceModel.integer(body["v"]) == 1, let list = body["relays"] as? [Any]
    else { return nil }
    var origins = [String]()
    for item in list {
      if origins.count >= maxRelays { break }
      guard let entry = item as? [String: Any], let origin = entryOrigin(entry), !origins.contains(origin) else { continue }
      origins.append(origin)
    }
    return (origins, maxAge(body["maxAgeSeconds"]))
  }
  static func entryOrigin(_ entry: [String: Any]) -> String? {
    guard let id = entry["id"] as? String, id.range(of: #"\A[a-z0-9-]{1,32}\z"#, options: .regularExpression) != nil,
      let region = entry["region"] as? String, region.range(of: #"\A[a-z-]{1,16}\z"#, options: .regularExpression) != nil,
      let raw = entry["origin"] as? String, let origin = origin(raw)
    else { return nil }
    if let name = entry["name"] {
      guard let text = name as? String, text.count <= 40,
        text.unicodeScalars.allSatisfy({ ![.control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .unassigned].contains($0.properties.generalCategory) })
      else { return nil }
    }
    return origin
  }
  static func maxAge(_ value: Any?) -> TimeInterval {
    guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite, n.doubleValue >= 0
    else { return defaultMaxAge }
    return min(n.doubleValue, 30 * 86_400)
  }
  private static func load(_ data: Data?) -> Copy? {
    guard let data, var copy = try? JSONDecoder().decode(Copy.self, from: data) else { return nil }
    var origins = [String]()
    for raw in copy.origins where origins.count < maxRelays {
      if let origin = origin(raw), !origins.contains(origin) { origins.append(origin) }
    }
    copy.origins = origins
    if !copy.maxAge.isFinite || copy.maxAge < 0 { copy.maxAge = defaultMaxAge }
    return copy
  }
}
