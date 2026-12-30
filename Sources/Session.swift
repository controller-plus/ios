import CryptoKit
import CoreFoundation
import Foundation
import Network
import Security

struct Pairing {
  let endpoint: URL
  let room: String
  let token: String
  let origin: String
  let fingerprint: String?
  var keyPin: String? = nil
  /// Set when reconnecting to a remembered computer: its pairing id and key replace room + token.
  let credential: (id: String, secret: String)?
  /// The desktop app's relay room from its QR code: the way in when the computer's local address
  /// cannot be reached from this network.
  private(set) var relayRoom: (origin: String, room: String, token: String)? = nil
  /// A remembered computer's address on the relay.
  private(set) var computerRelay: (origin: String, id: String)? = nil
  /// This pairing asks the relay for a remembered computer by address (it proves itself first).
  private(set) var computerAddress: String? = nil
  /// This pairing is itself the relay route, so there is nothing further to fall back to.
  private(set) var viaRelay = false

  static let defaultRelay = RelayDirectory.builtIn
  /// Relays this app joins for a computer: controller.plus, any a build lists, and every relay in
  /// controller.plus's relay directory (RelayDirectory).
  static func trustedRelay(_ origin: String) -> Bool { RelayDirectory.shared.trusts(origin) }
  private static func relaySocket(_ origin: String) -> URL? {
    guard RelayDirectory.origin(origin) != nil, var c = URLComponents(string: origin) else { return nil }
    c.scheme = "wss"
    c.path = "/relay/ws"
    c.query = nil
    c.fragment = nil
    return c.url
  }
  /// The same computer through the hosted relay: the QR's relay room, or a remembered computer's
  /// address with this phone's pairing. A relay counts only once it is trusted, so one the
  /// directory lists after the scan still works.
  func relayFallback() -> Pairing? {
    guard !viaRelay else { return nil }
    if let r = relayRoom, Self.trustedRelay(r.origin), let ws = Self.relaySocket(r.origin) {
      return Pairing(relay: ws, origin: r.origin, room: r.room, token: r.token, credential: nil, address: nil)
    }
    if let c = computerRelay, let credential, Self.trustedRelay(c.origin), let ws = Self.relaySocket(c.origin) {
      return Pairing(relay: ws, origin: c.origin, room: "", token: "", credential: credential, address: c.id)
    }
    return nil
  }
  /// The relay this pairing names that is not trusted yet (worth one fresh look at the directory).
  var untrustedRelay: String? {
    [relayRoom?.origin, computerRelay?.origin].compactMap { $0 }.first { !Self.trustedRelay($0) }
  }
  /// A relay answered the hello with another relay (rule 4). Only a relay's own socket follows
  /// that, never a pinned computer link: its hello carries the pairing key.
  var followsRelayMoves: Bool { fingerprint == nil && (viaRelay || endpoint.path == "/relay/ws") }
  /// The same join on another relay.
  func moved(to origin: String) -> Pairing? {
    guard followsRelayMoves, let normal = RelayDirectory.origin(origin), let ws = Self.relaySocket(normal) else { return nil }
    var next = Pairing(relay: ws, origin: normal, room: room, token: token, credential: credential, address: computerAddress)
    next.viaRelay = viaRelay
    next.relayRoom = relayRoom
    next.computerRelay = computerRelay
    return next
  }
  private init(relay endpoint: URL, origin: String, room: String, token: String, credential: (id: String, secret: String)?, address: String?) {
    self.endpoint = endpoint
    self.room = room
    self.token = token
    self.origin = origin
    self.fingerprint = nil
    self.credential = credential
    self.computerAddress = address
    self.viaRelay = true
  }
  init(remembered c: RememberedComputer, secret: String) throws {
    guard (1...65535).contains(c.port) else { throw PairError.invalid }
    var ws = URLComponents()
    ws.scheme = "wss"
    ws.host = c.host
    ws.port = c.port
    ws.path = c.path
    guard let endpoint = ws.url, c.fingerprint.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil
    else { throw PairError.invalid }
    self.endpoint = endpoint
    self.room = ""
    self.token = ""
    self.origin = c.origin
    self.fingerprint = c.fingerprint
    self.keyPin = c.keyPin.flatMap { Self.validKeyPin($0) ? $0 : nil }
    self.credential = (c.id, secret)
    if let o = c.relayOrigin.flatMap(RelayDirectory.origin), let id = c.relayID, id.range(of: "^[A-Za-z0-9_-]{22}$", options: .regularExpression) != nil {
      self.computerRelay = (o, id)
    }
  }
  /// A join link in either form (JoinLink): a controller.plus /j link is read as the local link it
  /// stands for, so it gets that link's checks, trust and fallbacks, never more.
  init(_ link: String) throws {
    guard let local = JoinLink.localForm(link) else { throw PairError.invalid }
    try self.init(originLink: local)
  }
  /// A link whose own origin is where to connect: a computer's local link, or a game's link. Apps
  /// before the /j link (1.13 and older) read every link this way.
  init(originLink raw: String) throws {
    guard let url = URLComponents(string: raw), let scheme = url.scheme, ["http", "https"].contains(scheme),
      let host = url.host, !host.isEmpty, url.user == nil, url.password == nil, raw.count < 4096,
      url.port.map({ (1...65535).contains($0) }) ?? true
    else { throw PairError.invalid }
    let query = URLComponents(string: "?" + (url.fragment ?? ""))?.queryItems ?? []
    guard Set(query.map { $0.name }).count == query.count else { throw PairError.invalid }
    let values = Dictionary(query.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $1 })
    guard values["v"] == "1", let room = values["room"],
      room.range(of: "^[A-Z0-9]{4,12}$", options: .regularExpression) != nil,
      let token = values["token"], token.count >= 20, token.count <= 128
    else { throw PairError.invalid }
    var ws = url
    ws.scheme = url.scheme == "https" ? "wss" : "ws"
    let endpointPath = values["path"] ?? "/ws"
    guard
      endpointPath.range(of: "^/(?!/)[A-Za-z0-9_/-]{1,127}$", options: .regularExpression) != nil
    else { throw PairError.invalid }
    ws.path = endpointPath
    if let rawPort = values["tlsPort"], let port = Int(rawPort), (1...65535).contains(port),
      let pin = values["pin"],
      pin.range(of: "^[a-fA-F0-9]{64}$", options: .regularExpression) != nil
    {
      ws.scheme = "wss"
      ws.port = port
      self.fingerprint = pin.lowercased()
    } else {
      guard values["tlsPort"] == nil && values["pin"] == nil else { throw PairError.invalid }
      self.fingerprint = nil
    }
    if let key = values["key"] {
      guard fingerprint != nil, Self.validKeyPin(key) else { throw PairError.invalid }
      self.keyPin = key
    }
    ws.query = nil
    ws.fragment = nil
    guard let endpoint = ws.url else { throw PairError.invalid }
    self.endpoint = endpoint
    self.room = room
    self.token = token
    self.credential = nil
    self.origin = "\(scheme)://\(host):\(url.port ?? (scheme == "https" ? 443:80))"
    // The desktop app adds its relay room: relay=<room>~<token> (and relayorigin when not controller.plus).
    if let r = values["relay"] {
      let parts = r.split(separator: "~", maxSplits: 1).map(String.init)
      let origin = values["relayorigin"].map { RelayDirectory.origin($0) } ?? Self.defaultRelay
      if parts.count == 2, parts[0].range(of: "^[A-Z0-9]{4,12}$", options: .regularExpression) != nil,
        (20...128).contains(parts[1].count), let origin
      {
        self.relayRoom = (origin, parts[0], parts[1])
      }
    }
  }
  static func validKeyPin(_ key: String) -> Bool { key.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression) != nil }
  enum PairError: LocalizedError {
    case invalid
    var errorDescription: String? { tr("Scan a Controller+ QR code, or enter the code under it.") }
  }
}
enum PlayerName {
  /// The JSON contract counts UTF-16 units. Keep whole characters within that limit.
  static func clean(_ raw: String) -> String {
    var text = "", length = 0
    for character in raw.trimmingCharacters(in:.whitespacesAndNewlines) {
      let part = String(character), count = part.utf16.count
      if length+count > 24 { break }
      text += part; length += count
    }
    return text.isEmpty ? "Player" : text
  }
}
struct Controls {
  var axes = [Double](repeating: 0, count: 4)
  var buttons = [Double](repeating: 0, count: 16)
  var motion: [String: [Double]]?
  /// Monotonic milliseconds from the touch or sensor, never part of state comparison.
  var at: Double?
}
/// The cap follows the finger even while connecting. A press that began before
/// the host was available must lift before it can become a new game input.
struct LinkPresses {
  private var down = 0, local = 0
  private var partsDown = Set<String>(), localParts = Set<String>()
  mutating func pause() { local = down; localParts = partsDown }

  /// `lever` is a button that repeats a lever's position (the throttle on the right trigger). It
  /// is no press: it goes out again as soon as the host is back.
  mutating func route(_ state: Controls, paused: Bool, lever: Int? = nil) -> Controls? {
    down = 0
    for i in state.buttons.indices where state.buttons[i] > 0 && i != lever { down |= 1 << i }
    if paused { local = down; return nil }
    local &= down
    guard local != 0 else { return state }
    var result = state
    for i in result.buttons.indices where local & (1 << i) != 0 { result.buttons[i] = 0 }
    return result
  }

  mutating func parts(_ held: [String], paused: Bool) -> [String] {
    partsDown = Set(held)
    if paused { localParts = partsDown; return [] }
    localParts.formIntersection(partsDown)
    return held.filter { !localParts.contains($0) }
  }
}

/// A gamepad connected to the phone. When a list opens or closes, a button still down on it belongs to what
/// was there before and counts again once it was let go. Sticks and triggers are positions and count at once,
/// except on a list, where the left stick is the arrows.
struct PhysicalPad {
  private var last = Controls(), held = Set<Int>(), pushed = false, arrow: Int?
  private static func push(_ c: Controls) -> Double { max(abs(c.axes[0]), abs(c.axes[1])) }
  mutating func hold() {
    held = Set(last.buttons.indices.filter { $0 != 6 && $0 != 7 && last.buttons[$0] > 0.5 })
    pushed = Self.push(last) >= 0.4
    arrow = nil
  }
  mutating func route(_ c: Controls) -> Controls {
    last = c
    held = held.filter { c.buttons[$0] > 0.5 }
    if Self.push(c) < 0.4 { pushed = false }
    var out = c
    for i in held { out.buttons[i] = 0 }
    return out
  }
  /// The left stick as arrows: the stronger direction from 0.6 on, until that push falls below 0.4.
  mutating func arrows(_ routed: Controls) -> Controls {
    let x = routed.axes[0], y = routed.axes[1], ways = [(12, -y), (13, y), (14, -x), (15, x)]
    if let now = arrow, ways[now - 12].1 < 0.4 { arrow = nil }
    if arrow == nil, !pushed, let way = ways.max(by: { $0.1 < $1.1 }), way.1 >= 0.6 { arrow = way.0 }
    var out = routed
    if let arrow { out.buttons[arrow] = 1 }
    return out
  }
}

enum SeatStore {
  static func read(_ key: String) -> String? {
    let q: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Controller+.seats",
      kSecAttrAccount as String: key, kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var result: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let d = result as? Data
    else { return nil }
    return String(data: d, encoding: .utf8)
  }
  static func write(_ key: String, _ value: String?) {
    let q: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Controller+.seats",
      kSecAttrAccount as String: key,
    ]
    SecItemDelete(q as CFDictionary)
    if let value {
      var n = q
      n[kSecValueData as String] = Data(value.utf8)
      n[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      SecItemAdd(n as CFDictionary, nil)
    }
  }
}
protocol SessionSocket: AnyObject {
  func send(_ message: URLSessionWebSocketTask.Message, completionHandler: @escaping @Sendable (Error?) -> Void)
  func cancel(with closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?)
}
extension URLSessionWebSocketTask: SessionSocket {}

protocol SessionCandidate: SessionSocket {
  var maximumMessageSize: Int { get set }
  var closeCode: URLSessionWebSocketTask.CloseCode { get }
  var closeReason: Data? { get }
  func resume()
  func receive() async throws -> URLSessionWebSocketTask.Message
}
extension SessionCandidate { var closeReason: Data? { nil } }
extension URLSessionWebSocketTask: SessionCandidate {}

@MainActor protocol SessionPeer: AnyObject {
  var id: String { get }
  var isOpen: Bool { get }
  var route: String? { get }
  func receive(_ data: [String: Any])
  @discardableResult func sendInput(_ bytes: Data) -> Bool
  @discardableResult func sendReliable(_ bytes: Data) -> Bool
  func close(notify: Bool)
}
@MainActor protocol NegotiatingPeer: SessionPeer {
  var state: PeerLink.State { get }
  var onSignal: (([String: Any]) -> Void)? { get set }
  var onInput: ((Data) -> Void)? { get set }
  var onControl: (([String: Any]) -> Void)? { get set }
  var onState: ((PeerLink.State) -> Void)? { get set }
  func start()
}
extension PeerLink: NegotiatingPeer {}

@MainActor final class ControllerSession {
  static let supportedFeatures = ["input-time", "surface-patch", "motion-state", "view-result", "relay-drain", "peer-drain", "surface-quick", "surface-keyboard-live", "surface-icons-2"]
  private(set) var features = Set<String>()
  var onWelcomeBack: ((String) -> Void)?
  /// A notice in the app's words, with the names in it (other players', sent by the game) for the
  /// name rule where it is drawn in capitals.
  var onNotice: ((_ text: String, _ names: [String]) -> Void)?
  var onHostPresence: ((Bool?) -> Void)?
  private(set) var hostPresent: Bool?
  private var roomPlayers: [String: (name: String, connected: Bool)]?
  private var approvalIssue: ConnectionIssue?
  private var awaitingController = false, approvalWaiting = false, hasJoined = false
  private var motionState = MotionState(tilt: "off", receiving: false)
  /// The phone's network ("wifi", "cellular", "ethernet", "other"); the game sees it on this
  /// player, and the controller shows a quiet mark on mobile data.
  private(set) var network = "unknown"
  private(set) var networkAvailable = true
  var onNetwork: ((String) -> Void)?
  private let pathMonitor = NWPathMonitor()
  let settings = ControllerSettingsChannel()
  /// The player's saved approval of a remembered computer's settings panel (injectable for tests).
  var settingsTrust: (String) -> Bool = { ComputerStore.allowsSettings($0) }
  var saveSettingsTrust: (String) -> Void = { ComputerStore.allowSettings($0) }
  /// The remembered computer this connection is authenticated as: its pairing key or pinned
  /// certificate was checked. A frame's own "computer" or "settings" field never counts.
  var settingsPeer: String? {
    guard let id = computerID, pairing?.fingerprint != nil || pairing?.credential != nil || pairing?.computerAddress != nil else { return nil }
    return id
  }
  private func welcomeSettings(_ offered: Any?) {
    let peer = settingsPeer
    settings.welcome(offered, peer: peer, trusted: peer.map(settingsTrust) ?? false)
  }
  /// The player tapped Allow on this phone for the computer still connected.
  func allowComputerSettings(_ id: String) {
    guard id == settingsPeer, settings.grant(id) else { return }
    saveSettingsTrust(id)
  }
  /// Where a game-drawn screen really comes from, for the strip above it: the connection's host
  /// (and a non-default port), never its path, query or fragment. On a relay the service's
  /// domain comes first and the game's own name follows in quotes, as a claim, not an origin.
  var originLabel: String { Self.originLabel(endpoint: pairing?.endpoint, relay: pairing?.viaRelay == true || pairing?.followsRelayMoves == true, title: targetName == "Game or computer" ? nil : targetName) }
  nonisolated static func originLabel(endpoint: URL?, relay: Bool, title: String?) -> String {
    guard let endpoint, let raw = endpoint.host, !raw.isEmpty else { return "" }
    var host = raw.lowercased()
    if host.contains(":") { host = "[" + host + "]" }
    let defaultPort = endpoint.scheme == "wss" || endpoint.scheme == "https" ? 443 : 80
    if let port = endpoint.port, port != defaultPort { host += ":\(port)" }
    let shown = (title ?? "").unicodeScalars.filter {
      ![.control, .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory)
    }
    let name = String(String(String.UnicodeScalarView(shown)).trimmingCharacters(in: .whitespaces).prefix(32))
    guard relay, !name.isEmpty else { return host }
    return host + " · \u{201c}" + name + "\u{201d}"
  }
  private(set) var journal = ConnectionJournal()
  private(set) var issue: ConnectionIssue?
  private(set) var targetName = "Game or computer", hostVersion = "Not provided", routeName = "Not connected"
  var onIssue: ((ConnectionIssue?) -> Void)?
  private var localIssue: ConnectionIssue?, hostNotice: ConnectionIssue?
  /// The computer's reason this phone's input does not reach it (its room state), shown like a
  /// notice of its own until the computer stops reporting it.
  private var desktopIssue: ConnectionIssue?, desktopProblem: String?
  /// The computer's system ("macOS", "Windows", "Linux") from its welcome, else as remembered.
  private var welcomeOS: String?
  private var computerOS: String? {
    if let welcomeOS { return welcomeOS }
    guard let id = computerID else { return nil }
    return ComputerStore.all().first(where: { $0.id == id })?.os
  }
  private var refusals = Set<String>()
  private var desktopPeer = false
  private var desktopEvents = DesktopEventQueue()
  private var desktopController = ""
  var isComputer: Bool { desktopPeer || computerID != nil || pairing?.fingerprint != nil || pairing?.computerAddress != nil }
  private var beganOpen = 0.0, lastRoute = ""
  private var localProbe: NWConnection?
  private let observeNetwork: Bool
  private var probeGeneration = 0
  private var localDenied = false
  private var trustDelegate: PinnedConnection?, upgradeTrust: PinnedConnection?

  func record(_ text: String, code: String? = nil) { journal.append(text, code: code) }
  func showIssue(_ value: ConnectionIssue?) {
    localIssue = value
    refreshIssue()
  }
  func clearMotionIssue() {
    if localIssue?.code.hasPrefix("M") == true { showIssue(nil) }
  }
  private func refreshIssue() {
    let advisory = localIssue?.code.hasPrefix("M") == true || ready && ["L2", "L4", "N4"].contains(localIssue?.code ?? "")
    let presence: ConnectionIssue? = hostPresent == false ? .make("G2") : nil
    let waiting: ConnectionIssue? = awaitingController ? .make("G1") : nil
    // The computer's and the game's own words come before network advice that can wait.
    let hosted: ConnectionIssue? = approvalIssue ?? hostNotice ?? desktopIssue
    let selected: ConnectionIssue?
    if ready && hostPresent == false { selected = presence }
    else if advisory { selected = presence ?? hosted ?? waiting ?? localIssue }
    else { selected = localIssue ?? presence ?? hosted ?? waiting }
    let next = isComputer ? selected?.forComputer : selected
    guard issue != next else { return }
    issue = next
    if let next, !next.fromHost { record(next.diagnosticExplanation, code: next.code) }
    onIssue?(next)
    if let next { onStatus?(next.shownSummary, next.summary) }
  }
  private var computerName: String {
    if let id = computerID, let c = ComputerStore.all().first(where: { $0.id == id }) { return c.name }
    return targetName == "Game or computer" ? "Your computer" : targetName
  }
  private var connectionStep: String {
    if pairing?.viaRelay == true || pairing?.endpoint.host == "controller.plus" { return "trying controller.plus" }
    if pairing?.fingerprint != nil || pairing?.endpoint.host.flatMap(DiagnosticPrivacy.localAddress) != nil { return "trying the direct connection" }
    return "trying the server"
  }
  private var serverLabel: String { pairing?.viaRelay == true || pairing?.endpoint.host == "controller.plus" ? "controller.plus" : "the server" }
  private func logOpen() {
    let address = pairing?.endpoint.host.flatMap(DiagnosticPrivacy.localAddress).map { " at " + $0 } ?? ""
    let text = "\(retry == 0 ? "Connecting" : "Reconnecting") · attempt \(retry + 1) · \(connectionStep)\(address)"
    record(text)
    let shown = Self.attemptLine(reconnecting: retry != 0, attempt: retry + 1, step: connectionStep) + (pairing?.endpoint.host.flatMap(DiagnosticPrivacy.localAddress).map { " " + tr("at {0}", $0) } ?? "")
    if localIssue == nil || ["N6","N3","N2","N4","G1"].contains(localIssue?.code ?? "") {
      showIssue(.make(hasJoined ? "N3" : "N6", computer: computerName, attempt: retry + 1, step: connectionStep))
    }
    else { onStatus?(shown, text) }
    onConnection?(shown)
  }
  private func probeLocal(_ p: Pairing) {
    guard observeNetwork else { return }
    localProbe?.cancel(); localProbe = nil
    probeGeneration += 1
    let serial = probeGeneration
    guard let host = p.endpoint.host, DiagnosticPrivacy.localAddress(host) != nil,
      let value = UInt16(exactly: p.endpoint.port ?? 443), let port = NWEndpoint.Port(rawValue: value) else { return }
    // A path for this local endpoint exposes Local Network denial; the internet's default
    // NWPath can remain satisfied while local access is denied.
    let probe = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
    localProbe = probe
    probe.pathUpdateHandler = { [weak self] path in
      let denied = path.unsatisfiedReason == .localNetworkDenied
      guard denied || path.status == .satisfied else { return }
      Task { @MainActor in self?.localPath(denied: denied, serial: serial) }
    }
    probe.stateUpdateHandler = { [weak self, weak probe] state in
      if case .ready = state {
        Task { @MainActor in self?.localPath(denied: false, serial: serial) }
        probe?.cancel()
      } else if probe?.currentPath?.unsatisfiedReason == .localNetworkDenied {
        Task { @MainActor in self?.localPath(denied: true, serial: serial) }
      }
    }
    probe.start(queue: DispatchQueue(label: "controller.plus.local-permission"))
  }
  private func localPath(denied: Bool, serial: Int) {
    guard serial == probeGeneration, !closed else { return }
    if denied {
      localDenied = true
      showIssue(.make("L1", computer: computerName))
    } else if localDenied {
      localDenied = false
      if localIssue?.code == "L1" { showIssue(nil) }
    }
  }
  private func pinChanged(current: Int, upgrading: Bool = false) {
    guard current == generation, !closed else { return }
    // A legacy leaf fingerprint cannot tell renewal from a changed key. The
    // pairing-bound relay challenge can authenticate the current key without a scan.
    let expectedKey = upgrading ? upgradeTrust?.keyPin : trustDelegate?.keyPin
    if expectedKey == nil, upgrading {
      stopDirectUpgrade()
      record("Direct upgrade could not verify the saved certificate; keeping the current connection.", code: "L5")
      return
    }
    if relayFallback() != nil, !upgrading { useRelay(ifStill: current); return }
    let observedKey = upgrading ? upgradeTrust?.observedKeyPin : trustDelegate?.observedKeyPin
    let code = expectedKey != nil && observedKey != nil && observedKey != expectedKey ? "L3" : "L5"
    record(code == "L3" ? "The computer’s key differs from the saved key." : "The saved certificate could not verify this computer.", code: code)
    if upgrading { stopDirectUpgrade() } else { failConnection() }
    showIssue(.make(code, computer: computerName))
  }
  private func welcomed(_ frame: [String: Any]) {
    let computer = frame["computer"] as? [String: Any]
    let policy = (frame["manifest"] as? [String: Any])?["policy"] as? [String: Any]
    desktopPeer = desktopPeer || computer != nil || policy?["desktopControl"] as? Bool == true
    if let name = computer?["name"] as? String { targetName = String(name.prefix(48)) }
    welcomeOS = (computer?["os"] as? String).map { String($0.prefix(16)) }
    hostVersion = String((computer?["version"] as? String ?? (frame["app"] as? [String: Any])?["version"] as? String ?? "Not provided").prefix(32))
    hostNotice = nil; desktopIssue = nil; desktopProblem = nil
    hasJoined = true; awaitingController = true
    if frame["pending"] as? Bool == true || (pairing?.credential == nil && computerID == nil && Self.approvalCode(pairingCode) != nil && frame["pending"] as? Bool != false) { receiveApproval(frame) }
    if !["L1", "L2", "L3", "L4"].contains(localIssue?.code ?? "") || pairing?.viaRelay != true { localIssue = nil }
    record("Connected · \(Int(max(0, uptimeMs - beganOpen))) ms · \(displayPlayerID.uppercased())")
    refreshIssue()
  }
  private var statusFrames = false
  var onLinkStatus: ((ControllerLinkStatus) -> Void)?
  private var linkState = ControllerLinkStatus.State.off
  var linkStatus: ControllerLinkStatus {
    ControllerLinkStatus(state: ready && hostPresent == false ? .lost : linkState, roundTrip: roundTrip, cellular: network == "cellular")
  }
  private func setLinkState(_ state: ControllerLinkStatus.State) {
    linkState = state
    onLinkStatus?(linkStatus)
  }
  /// Terminal failures stay red until the player leaves or starts another join.
  private func failConnection() {
    close()
    setLinkState(.lost)
  }
  var onReady: ((Bool) -> Void)?
  var onFrame: ((String, [String: Any]) -> Void)?
  /// What the connection is doing: the words shown, and the same in English (journal wording).
  var onStatus: ((_ shown: String, _ english: String) -> Void)?
  /// The connection line on the glass, in the app's language.
  var onConnection: ((String) -> Void)?
  /// "Reconnecting · attempt 2 · trying controller.plus" in the app's language.
  static func attemptLine(reconnecting: Bool, attempt: Int, step: String) -> String {
    reconnecting ? tr("Reconnecting · attempt {0} · {1}", attempt, ConnectionIssue.shownStep(step))
      : tr("Connecting · attempt {0} · {1}", attempt, ConnectionIssue.shownStep(step))
  }
  var onPlayer: ((String) -> Void)?
  /// The remembered computers changed (one was added, updated or forgotten).
  var onComputers: ((String?) -> Void)?
  /// The remembered computer this connection belongs to, if any.
  var computerID: String?
  private(set) var connectionDetails = "Not connected."
  private var method = "link", route = "", tier = "standard", pairingCode = ""
  private var submittedProof: String?
  private var lastPing = 0.0, roundTrip: Double?
  /// Each answered ping probe (ms) after the route label is updated, and each reconnect after
  /// a join. Health summaries only; never called per input.
  var onRoundTrip: ((Double) -> Void)?
  var onReconnect: (() -> Void)?
  /// The route by the health feed's names (local, direct, relay, pro, game).
  private(set) var metricRoute = "unknown"
  /// How the welcome reached this phone, for Usage data's join: known before the route above is.
  var joinRoute: String {
    if route == "relay" || pairing?.viaRelay == true { return "relay" }
    return route == "local" || pairing?.endpoint.host.flatMap(DiagnosticPrivacy.localAddress) != nil ? "local" : "direct"
  }
  private var pings = [Double: Double]()
  var socket: SessionSocket?
  var transportSession: URLSession?
  var pairing: Pairing?
  private var name = "Player", resume: String?, seq = 0, retry = 0
  var generation = 0, closed = true
  var ready = false {
    didSet {
      if ready { hasJoined = true } else { settings.reset() }
      setLinkState(ready ? .connected : closed ? .off : .connecting)
      onReady?(ready)
    }
  }
  private var suspended = false
  private var heartbeat: Timer?
  private let automaticHeartbeat: Bool
  var retryTask: Task<Void, Never>?
  /// When the game or computer was last heard from (ms of uptime), over any route, and over the
  /// direct peer link alone. Pongs arrive every few seconds, so a long silence means it is gone.
  private var lastHeard = 0.0, lastPeerHeard = 0.0
  var clock: () -> Double = { ProcessInfo.processInfo.systemUptime * 1000 }
  private var uptimeMs: Double { clock() }
  private(set) var playerID = ""
  var displayPlayerID: String { directSeatHint ?? playerID }
  var controls = Controls()
  // Wire format 1 and the peer link: input leaves through the pacer, over a direct WebRTC link
  // when the game offers one, else over this socket (binary when the other side understands it).
  var wire = false
  let pacer = InputPacer()
  var peer: SessionPeer?
  var peerFactory: ([[String: Any]]) -> NegotiatingPeer = { PeerLink(iceServers: $0) }
  // Only cache the original host offer. TURN credentials apply to one attempt.
  private var peerOffer: [[String: Any]]?
  private var awaitingIce = false, peerFailures = 0, slowReplies = 0
  private var peerRetryAt = Double.infinity, peerDeadline = Double.infinity
  private var lastPeerStart = -Double.infinity
  private var answeredPeerID: String?
  private var answeredPeerNumbered = false
  let peerDrain = PeerInputDrain()
  private var retiringPeer: SessionPeer?
  private struct RetiringFence {
    let token: String, epoch: String
    let revision: Int, sequence: Int
    var retryAt: Double, transferred: Bool
  }
  private var retiringFence: RetiringFence?
  /// Switches to the relay when the computer's local address does not answer quickly.
  private var fallbackTimer: Timer?
  let directUpgrade = DirectUpgrade()
  private var directHint: DirectAddress?
  var directSeatHint: String?
  private var rememberedDirectAddress: DirectAddress?
  private var upgradeSocket: SessionCandidate?
  var candidateFactory: ((URLSession, URLRequest, @escaping @Sendable (SessionSocket) -> Void) -> SessionCandidate)?
  var socketFactory: ((URLSession, URLRequest) -> SessionCandidate)?
  private var upgradeTransport: URLSession?
  private var lastRelaySequence = 0
  private var retiringSocket: SessionSocket?
  private var retiringTransport: URLSession?
  private var phoneNonce = ""
  private var keyChallengeNonce: String?
  /// A scanned code from a computer this phone already remembers: kept while the phone tries its
  /// pairing first, and used as it is if the computer turns out to have forgotten the phone.
  private var scannedFallback: (raw: String, method: String)?
  var inputOnPeer = false
  private var relayAsked = false, jsonMotion = false
  /// A relay sent this connection attempt to another relay already (at most one move an attempt).
  private var movedThisAttempt = false, openingMove = false
  /// The hello of this connection attempt asked for a saved seat.
  private var askedForSeat = false
  private var peerPings = [UInt16: Double](), nextPeerPing: UInt16 = 0

  // State follows ownership rather than duplicating the socket/candidate flags.
  enum ConnectionState { case stopped, connecting, ready, probing, draining, retrying, suspended }
  var connectionState: ConnectionState {
    if closed { return .stopped }
    if suspended { return .suspended }
    if !ready { return retryTask == nil ? .connecting : .retrying }
    if retiringSocket != nil { return .draining }
    if directUpgrade.attempt != nil { return .probing }
    return .ready
  }
  private var acceptsInput: Bool {
    switch connectionState {
    case .ready, .probing, .draining: return true
    default: return false
    }
  }
  /// The only exit from a socket incarnation. Invalidate callbacks before
  /// closing resources; no peer, journal, queued input or timer outlives it.
  private func leaveConnection(_ next: ConnectionState, finalNeutral: Bool = false) {
    precondition([.stopped, .connecting, .retrying, .suspended].contains(next))
    if finalNeutral, acceptsInput { neutral() }
    generation += 1
    desktopEvents.reset(); desktopController = ""
    localProbe?.cancel(); localProbe = nil; probeGeneration += 1
    closed = next == .stopped
    suspended = next == .suspended
    ready = false
    if next == .connecting || next == .retrying { pauseDirectUpgrade() } else { stopDirectUpgrade() }
    clearPeerOffer()
    stopPeer(notify: false)
    pacer.reset()
    controls = Controls()
    features = []
    wire = false
    pacer.timing = false
    pacer.pacing = .socket
    jsonMotion = false
    statusFrames = false
    settings.reset()
    heartbeat?.invalidate(); heartbeat = nil
    fallbackTimer?.invalidate(); fallbackTimer = nil
    retryTask?.cancel(); retryTask = nil
    let previous = socket
    socket = nil
    previous?.cancel(with: next == .suspended ? .goingAway : .normalClosure, reason: nil)
    transportSession?.invalidateAndCancel(); transportSession = nil
    directHint = nil; directSeatHint = nil; rememberedDirectAddress = nil
    pings.removeAll(); peerPings.removeAll()
    lastHeard = 0; lastPeerHeard = 0; lastPing = 0; roundTrip = nil
    slowReplies = 0
    seq = 0; lastRelaySequence = 0
    submittedProof = nil; keyChallengeNonce = nil
  }
  init(observeNetwork: Bool = true, automaticHeartbeat: Bool = true) {
    self.observeNetwork = observeNetwork
    self.automaticHeartbeat = automaticHeartbeat
    settings.send = { [weak self] in self?.sendRaw($0) }
    pacer.send = { [weak self] bytes, isRepeat, edge in self?.sendBytes(bytes, isRepeat: isRepeat, edge: edge) }
    pathMonitor.pathUpdateHandler = { [weak self] path in
      let kind =
        path.status != .satisfied ? "unknown"
        : path.usesInterfaceType(.wifi) ? "wifi"
        : path.usesInterfaceType(.wiredEthernet) ? "ethernet"
        : path.usesInterfaceType(.cellular) ? "cellular" : "other"
      let available = path.status == .satisfied
      let denied = path.unsatisfiedReason == .localNetworkDenied
      Task { @MainActor [weak self] in
        guard let self else { return }
        self.networkPathChanged(kind, available: available, localNetworkDenied: denied)
      }
    }
    if observeNetwork { pathMonitor.start(queue: DispatchQueue(label: "controller.plus.network")) }
  }
  deinit { pathMonitor.cancel() }
  /// Network loss can precede a socket's close. Notify private renderers at that
  /// boundary, even when the network kind was already unknown.
  func networkPathChanged(_ kind: String, available: Bool, localNetworkDenied: Bool = false) {
    let lost = networkAvailable && !available
    networkAvailable = available
    if !closed, !available {
      if lost { neutral() }
      showIssue(.make("N1"))
    }
    else if localIssue?.code == "N1", available { showIssue(nil) }
    if localNetworkDenied && !closed { localDenied = true; showIssue(.make("L1")) }
    networkChanged(kind)
  }
  private func networkChanged(_ kind: String) {
    // Captures and tests of the mobile-data mark.
    let kind = ProcessInfo.processInfo.arguments.contains("--fake-cellular") ? "cellular" : kind
    guard kind != network else { return }
    directUpgrade.networkChanged(now: uptimeMs / 1000)
    if kind != "unknown" { expeditePeer() }
    network = kind
    record("Network: " + (kind == "unknown" ? "none" : kind))
    if !closed, !networkAvailable, !ready { showIssue(.make("N1")) }
    else if ready, pairing?.viaRelay == true, kind == "cellular", localIssue == nil { showIssue(.make("L4", computer: computerName)) }
    else if localIssue?.code == "N1", networkAvailable { showIssue(nil) }
    // A Wi-Fi change may make a saved local address reachable again. Keep the relay seat alive.
    if ready, kind == "wifi", pairing?.viaRelay == true { startDirectUpgrade() }
    onLinkStatus?(linkStatus)
    onNetwork?(kind)
    // Only to servers that said they understand it (older desktop apps would refuse the frame).
    if ready, statusFrames { sendRaw(["v": 1, "type": "status", "network": kind]) }
  }
  private var cacheKey: String { pairing.map(Self.seatKey) ?? "" }
  private static func seatKey(_ p: Pairing) -> String {
    p.endpoint.absoluteString + "/" + p.room + "#" + (p.fingerprint ?? "system-trust")
  }
  /// A link that should not wait for the first-name prompt: a computer's pairing code, or a game
  /// this phone already has a kept seat in.
  static func skipsNamePrompt(_ raw: String) -> Bool {
    guard let p = try? Pairing(raw) else { return false }
    return p.fingerprint != nil || SeatStore.read(seatKey(p)) != nil
  }
  func connect(to computer: RememberedComputer, name: String) throws {
    guard let secret = ComputerStore.secret(for: computer.id) else { throw Pairing.PairError.invalid }
    let parsed = try Pairing(remembered: computer, secret: secret)
    scannedFallback = nil
    close()
    pairing = parsed
    computerID = computer.id
    self.name = PlayerName.clean(name)
    targetName = computer.name
    localIssue = nil; hostNotice = nil; desktopIssue = nil; desktopProblem = nil; refreshIssue()
    method = "remembered"
    resume = SeatStore.read(cacheKey)
    closed = false
    suspended = false
    retry = 0
    open()
    checkRelay(parsed.untrustedRelay)
  }
  /// Forget a computer here and, when connected to it, tell it to forget this phone too.
  func unpair(_ id: String) {
    let current = computerID == id
    if current, ready { event("unpair") }
    if current {
      let previousCache = cacheKey
      close(); SeatStore.write(previousCache, nil); resume = nil
      pairing = nil; computerID = nil
    }
    ComputerStore.remove(id)
    onComputers?(nil)
  }
  func join(_ raw: String, name: String, method: String = "link", usePairing: Bool = true) throws {
    let parsed = try Pairing(raw)
    // A code from a computer this phone already remembers (the same certificate): come back as
    // that phone, with its pairing, so the computer keeps one seat for it however it arrives and
    // does not remember it twice. Only when the pairing also reaches the computer from another
    // network; otherwise, and if the computer has forgotten this phone, the code is used as is.
    if usePairing, let fingerprint = parsed.fingerprint,
      var known = ComputerStore.all().first(where: { $0.fingerprint == fingerprint || parsed.keyPin != nil && $0.keyPin == parsed.keyPin }),
      ComputerStore.secret(for: known.id) != nil,
      let host = parsed.endpoint.host
    {
      known.host = host
      known.port = parsed.endpoint.port ?? known.port
      known.path = parsed.endpoint.path.isEmpty ? known.path : parsed.endpoint.path
      ComputerStore.save(known, secret: nil)
      try connect(to: known, name: name)
      scannedFallback = (raw, method)
      return
    }
    close()
    scannedFallback = nil
    computerID = nil
    pairing = parsed
    self.name = PlayerName.clean(name)
    self.method = method
    targetName = "Game or computer"; hostVersion = "Not provided"; desktopPeer = false
    localIssue = nil; hostNotice = nil; desktopIssue = nil; desktopProblem = nil; refreshIssue()
    resume = SeatStore.read(cacheKey)
    closed = false
    suspended = false
    retry = 0
    open()
    checkRelay(parsed.untrustedRelay)
  }
  func open() {
    guard !closed, let p = pairing else { return }
    leaveConnection(.connecting)
    let current = generation
    movedThisAttempt = openingMove
    openingMove = false
    refusals.removeAll()
    onLinkStatus?(linkStatus)
    relayAsked = false
    beganOpen = uptimeMs
    probeLocal(p)
    let request = URLRequest(url: p.endpoint, timeoutInterval: 10)
    transportSession?.invalidateAndCancel()
    let trust = PinnedConnection(fingerprint: p.fingerprint, keyPin: p.keyPin, mismatch: { [weak self] in
        Task { @MainActor in self?.pinChanged(current: current) }
      })
    trustDelegate = trust
    let transport = URLSession(
      configuration: .ephemeral, delegate: trust,
      delegateQueue: nil)
    transportSession = transport
    let task = socketFactory?(transport, request) ?? transport.webSocketTask(with: request)
    socket = task
    task.maximumMessageSize = 262144
    task.resume()
    logOpen()
    let greeting = hello(for: p)
    askedForSeat = greeting["resume"] != nil
    sendRaw(greeting)
    receive(task, current)
    fallbackTimer?.invalidate()
    fallbackTimer = nil
    if relayFallback() != nil {
      fallbackTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
        Task { @MainActor in self?.useRelay(ifStill: current) }
      }
    }
    heartbeat?.invalidate()
    if automaticHeartbeat {
      heartbeat = Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] _ in
        Task { @MainActor in self?.tick() }
      }
    }
  }
  func hello(for p: Pairing, resuming: Bool = true) -> [String: Any] {
    var hello: [String: Any] = [
      "v": 1, "type": "hello", "role": "player", "room": p.room, "token": p.token, "name": name,
      "capabilities": [
        "input.touch", "input.motion", "input.remote", "input.gamepad", "input.drawing", "input.text",
        "view.private", "output.haptics", "output.audio", "output.feedback.v1",
      ],
      "wire": 1, "peer": ["webrtc"], "pairingUpdates": 1, "motionRevision": 1,
      "features": Self.supportedFeatures,
      // Which app this is, so a game that needs a newer Controller+ can say so.
      "app": ["platform": "ios", "version": AppVersion.current],
      "network": network,
    ]
    if resuming, let resume { hello["resume"] = resume }
    if let address = p.computerAddress, let credential = p.credential {
      // A remembered phone asks the relay for its computer by address. The computer proves it
      // holds the pairing first, then the phone answers; the key itself never travels.
      hello.removeValue(forKey: "room")
      hello.removeValue(forKey: "token")
      hello.removeValue(forKey: "resume")
      phoneNonce = Self.nonce()
      hello["computer"] = ["id": address, "pairing": credential.id, "nonce": phoneNonce]
    } else if let credential = p.credential {
      hello.removeValue(forKey: "room")
      hello.removeValue(forKey: "token")
      hello["pairing"] = ["id": credential.id, "secret": credential.secret]
    } else if p.fingerprint != nil {
      // Encrypted desktop pairing: ask the computer to remember this phone.
      hello["remember"] = ["device": ComputerStore.deviceID, "name": String(name.prefix(48)), "platform": "iOS"]
    }
    return hello
  }
  private func receive(_ task: SessionCandidate, _ current: Int) {
    Task {
      do {
        let message = try await task.receive()
        guard current == generation, !closed else { return }
        lastHeard = uptimeMs
        let data: Data
        switch message {
        case .string(let s): data = Data(s.utf8)
        case .data(let d): data = d
        @unknown default: return
        }
        guard data.count < 262144, let frame = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
          receive(task, current)
          return
        }
        // Rule 4: the room or computer lives on another relay (the frame may omit "v").
        if frame["type"] as? String == "relay-moved", frame["v"] == nil || SurfaceModel.integer(frame["v"]) == 1 {
          if !relayMoved(frame, current: current) { receive(task, current) }
          return
        }
        guard SurfaceModel.integer(frame["v"]) == 1, let type = frame["type"] as? String else {
          receive(task, current)
          return
        }
        if type == "challenge" {
          answerChallenge(frame)
          receive(task, current)
          return
        }
        if type == "welcome" {
          let returning = resume != nil
          fallbackTimer?.invalidate()
          lastHeard = uptimeMs
          retry = 0
          playerID = frame["playerId"] as? String ?? ""
          resume = frame["resume"] as? String
          SeatStore.write(cacheKey, resume)
          route = (frame["connection"] as? [String: Any])?["route"] as? String ?? ""
          tier = frame["tier"] as? String ?? "standard"
          if !inputOnPeer { pacer.pacing = tier == "premium" ? .socketPro : .socket }
          pairingCode = pairing?.credential != nil && frame["pending"] as? Bool != true ? "" : Self.approvalCode(frame["pairingCode"] as? String ?? "") ?? ""
          wire = frame["wire"] as? Int == 1
          features = Set(frame["features"] as? [String] ?? []).intersection(Self.supportedFeatures)
          pacer.timing = features.contains("input-time")
          desktopEvents.reset(); desktopEvents.interval = (frame["eventRate"] as? Int ?? 20) > 20 ? 0 : 70
          statusFrames = frame["status"] as? Int == 1
          ready = true
          reportMotion(motionState, force: true)
          // The network may have been learned after the hello went out.
          if statusFrames, network != "unknown" { sendRaw(["v": 1, "type": "status", "network": network]) }
          remember(frame)
          welcomeSettings(frame["settings"])
          if pairing?.viaRelay != true, computerID != nil { directSeatHint = playerID }
          startDirectUpgrade()
          welcomed(frame)
          updateConnection()
          if pairing?.viaRelay == true, localDenied { showIssue(.make("L1", computer: computerName)) }
          else if pairing?.viaRelay == true, network == "cellular" { showIssue(.make("L4", computer: computerName)) }
          if let offer = frame["peer"] as? [String: Any] { offerPeer(offer) }
          if returning { onWelcomeBack?(name) }
        }
        if type == "surface-patch", !features.contains("surface-patch") {
          receive(task, current)
          return
        }
        if type == "view", let view = frame["view"] as? [String: Any] {
          receiveDesktopView(view)
        }
        if type == "approval" { receiveApproval(frame) }
        if type == "paired", ready, pairing?.fingerprint != nil {
          remember(frame)
          if let id = settingsPeer { settings.identify(id, trusted: settingsTrust(id)) }
        }
        if type == "handoff" { closeRetiringRelay() }
        if type == "settings", ready { settings.receive(frame["set"]) }
        if type == "peer" || type == "signal" || type == "ice" {
          if type == "peer" {
            offerPeer(frame)
          } else if type == "signal", let link = peer, frame["link"] as? String == link.id, let data = frame["data"] as? [String: Any] {
            receivePeerSignal(data, on: link)
          } else if type == "ice", awaitingIce, peerOffer != nil {
            awaitingIce = false
            // The service picked a relay for a link that could not connect directly.
            let servers = frame["iceServers"] as? [[String: Any]] ?? []
            if servers.isEmpty { schedulePeerRetry() } else { startPeer(servers) }
          }
          receive(task, current)
          return
        }
        if type == "ping", let at = frame["at"] as? Double, at.isFinite {
          sendRaw(["v": 1, "type": "pong", "at": at])
        }
        if type == "pong", let at = frame["at"] as? Double,
          let start = pings.removeValue(forKey: at)
        {
          let sample = max(0, ProcessInfo.processInfo.systemUptime * 1000 - start)
          samplePing(sample)
          setLinkState(.connected)
          updateConnection()
          onRoundTrip?(sample)
        }
        if type == "unpaired" {
          if let id = computerID { ComputerStore.remove(id) }
          computerID = nil
          endWithIssue(.make("J3", computer: computerName))
          onComputers?(nil)
        }
        if type == "error", Self.purchaseReplies.contains(frame["code"] as? String ?? "") {
          let code = frame["code"] as? String ?? ""
          let reply = ConnectionIssue.server(code, computer: computerName, message: frame["message"] as? String)
          if refusals.insert(code + "\n" + reply.text).inserted { record(reply.fromHost ? reply.text : reply.diagnosticExplanation, code: reply.code) }
        } else if type == "error" {
          let code = frame["code"] as? String ?? ""
          if ["pairing_revoked","unpaired"].contains(code), let id = computerID {
            ComputerStore.remove(id)
            computerID = nil
            // Just scanned its code: join with that code instead, as a new phone.
            if let scanned = scannedFallback {
              scannedFallback = nil
              let name = self.name
              Task { @MainActor [weak self] in try? self?.join(scanned.raw, name: name, method: scanned.method, usePairing: false) }
              return
            }
            onComputers?(tr("That computer no longer remembers this phone. Scan its code again."))
          }
          // The saved seat ran out during a longer break, but the code is still good: join with it once
          // more, as a new player. That hello asks for no seat, so a second refusal ends the attempt.
          if code == "invalid_resume", !ready, askedForSeat {
            SeatStore.write(cacheKey, nil); resume = nil
            record("The saved seat expired. Joining again with the same code.")
            openingMove = movedThisAttempt // Still the same attempt: at most one move to another relay.
            open()
            return
          }
          // Known refusals keep the app's words and next step; only unknown codes use host text.
          let mapped = ConnectionIssue.server(code, computer: computerName, message: frame["message"] as? String)
          if mapped.code == "J1" {
            receiveApproval(frame)
            onFrame?(type,frame)
            receive(task,current)
            return
          }
          // A remembered room can disappear while the computer renews after a relay restart.
          // Retry by the saved computer address, never loop on a scanned, expired room token.
          if !ready, ["room_expired", "computer_offline", "computer_not_found"].contains(code), pairing?.computerAddress != nil {
            receiveFailed(NSError(domain: "ControllerPlus", code: 1), closeCode: 0, current: current)
            showIssue(.make("N5", computer: computerName))
            return
          }
          if mapped.code != "C1" || !ready {
            if mapped.code == "J2", isComputer, let id = computerID { ComputerStore.remove(id); computerID = nil; onComputers?(nil) }
            endWithIssue(mapped)
            onFrame?(type,frame)
            return
          }
          let signature = code + "\n" + mapped.text
          if refusals.insert(signature).inserted {
            if mapped.fromHost { record(mapped.text, code: mapped.code) }
          }
          showIssue(mapped)
        }
        if type == "state", let currentTier = frame["tier"] as? String {
          tier = currentTier
          pacer.pacing = inputOnPeer ? .route(peer?.route, premium: tier == "premium") : tier == "premium" ? .socketPro : .socket
          updateConnection()
        }
        if type == "state" { receiveRoomState(frame) }
        onFrame?(type, frame)
        receive(task, current)
      } catch {
        receiveFailed(error, closeCode: task.closeCode.rawValue, current: current, reason: task.closeReason.flatMap { String(data:$0,encoding:.utf8) } ?? "")
      }
    }
  }
  func receiveDesktopView(_ view: [String: Any]) {
    desktopPeer = desktopPeer || view["desktop"] as? Bool == true || view["kind"] as? String == "desktop"
    let controller = (view["surface"] as? [String: Any])?["id"] as? String ?? view["kind"] as? String ?? ""
    if controller != desktopController { desktopEvents.reset(); desktopController = controller }
    let waiting = (view["kind"] as? String ?? "waiting") == "waiting"
    // Native desktops use a gamepad placeholder before admission. Its shape is
    // not approval; only this phone's explicit approved state can admit it.
    let desktop = view["desktop"] as? Bool == true || view["kind"] as? String == "desktop"
    if (waiting || desktop) && (approvalWaiting || Self.approvalCode(pairingCode) != nil) {
      if let notice = view["notice"], ConnectionIssue.notice(notice)?.code == "J1" { receiveApproval(["notice":notice]) }
      else { receiveApproval([:]) }
    }
    else if !waiting {
      awaitingController = false; approvalWaiting = false; approvalIssue = nil; pairingCode = ""
      if ["N6","N3","G1","J1"].contains(localIssue?.code ?? "") { localIssue = nil }
      refreshIssue()
    }
    let next = ConnectionIssue.notice(view["notice"])
    if hostNotice != next {
      hostNotice = next
      if let next { journal.append(next.code == "J1" ? ConnectionIssue.make("J1").text : next.text, code: next.code, fromHost: true) }
      refreshIssue()
    }
    if let title = view["title"] as? String, computerID == nil { targetName = String(title.prefix(64)) }
    if let ended = view["ended"] as? String, ["removed", "pairing_revoked", "closed"].contains(ended) {
      if ended == "pairing_revoked", let id = computerID {
        ComputerStore.remove(id)
        computerID = nil
        onComputers?(tr("This computer forgot this phone."))
      }
      endWithIssue(.make(ended == "pairing_revoked" ? "J3" : ended == "closed" ? "J4" : "J2", computer: computerName))
      onConnection?(tr("Not connected") + " · —")
      return
    }
    if let ack = view["peerInputAck"] as? [String: Any], ack["epoch"] as? String == peerDrain.epoch,
      let revision = SurfaceModel.integer(ack["revision"]) { acknowledgePeerInput(revision) }
    if let challenge = view["keyChallenge"] as? [String: Any] { receiveKeyChallenge(challenge) }
    directHint = DirectAddress(view["direct"])
    if pairing?.viaRelay == true, computerID != nil,
      let seat = view["playerId"] as? String,
      seat.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil
    {
      directSeatHint = seat
      onPlayer?(seat)
    }
    if let address = directHint ?? rememberedDirectAddress {
      directUpgrade.update(address: address, seat: directSeatHint, now: uptimeMs / 1000)
    }
  }
  static func approvalCode(_ raw: String) -> String? {
    guard raw.range(of:"^[A-Z0-9][A-Z0-9 -]{2,15}$",options:.regularExpression) != nil else { return nil }
    return raw
  }
  func receiveApproval(_ frame: [String: Any]) {
    if frame.isEmpty && approvalIssue != nil { refreshIssue(); return }
    if let raw = frame["pairingCode"] as? String { pairingCode = Self.approvalCode(raw) ?? "" }
    approvalWaiting = true
    neutral()
    if ["N6","N3","G1","J1"].contains(localIssue?.code ?? "") { localIssue = nil }
    let supplied = ConnectionIssue.notice(frame["notice"])
    let advice = supplied.flatMap { $0.code == "J1" ? $0.text : nil } ?? "Waiting to be let in.\nClick Let in next to this phone on the computer."
    let match = Self.approvalCode(pairingCode).map { "Match code \($0)\n" } ?? ""
    // The computer's own words stay as sent; this app's are shown in its language.
    let shownAdvice = supplied.flatMap { $0.code == "J1" ? $0.text : nil } ?? tr("Waiting to be let in.") + "\n" + tr("Click Let in next to this phone on the computer.")
    let shownMatch = Self.approvalCode(pairingCode).map { tr("Match code {0}", $0) + "\n" } ?? ""
    approvalIssue = ConnectionIssue(code:"J1",text:match+advice,action:"",level:"info",shownText:shownMatch+shownAdvice)
    refreshIssue()
  }
  private func endWithIssue(_ issue: ConnectionIssue) {
    SeatStore.write(cacheKey,nil); resume = nil
    failConnection()
    pairing = nil
    showIssue(issue)
  }
  /// Within a route, only an explicit Boolean host field changes presence.
  /// Authenticated direct promotion establishes a new owner separately.
  func receiveRoomState(_ frame: [String: Any]) {
    guard let room = frame["room"] as? [String: Any] else { return }
    if let value = room["host"] as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID(), hostPresent != value.boolValue {
      let wasMissing = hostPresent == false
      hostPresent = value.boolValue
      neutral()
      if wasMissing && hostPresent == true { record(isComputer ? "Computer returned." : "Game returned.") }
      refreshIssue(); onLinkStatus?(linkStatus); onHostPresence?(hostPresent)
    }
    guard let players = room["players"] as? [[String: Any]] else { return }
    if isComputer {
      // The computer's card for this phone names why its input cannot reach the computer (D1:
      // keys not allowed, D6: needs the direct link...). The phone says the same, with its code.
      let problem = players.first(where: { $0["id"] as? String == displayPlayerID })?["inputProblem"]
      let kind = (problem as? [String: Any])?["code"] as? String
      if kind != desktopProblem {
        desktopProblem = kind
        desktopIssue = kind == nil ? nil : ConnectionIssue.desktopProblem(problem, computer: computerName, os: computerOS)
        refreshIssue()
      }
    }
    if let own = players.first(where: { $0["id"] as? String == displayPlayerID }),
      let approved = own["approved"] as? NSNumber, CFGetTypeID(approved) == CFBooleanGetTypeID() {
      if !approved.boolValue { receiveApproval([:]) }
      else if approvalWaiting {
        approvalWaiting = false; approvalIssue = nil; pairingCode = ""
        refreshIssue()
      }
    }
    var next = [String: (name: String, connected: Bool)]()
    for player in players {
      guard let id = player["id"] as? String, id != playerID else { continue }
      next[id] = (PlayerName.clean(player["name"] as? String ?? "Player"),player["connected"] as? Bool != false)
    }
    if let previous = roomPlayers, hostPresent != false {
      var changes = [String](), names = [String]()
      for id in next.keys.sorted() { if let player = next[id], player.connected, previous[id]?.connected != true { changes.append(tr("{0} joined.", player.name)); names.append(player.name) } }
      for id in previous.keys.sorted() { if let player = previous[id], player.connected, next[id]?.connected != true { changes.append(tr("{0} left.", player.name)); names.append(player.name) } }
      if !changes.isEmpty { onNotice?(changes.joined(separator:"\n"), names) }
    }
    roomPlayers = next
  }
  func receiveFailed(_ error: Error, closeCode: Int, current: Int, reason: String = "") {
    guard current == generation, !closed else { return }
    // A relay from before 24 December 2026 sends 4003, the end, to a phone that only fell silent. The seat is still there.
    let closeCode = closeCode == 4003 && reason == "Connection timed out" ? 4010 : closeCode
    if trustDelegate?.identityChanged == true { pinChanged(current: current); return }
    // A paired takeover's relay removal is recoverable if its candidate dies. Explicit
    // owner removal/revocation is handled above and cancels the probe before this callback.
    let handoff = closeCode == 4003 && pairing?.viaRelay == true && computerID != nil && directUpgrade.candidateHelloSent
    if ![4001,4004,4005,1009].contains(closeCode), (closeCode != 4003 || handoff),
      directUpgrade.deferRelayEnd({ [weak self] in
        self?.receiveFailed(error, closeCode: handoff ? 0 : closeCode, current: current, reason:reason)
      }) { return }
    if [1000, 1001, 1012].contains(closeCode) {
      record("The other side closed the connection.")
      // 1012 is a server or computer that restarts, for an update for example: it is back in a moment, and
      // so is the seat. Only a computer that just let this phone in means it as an answer.
      retryConnection(deliberate: closeCode != 1012 || reason == "Let in", approved: reason == "Let in")
      return
    }
    if let terminal = ConnectionIssue.closed(closeCode,reason:reason) {
      if terminal.code == "J2", isComputer, let id = computerID { ComputerStore.remove(id); computerID = nil; onComputers?(nil) }
      endWithIssue(terminal)
      onConnection?(tr("Not connected") + " · —"); return
    }
    let underlying = error as NSError
    record("Socket ended: \(underlying.domain) \(underlying.code), close \(closeCode).")
    let code = underlying.code
    // Only a certificate this phone refused gives the same answer next time. A connection that
    // breaks during the handshake (a weak signal, a server that restarts) also ends as a secure
    // connection error, NSURLErrorSecureConnectionFailed: that one is tried again.
    if trustDelegate?.refused == true || [-1201,-1202,-1203,-1204,-1205,-1206].contains(code) {
      if !ready, relayFallback() != nil { return useRelay(ifStill: current) }
      failConnection()
      showIssue(.make("L5", computer: computerName))
      onConnection?(tr("Pair again") + " · —")
      return
    }
    if !ready, relayFallback() != nil { return useRelay(ifStill: current) }
    retryConnection()
  }
  /// Receive failure and watchdog loss share one exit and retry owner.
  private func retryConnection(deliberate: Bool = false, approved: Bool = false) {
    if ready { onReconnect?() }
    leaveConnection(.retrying)
    retry += 1
    let failure = deliberate ? ConnectionIssue(code: "N6", text: approved ? "The computer let this phone in. Saving the pairing." : "The computer or game closed the connection. Reconnecting.", action: "", level: "info",
      shownText: approved ? tr("The computer let this phone in. Saving the pairing.") : tr("The computer or game closed the connection. Reconnecting.")) : connectionFailure()
    showIssue(failure)
    record("Connection ended after \(Int(max(0, uptimeMs - beganOpen))) ms · attempt \(retry)", code: failure.code)
    onConnection?(Self.attemptLine(reconnecting: true, attempt: retry + 1, step: connectionStep))
    // Quick at first, so a relay update is a short pause, then slower. Half of the wait is random:
    // every phone comes back, but not in the same instant.
    let delay = min(5.0, 0.4 * pow(1.5, Double(min(10, retry - 1)))) * .random(in: 0.5...1)
    let retryGeneration = generation
    retryTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(delay))
      guard let self, !Task.isCancelled, !self.closed, !self.suspended, retryGeneration == self.generation else { return }
      self.reconnect()
    }
  }
  /// controller.plus did not help the last time either. The computer may be back on this Wi-Fi,
  /// where no internet is needed: its own address gets the usual 2.5 s, then controller.plus again.
  private func reconnect() {
    if retry > 1, network == "wifi" || network == "ethernet", pairing?.viaRelay == true,
      let id = computerID, let computer = ComputerStore.all().first(where: { $0.id == id }),
      let secret = ComputerStore.secret(for: id), let direct = try? Pairing(remembered: computer, secret: secret)
    {
      pairing = direct
      resume = SeatStore.read(cacheKey)
      record("Trying the computer on this Wi-Fi before controller.plus.")
    }
    open()
  }

  private func connectionFailure() -> ConnectionIssue {
    let direct = pairing?.viaRelay != true && (pairing?.fingerprint != nil || pairing?.endpoint.host.flatMap(DiagnosticPrivacy.localAddress) != nil)
    let code = !networkAvailable ? "N1" : localDenied ? "L1" : hasJoined ? "N3" : direct && retry > 1 ? "L2"
      : retry > 1 && pairing?.computerAddress != nil ? "N5" : "N2"
    return .make(code, computer: computerName, attempt: retry + 1, step: connectionStep, server: serverLabel)
  }

  /// Prefer the earned pairing to the QR room so the phone keeps its desktop seat.
  private func relayFallback() -> Pairing? {
    guard let p = pairing, !p.viaRelay else { return nil }
    if let id = computerID, let computer = ComputerStore.all().first(where: { $0.id == id }),
      let secret = ComputerStore.secret(for: id), let remembered = try? Pairing(remembered: computer, secret: secret),
      let fallback = remembered.relayFallback()
    { return fallback }
    return p.relayFallback()
  }
  /// The computer's local address did not answer: go through the hosted relay instead (the QR's
  /// relay room, or a remembered computer by its address).
  private func useRelay(ifStill current: Int) {
    guard current == generation, !ready, !closed, let fallback = relayFallback() else { return }
    fallbackTimer?.invalidate()
    socket?.cancel(with: .goingAway, reason: nil)
    pairing = fallback
    // A seat kept at the computer's own address means nothing on the relay.
    if fallback.computerAddress == nil { resume = SeatStore.read(cacheKey) }
    showIssue(.make(localDenied ? "L1" : network == "cellular" ? "L4" : "L2", computer: computerName))
    record("Direct connection did not answer; trying controller.plus.", code: localDenied ? "L1" : "L2")
    open()
  }
  /// A QR code, join link or remembered computer named a relay this app does not trust yet: look
  /// at the directory once more (rule 2). If it lists the relay now, that route opens as usual.
  private func checkRelay(_ origin: String?) {
    guard let origin else { return }
    let directory = RelayDirectory.shared
    Task { @MainActor [weak self] in
      guard await directory.checkAgain(origin) else { return }
      self?.relayNowTrusted()
    }
  }
  /// The relay route became available while the direct attempt is still under way: give the
  /// direct address the same 2.5 s it gets when the relay is known from the start.
  private func relayNowTrusted() {
    guard connectionState == .connecting, pairing?.viaRelay == false, fallbackTimer?.isValid != true, relayFallback() != nil
    else { return }
    let current = generation, waited = (uptimeMs - beganOpen) / 1000
    fallbackTimer = Timer.scheduledTimer(withTimeInterval: max(0.05, 2.5 - waited), repeats: false) { [weak self] _ in
      Task { @MainActor in self?.useRelay(ifStill: current) }
    }
  }
  /// Rule 4: a relay answered the hello with the relay that has this room or computer. Follow it
  /// once per connection attempt and only to a trusted relay (after one fresh look at the
  /// directory when needed); otherwise fail as an unknown room or an offline computer always has.
  /// True when this socket is done with.
  private func relayMoved(_ frame: [String: Any], current: Int) -> Bool {
    guard current == generation, !closed, !ready, let p = pairing, p.followsRelayMoves else { return false }
    guard !movedThisAttempt, let target = (frame["origin"] as? String).flatMap(RelayDirectory.origin),
      let moved = p.moved(to: target), moved.endpoint != p.endpoint
    else {
      refuseMove(current: current)
      return true
    }
    if Pairing.trustedRelay(target) {
      followMove(to: moved)
      return true
    }
    // Not trusted yet: let go of this relay, ask controller.plus for its directory, then decide.
    leaveConnection(.connecting)
    let waiting = generation
    let directory = RelayDirectory.shared
    Task { @MainActor [weak self] in
      let trusted = await directory.checkAgain(target)
      guard let self, self.generation == waiting, !self.closed, !self.suspended else { return }
      if trusted { self.followMove(to: moved) } else { self.refuseMove(current: waiting) }
    }
    return true
  }
  private func followMove(to moved: Pairing) {
    // A remembered computer lives on that relay now: go there first next time.
    if let id = computerID, let address = moved.computerAddress { ComputerStore.touch(id, relay: (moved.origin, address)) }
    pairing = moved
    // A seat kept on the old relay means nothing on the new one.
    if moved.computerAddress == nil { resume = SeatStore.read(cacheKey) }
    openingMove = true
    open()
  }
  /// The failure a phone showed before relays could move it: an offline computer or an unknown room.
  private func refuseMove(current: Int) {
    if pairing?.computerAddress != nil {
      receiveFailed(NSError(domain: "ControllerPlus", code: 1), closeCode: 0, current: current)
      showIssue(.make("N5", computer: computerName))
    } else {
      receiveFailed(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost), closeCode: 4003, current: current, reason: "Unknown session")
    }
  }
  func startDirectUpgrade() {
    guard localIssue?.code != "L3", pairing?.viaRelay == true, let id = computerID,
      let c = ComputerStore.all().first(where: { $0.id == id }),
      let secret = ComputerStore.secret(for: id), !secret.isEmpty,
      (try? Pairing(remembered: c, secret: secret)) != nil,
      let address = directHint ?? DirectAddress(host: c.host, port: c.port)
    else { return }
    rememberedDirectAddress = DirectAddress(host: c.host, port: c.port)
    // Network notifications and repeated views update the existing owner. They
    // cannot replace a pending candidate or erase its hello/relay-close evidence.
    if directUpgrade.address != nil {
      directUpgrade.update(address: address, seat: directSeatHint, now: uptimeMs / 1000)
      return
    }
    directUpgrade.start(address: address, seat: directSeatHint, now: uptimeMs / 1000)
  }
  private func stopDirectUpgrade() {
    directUpgrade.stop()
    upgradeSocket?.cancel(with: .goingAway, reason: nil)
    upgradeSocket = nil
    upgradeTransport?.invalidateAndCancel()
    upgradeTransport = nil
    closeRetiringRelay(reset: true)
  }
  private func pauseDirectUpgrade() {
    directUpgrade.pause()
    upgradeSocket?.cancel(with: .goingAway, reason: nil)
    upgradeSocket = nil
    upgradeTransport?.invalidateAndCancel()
    upgradeTransport = nil
    closeRetiringRelay(reset: true)
  }
  func closeRetiringRelay(reset: Bool = false) {
    guard reset || retiringFence != nil || retiringPeer != nil || retiringSocket != nil else { return }
    retiringFence = nil
    retiringPeer?.close(notify: false)
    retiringPeer = nil
    peerDrain.reset()
    retiringSocket?.cancel(with: .normalClosure, reason: nil)
    retiringSocket = nil
    retiringTransport?.invalidateAndCancel()
    retiringTransport = nil
  }
  func failedDirectUpgrade(_ attempt: DirectUpgrade.Attempt) {
    guard directUpgrade.attempt == attempt else { return }
    record("Direct upgrade failed after \(Int(max(0, uptimeMs/1000-attempt.deadline+3)*1000)) ms; keeping the current connection.", code: localDenied ? "L1" : "L2")
    if localIssue == nil { showIssue(.make(localDenied ? "L1" : "L2", computer: computerName)) }
    let previous = upgradeSocket, transport = upgradeTransport
    upgradeSocket = nil
    upgradeTransport = nil
    directUpgrade.failed(attempt, now: uptimeMs / 1000)
    previous?.cancel(with: .goingAway, reason: nil)
    transport?.invalidateAndCancel()
  }
  func candidateClosed(_ attempt: DirectUpgrade.Attempt, code: Int, reason: String = "") {
    guard directUpgrade.attempt == attempt else { return }
    if [4001, 4003, 4004, 4005, 1009].contains(code) {
      // Removal on the pinned candidate itself is authoritative, including on an
      // older desktop. Discard the deferred relay close before handling it.
      stopDirectUpgrade()
      receiveFailed(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost), closeCode: code, current: generation, reason: reason)
    } else { failedDirectUpgrade(attempt) }
  }
  func pollDirectUpgrade() {
    guard pairing?.viaRelay == true, !suspended else { return }
    let now = uptimeMs / 1000
    if let attempt = directUpgrade.attempt, now >= attempt.deadline { failedDirectUpgrade(attempt) }
    guard ready, !closed, let attempt = directUpgrade.due(now: now) else { return }
    guard let id = computerID, var computer = ComputerStore.all().first(where: { $0.id == id }),
      let secret = ComputerStore.secret(for: id)
    else { stopDirectUpgrade(); return }
    computer.host = attempt.address.host
    computer.port = attempt.address.port
    guard let direct = try? Pairing(remembered: computer, secret: secret) else { failedDirectUpgrade(attempt); return }
    guard let data = try? JSONSerialization.data(withJSONObject: hello(for: direct, resuming: false)),
      let text = String(data: data, encoding: .utf8), let evidence = directUpgrade.preparingHello(attempt)
    else { failedDirectUpgrade(attempt); return }
    let submitHello: @Sendable (SessionSocket) -> Void = { candidate in
      // This runs only after TLS pinning and WebSocket open. No later actor hop
      // can let the relay's takeover close overtake submission evidence.
      evidence.submit()
      candidate.send(.string(text)) { _ in }
    }
    record("Trying a direct upgrade" + (DiagnosticPrivacy.localAddress(attempt.address.host).map { " at " + $0 } ?? ""))
    probeLocal(direct)
    let current = generation
    let trust = PinnedConnection(fingerprint: direct.fingerprint, keyPin: direct.keyPin,
      opened: { submitHello($0) }, mismatch: { [weak self] in
        Task { @MainActor in
          guard let self, self.directUpgrade.attempt == attempt else { return }
          self.pinChanged(current: current, upgrading: true)
        }
      })
    upgradeTrust = trust
    let transport = URLSession(configuration: .ephemeral, delegate: trust, delegateQueue: nil)
    let request = URLRequest(url: direct.endpoint, timeoutInterval: 3)
    let task = candidateFactory?(transport, request, submitHello) ?? transport.webSocketTask(with: request)
    task.maximumMessageSize = 262144
    upgradeTransport = transport
    upgradeSocket = task
    task.resume()
    Task { [weak self] in
      do {
        while true {
          let message = try await task.receive()
          guard let self, current == self.generation, self.directUpgrade.attempt == attempt else { return }
          let data: Data
          switch message {
          case .string(let text): data = Data(text.utf8)
          case .data(let bytes): data = bytes
          @unknown default: continue
          }
          guard data.count < 262144 else { self.failedDirectUpgrade(attempt); return }
          guard let frame = try JSONSerialization.jsonObject(with: data) as? [String: Any], frame["v"] as? Int == 1
          else { continue }
          // A studio broadcast may reach this socket before its hello is admitted.
          // Only the authenticated welcome can promote it; keep waiting within the deadline.
          switch DirectUpgrade.response(frame) {
          case .waiting: continue
          case .rejected:
            if frame["code"] as? String == "pairing_revoked" {
              self.receiveDesktopView(["ended": "pairing_revoked"])
            } else { self.failedDirectUpgrade(attempt) }
            return
          case .welcome: break
          }
          self.pacer.update(self.controls); self.pacer.flush()
          guard frame["peerDrain"] as? Bool != true || !self.peerDrain.negotiated || self.peerDrain.safe
          else { self.failedDirectUpgrade(attempt); return }
          guard let seat = frame["playerId"] as? String,
            self.directUpgrade.accept(attempt, seat: seat)
          else { self.failedDirectUpgrade(attempt); return }
          self.promoteDirect(task, transport: transport, pairing: direct, computer: computer, welcome: frame)
          return
        }
      } catch {
        guard let self, current == self.generation, self.directUpgrade.attempt == attempt else { return }
        if trust.identityChanged { self.pinChanged(current: current, upgrading: true) }
        else { self.candidateClosed(attempt, code: task.closeCode.rawValue, reason: task.closeReason.flatMap { String(data: $0, encoding: .utf8) } ?? "") }
      }
    }
  }
  func promoteDirect(_ task: SessionCandidate, transport: URLSession, pairing direct: Pairing,
    computer: RememberedComputer, welcome frame: [String: Any]) {
    pacer.update(controls)
    let oldSocket = socket, oldTransport = transportSession, oldPeer = peer
    let strong = frame["peerDrain"] as? Bool == true && peerDrain.negotiated
    if let marker = frame["handoffDrain"] as? String, !marker.isEmpty, let oldSocket {
      var payload: [String: Any] = ["token": marker, "seq": lastRelaySequence]
      if strong {
        payload.merge(peerDrain.payload) { _, new in new }
        if let last = peerDrain.last {
          oldPeer?.sendReliable(last) // Analog only on a negotiated receiver.
          sendSocketInput(last, isRepeat: false)
          payload["seq"] = lastRelaySequence
        }
        let fence: [String: Any] = ["v": 1, "type": "event", "event": "handoff-end", "payload": payload]
        let sent = peerDrain.activated && ((try? JSONSerialization.data(withJSONObject: fence)).map { oldPeer?.sendReliable($0) == true } ?? false)
        if sent { payload = ["token": marker, "seq": lastRelaySequence, "peer": true] }
        else {
          for batch in peerDrain.socketPayloads {
            sendRaw(["v": 1, "type": "event", "event": "peer-buttons", "payload": batch], over: oldSocket)
          }
          payload["buttons"] = []; payload["transfer"] = true
        }
        retiringFence = RetiringFence(token: marker, epoch: peerDrain.epoch, revision: peerDrain.revision,
          sequence: lastRelaySequence, retryAt: uptimeMs + 250, transferred: !sent)
      }
      sendRaw(["v": 1, "type": "event", "event": "handoff-end", "payload": payload], over: oldSocket)
    }
    // Invalidate old callbacks before the relay is closed. Never toggle ready or reset the UI.
    generation += 1
    socket = task
    transportSession = transport
    trustDelegate = upgradeTrust
    pairing = direct
    playerID = frame["playerId"] as? String ?? playerID
    directSeatHint = playerID
    onPlayer?(playerID)
    upgradeSocket = nil
    upgradeTransport = nil
    clearPeerOffer()
    let previousPeer = peer
    peer = nil
    inputOnPeer = false
    if strong, frame["handoffDrain"] is String { retiringPeer = previousPeer }
    else { previousPeer?.close(notify: false) }
    if !strong { peerDrain.reset() }
    peerPings.removeAll()
    pings.removeAll()
    roundTrip = nil
    slowReplies = 0
    lastPing = 0
    lastHeard = uptimeMs
    resume = frame["resume"] as? String
    SeatStore.write(cacheKey, resume)
    route = "local"
    tier = frame["tier"] as? String ?? "local"
    pairingCode = frame["pairingCode"] as? String ?? pairingCode
    wire = frame["wire"] as? Int == 1
    features = Set(frame["features"] as? [String] ?? []).intersection(Self.supportedFeatures)
    pacer.timing = features.contains("input-time")
    pacer.pacing = tier == "premium" ? .socketPro : .socket
    statusFrames = frame["status"] as? Int == 1
    // Discard queued relay copies and send the *current* controls, including a release that
    // happened during the TLS handshake. Candidate sockets never carry input before welcome.
    pacer.replay(controls)
    desktopEvents.reset(); desktopEvents.interval = (frame["eventRate"] as? Int ?? 20) > 20 ? 0 : 70
    reportMotion(motionState, force: true)
    if statusFrames, network != "unknown" { sendRaw(["v": 1, "type": "status", "network": network]) }
    ComputerStore.save(computer, secret: nil)
    remember(frame)
    welcomeSettings(frame["settings"])
    scannedFallback = nil
    localDenied = false
    // The pinned, authenticated same-seat welcome is the route boundary. The
    // native owner does not send room.host; relay state and probe traffic cannot
    // establish this presence. Old callbacks were invalidated above.
    hostPresent = true
    localIssue = nil; refreshIssue()
    record("Moved to the direct connection; kept the current controls and player number.")
    setLinkState(.connected)
    onHostPresence?(hostPresent)
    updateConnection()
    receive(task, generation)
    if frame["handoff"] as? Bool == true {
      // The desktop fences the relay on our first direct state and acknowledges it.
      // Closing it here could race that state and inject the relay's disconnect neutral.
      retiringSocket = oldSocket
      retiringTransport = oldTransport
    } else {
      oldSocket?.cancel(with: .normalClosure, reason: nil)
      oldTransport?.invalidateAndCancel()
    }
  }
  // A successful peer send only queues the fence. Until the desktop confirms
  // handoff, the socket can still carry the same contiguous button boundary.
  func retryRetiringFence(at time: Double? = nil, failed: Bool? = nil) {
    guard acceptsInput else { return }
    guard var fence = retiringFence, let old = retiringSocket else { return }
    let t = time ?? uptimeMs, interrupted = failed ?? (retiringPeer?.isOpen == false)
    guard t >= fence.retryAt || (interrupted && !fence.transferred) else { return }
    fence.retryAt = t + 250; fence.transferred = true
    retiringFence = fence
    for batch in peerDrain.socketPayloads {
      sendRaw(["v": 1, "type": "event", "event": "peer-buttons", "payload": batch], over: old)
    }
    sendRaw(["v": 1, "type": "event", "event": "handoff-end", "payload": [
      "token": fence.token, "seq": fence.sequence, "epoch": fence.epoch, "revision": fence.revision,
      "buttons": [], "transfer": true]], over: old)
  }
  private static func nonce() -> String {
    var bytes = [UInt8](repeating: 0, count: 16)
    _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
    return Self.base64url(Data(bytes))
  }
  static func base64url(_ d: Data) -> String {
    d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }
  /// One side's proof in a computer join: HMAC-SHA-256 keyed by SHA-256 of the pairing key's text
  /// (the desktop app's computerProof).
  static func computerProof(secret: String, role: String, computer: String, pairing: String, phoneNonce: String, computerNonce: String) -> Data {
    let key = SymmetricKey(data: Data(SHA256.hash(data: Data(secret.utf8))))
    let message = ["controller.plus computer join v1", role, computer, pairing, phoneNonce, computerNonce].joined(separator: "\n")
    return Data(HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key))
  }
  static func keyProof(secret: String, computer: String, pairing: String, phoneNonce: String, computerNonce: String, keyPin: String) -> Data {
    let key = SymmetricKey(data: Data(SHA256.hash(data: Data(secret.utf8))))
    let message = ["controller.plus key pin v1", computer, pairing, phoneNonce, computerNonce, keyPin].joined(separator: "\n")
    return Data(HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key))
  }
  private static func sameProof(_ text: String, _ expected: Data) -> Bool {
    guard let given = Data(base64Encoded: text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/") + String(repeating: "=", count: (4 - text.count % 4) % 4)), given.count == expected.count else { return false }
    return zip(given, expected).reduce(0, { $0 | ($1.0 ^ $1.1) }) == 0
  }
  private func learnKeyPin(_ pin: String, id: String) {
    guard Pairing.validKeyPin(pin), var c = ComputerStore.all().first(where: { $0.id == id }) else { return }
    c.keyPin = pin
    ComputerStore.save(c, secret: nil)
  }
  private func receiveKeyChallenge(_ challenge: [String: Any]) {
    guard !closed, let p = pairing, p.viaRelay, let address = p.computerAddress, let credential = p.credential,
      let nonce = keyChallengeNonce, challenge["nonce"] as? String == nonce,
      let pin = challenge["keyPin"] as? String, Pairing.validKeyPin(pin), let proof = challenge["keyProof"] as? String,
      Self.sameProof(proof, Self.keyProof(secret: credential.secret, computer: address, pairing: credential.id, phoneNonce: phoneNonce, computerNonce: nonce, keyPin: pin))
    else { return }
    learnKeyPin(pin, id: credential.id)
    keyChallengeNonce = nil
  }
  func answerChallenge(_ frame: [String: Any]) {
    guard let p = pairing, let address = p.computerAddress, let credential = p.credential,
      let nonce = frame["nonce"] as? String, nonce.range(of: "^[A-Za-z0-9_-]{22,64}$", options: .regularExpression) != nil,
      let proof = frame["proof"] as? String
    else { return }
    let expected = Self.computerProof(secret: credential.secret, role: "computer", computer: address, pairing: credential.id, phoneNonce: phoneNonce, computerNonce: nonce)
    // Constant-time: compare the MACs, not strings.
    guard let given = Data(base64Encoded: proof.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/") + String(repeating: "=", count: (4 - proof.count % 4) % 4)),
      given.count == expected.count, zip(given, expected).reduce(0, { $0 | ($1.0 ^ $1.1) }) == 0
    else {
      failConnection()
      showIssue(.make("L5", computer: computerName))
      return
    }
    keyChallengeNonce = nonce
    if frame["keyPin"] != nil || frame["keyProof"] != nil {
      guard let pin = frame["keyPin"] as? String, Pairing.validKeyPin(pin), let proof = frame["keyProof"] as? String,
        Self.sameProof(proof, Self.keyProof(secret: credential.secret, computer: address, pairing: credential.id, phoneNonce: phoneNonce, computerNonce: nonce, keyPin: pin))
      else { failConnection(); showIssue(.make("L5", computer: computerName)); return }
      learnKeyPin(pin, id: credential.id)
      keyChallengeNonce = nil
    }
    let mine = Self.computerProof(secret: credential.secret, role: "phone", computer: address, pairing: credential.id, phoneNonce: phoneNonce, computerNonce: nonce)
    sendRaw(["v": 1, "type": "answer", "proof": Self.base64url(mine)])
  }
  /// Saves the computer after a welcome: a new pairing key, or a fresh "last played".
  func remember(_ frame: [String: Any]) {
    let computer = frame["computer"] as? [String: Any]
    // A computer that can be reached from anywhere says where (its relay address).
    var relay: (origin: String, id: String)?, untrusted: (origin: String, id: String)?
    if let r = computer?["relay"] as? [String: Any], let o = (r["origin"] as? String).flatMap(RelayDirectory.origin), let id = r["id"] as? String,
      id.range(of: "^[A-Za-z0-9_-]{22}$", options: .regularExpression) != nil
    {
      if Pairing.trustedRelay(o) { relay = (o, id) } else { untrusted = (o, id) }
    }
    // A relay the directory does not list yet is kept once one fresh look at it does (rule 2).
    defer {
      if let untrusted, let id = computerID {
        let directory = RelayDirectory.shared
        Task { @MainActor in
          if await directory.checkAgain(untrusted.origin) { ComputerStore.touch(id, relay: untrusted) }
        }
      }
    }
    if let p = pairing, p.viaRelay, let id = computerID {
      ComputerStore.touch(id, relay: relay)
      onComputers?(nil)
      return
    }
    guard let p = pairing, let fingerprint = p.fingerprint, let host = p.endpoint.host else { return }
    let learnedPin = trustDelegate?.authenticatedKeyPin ?? (frame["keyPin"] as? String).flatMap { Pairing.validKeyPin($0) ? $0 : nil } ?? p.keyPin
    // Automatic reconnects reuse this pairing before a remembered computer is reopened.
    pairing?.keyPin = learnedPin
    let name = String((computer?["name"] as? String ?? "Computer").prefix(48))
    let os = String((computer?["os"] as? String ?? "").prefix(24))
    if let issued = frame["pairing"] as? [String: Any], let id = issued["id"] as? String, let secret = issued["secret"] as? String,
      id.range(of: "^[A-Za-z0-9_-]{8,64}$", options: .regularExpression) != nil, (20...128).contains(secret.count)
    {
      let saved = RememberedComputer(id: id, name: name, os: os, host: host, port: p.endpoint.port ?? 443, path: p.endpoint.path,
        fingerprint: fingerprint, origin: p.origin, lastUsed: Date(), relayOrigin: relay?.origin, relayID: relay?.id, keyPin: learnedPin, settingsConsent: false)
      let previousCache = cacheKey
      ComputerStore.save(saved, secret: secret)
      computerID = id
      pairing = try? Pairing(remembered: saved, secret: secret)
      if previousCache != cacheKey { SeatStore.write(previousCache, nil) }
      SeatStore.write(cacheKey, resume)
      onComputers?(nil)
    } else if let id = computerID {
      if var saved = ComputerStore.all().first(where: { $0.id == id }) {
        if computer?["name"] is String { saved.name = name }
        if computer?["os"] is String { saved.os = os }
        saved.host = host; saved.port = p.endpoint.port ?? saved.port; saved.path = p.endpoint.path
        if let learnedPin { saved.keyPin = learnedPin }
        ComputerStore.save(saved, secret: nil)
      }
      ComputerStore.touch(id, relay: relay)
      onComputers?(nil)
    }
  }
  /// Models can disable the real timer and drive this tick on their own clock.
  func tick() {
    sendInput()
    guard !closed, !suspended else { return }
    if !ready {
      guard connectionState == .connecting else { return }
      if uptimeMs - beganOpen > 12000, issue?.code != "J1" {
        receiveFailed(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut), closeCode: 0, current: generation)
      }
      return
    }
    desktopEvents.flush(now: uptimeMs) { self.sendRaw($0) }
    pollDirectUpgrade()
    guard ready, !closed else { return }
    let now = uptimeMs
    let quiet = max(6500, pacer.pacing.ping * 3200)
    if inputOnPeer, now - lastPeerHeard > quiet {
      // The direct link went silent: carry on over the game's or computer's connection.
      failedPeer("Link went quiet.")
      lastHeard = now
      return
    }
    if lastHeard > 0, now - lastHeard > quiet { return connectionLost() }
    pollPeer(now)
    if now - lastPing > pacer.pacing.ping * 1000 {
      lastPing = now
      if inputOnPeer, let peer, peer.isOpen {
        peerPings = peerPings.filter { now - $0.value < 6000 }
        if peerPings.count >= 3 { setLinkState(.slow); showIssue(.make("N4", ping: roundTrip.map { Int($0) })) }
        nextPeerPing &+= 1
        peerPings[nextPeerPing] = now
        peer.sendInput(Wire.encodePing(id: nextPeerPing, roundTrip: roundTrip))
        return
      }
      pings = pings.filter { now - $0.value < 6000 }
      if pings.count >= 3 { setLinkState(.slow); showIssue(.make("N4", ping: roundTrip.map { Int($0) })) }
      let nonce = Double(UInt64.random(in: 0..<(1 << 52)))
      pings[nonce] = now
      sendRaw(["v": 1, "type": "ping", "at": nonce])
    }
  }
  /// Nothing heard for several ping intervals: the computer slept, the game quit or the network
  /// dropped without closing the socket. Say so and reconnect, instead of looking connected.
  func connectionLost() {
    guard ready, !closed else { return }
    let current = generation
    if directUpgrade.deferRelayEnd({ [weak self] in
      guard let self, self.generation == current else { return }
      self.connectionLost()
    }) { return }
    retryConnection()
  }
  private func clearPeerOffer() {
    peerOffer = nil
    peerFailures = 0
    awaitingIce = false
    peerRetryAt = .infinity
    peerDeadline = .infinity
    lastPeerStart = -.infinity
  }

  private func offerPeer(_ frame: [String: Any]) {
    if frame["retry"] as? Bool == true { retryDirect(); return }
    clearPeerOffer()
    if frame["available"] as? Bool == false { stopPeer(notify: false); return }
    let offer = frame["ice"] as? [[String: Any]] ?? []
    peerOffer = offer
    startPeer(offer)
  }

  // Keep the seat and input on the current socket. Never replace a working peer
  // or interrupt the pinned desktop connection while testing a new path.
  var canRetryDirect: Bool {
    ready && !closed && !suspended && route == "relay" && (!inputOnPeer || peer?.route == "turn") &&
      (directUpgrade.address != nil || peerOffer != nil && !inputOnPeer)
  }

  func retryDirect() {
    guard canRetryDirect else { return }
    directUpgrade.networkChanged(now: uptimeMs / 1000)
    expeditePeer()
  }

  private func expeditePeer() {
    if peerOffer != nil, !inputOnPeer, peer == nil, !awaitingIce {
      peerRetryAt = max(uptimeMs, lastPeerStart + 2000)
    }
  }

  private func schedulePeerRetry() {
    awaitingIce = false
    peerDeadline = .infinity
    guard peerOffer != nil, ready, route == "relay" else { return }
    peerRetryAt = uptimeMs + [2000.0, 6000, 15000, 30000][peerFailures]
    peerFailures = min(3, peerFailures + 1)
  }

  private func failedPeer(_ reason: String, ask: Bool = false) {
    record("Peer: " + reason)
    stopPeer(notify: true)
    if ask, !relayAsked, route == "relay", peerOffer != nil {
      relayAsked = true
      awaitingIce = true
      peerDeadline = uptimeMs + 5000
      sendRaw(["v": 1, "type": "ice"])
    } else { schedulePeerRetry() }
  }

  private func pollPeer(_ now: Double) {
    guard let offer = peerOffer, !inputOnPeer, !suspended, networkAvailable, route == "relay" else { return }
    if now >= peerDeadline {
      if awaitingIce { schedulePeerRetry() } else { failedPeer("Handshake timed out.", ask: true) }
    }
    if now >= peerRetryAt, peer == nil, !awaitingIce, directUpgrade.attempt == nil { startPeer(offer) }
  }

  private func startPeer(_ ice: [[String: Any]]) {
    guard ready, !closed, !suspended else { return }
    stopPeer(notify: false)
    lastPeerStart = uptimeMs
    peerRetryAt = .infinity
    peerDeadline = lastPeerStart + 10000
    record(peerFailures == 0 ? "Peer: trying a connection." : "Peer: retrying a direct connection.")
    let link = peerFactory(ice)
    peer = link
    link.onSignal = { [weak self, weak link] data in
      guard let self, let link, link === self.peer || data["bye"] != nil else { return }
      var offered = data
      if data["description"] != nil {
        offered["extensions"] = ["peer-drain"]; offered["peerDrain"] = ["epoch": self.peerDrain.epoch]
      }
      self.sendRaw(["v": 1, "type": "signal", "link": link.id, "data": offered])
    }
    link.onInput = { [weak self, weak link] bytes in
      guard let self, let link, link === self.peer else { return }
      self.lastPeerHeard = self.uptimeMs
      self.lastHeard = self.lastPeerHeard
      if let id = Wire.id(bytes, kind: Wire.pong), let start = self.peerPings.removeValue(forKey: id) {
        let sample = max(0, ProcessInfo.processInfo.systemUptime * 1000 - start)
        self.samplePing(sample)
        self.setLinkState(.connected)
        self.updateConnection()
        self.onRoundTrip?(sample)
      } else if let id = Wire.id(bytes, kind: Wire.ping) {
        link.sendInput(Wire.encodePong(id: id))
      }
    }
    link.onControl = { [weak self, weak link] frame in
      guard let self, let link else { return }
      if link === self.retiringPeer {
        if frame["type"] as? String == "peer-input-ack", frame["epoch"] as? String == self.peerDrain.epoch,
          let revision = SurfaceModel.integer(frame["revision"]) { self.peerDrain.acknowledge(revision) }
        return
      }
      guard link === self.peer else { return }
      if frame["type"] as? String == "peer-input-ack", frame["epoch"] as? String == self.peerDrain.epoch,
        let revision = SurfaceModel.integer(frame["revision"]) { self.acknowledgePeerInput(revision) }
      if frame["type"] as? String == "feedback" { self.onFrame?("feedback", frame) }
    }
    link.onState = { [weak self, weak link] state in
      guard let self, let link else { return }
      if link === self.retiringPeer {
        if state == .interrupted || state == .failed || state == .closed { self.retryRetiringFence(failed: true) }
        return
      }
      guard link === self.peer else { return }
      switch state {
      case .open: self.usePeer(true)
      case .interrupted, .connecting:
        self.usePeer(false)
        if !self.peerDeadline.isFinite { self.peerDeadline = self.uptimeMs + 3000 }
      case .failed:
        self.failedPeer(self.answeredPeerID == link.id ? "No working path after answer." : "No answer from game.", ask: true)
      case .closed: self.failedPeer("Link closed.")
      }
    }
    if link.state == .failed { failedPeer("Transport unavailable."); return }
    link.start()
  }
  private func stopPeer(notify: Bool) {
    let link = peer
    peer = nil
    answeredPeerID = nil
    link?.close(notify: notify && ready)
    if !ready || closed || suspended { peerDrain.reset() }
    usePeer(false)
  }
  func receivePeerSignal(_ data: [String: Any], on link: SessionPeer) {
    guard link === peer, PeerSignal.valid(data) else { return }
    if let description = data["description"] as? [String: Any] {
      guard description["type"] as? String == "answer" else { return }
      let numbered = PeerSignal.numbered(data)
      if numbered, (data["peerDrain"] as? [String: Any])?["epoch"] as? String != peerDrain.epoch { return }
      if answeredPeerID == link.id, numbered != answeredPeerNumbered { return }
      // Peer replacement keeps this socket's contract. Only a new socket
      // incarnation may reset its numbered history and negotiate a downgrade.
      if peerDrain.negotiated, !numbered { return }
      if answeredPeerID != link.id { record("Peer: game answered.") }
      answeredPeerID = link.id; answeredPeerNumbered = numbered
      peerDrain.negotiated = numbered
      if peerDrain.negotiated, !peerDrain.activated {
        sendRaw(["v": 1, "type": "event", "event": "peer-buttons", "payload": [
          "epoch": peerDrain.epoch, "revision": 0, "buttons": [], "begin": true]])
      }
    }
    link.receive(data)
  }
  private func acknowledgePeerInput(_ revision: Int) {
    let wasActive = peerDrain.activated
    peerDrain.acknowledge(revision)
    if !wasActive, peerDrain.activated { usePeer(true) }
  }
  func usePeer(_ on: Bool, replay: Bool = true) {
    let wanted = on && peer?.isOpen == true && (!peerDrain.negotiated || peerDrain.activated)
    guard inputOnPeer != wanted else { return }
    if wanted {
      peerDeadline = .infinity
      peerFailures = 0
      record(peer?.route == "turn" ? "Peer: connected through TURN." : "Peer: direct connection active.")
    } else if peer != nil { peerDeadline = uptimeMs + 3000 }
    inputOnPeer = wanted
    lastPeerHeard = uptimeMs
    lastHeard = max(lastHeard, lastPeerHeard)
    peerPings.removeAll()
    pings.removeAll()
    roundTrip = nil
    slowReplies = 0
    if ready { setLinkState(.connected) }
    lastPing = 0
    pacer.pacing = wanted ? .route(peer?.route, premium: tier == "premium") : tier == "premium" ? .socketPro : .socket
    updateConnection()
    if ready && replay {
      pacer.update(controls)
      pacer.flush()
    }
  }
  func sendBytes(_ bytes: Data, isRepeat: Bool, edge: Bool) {
    guard acceptsInput else { return }
    if peerDrain.negotiated, pairing?.viaRelay == true {
      let change = peerDrain.sent(bytes, edge: edge)
      if !peerDrain.transferable { usePeer(false, replay: false) }
      if inputOnPeer, let peer, peer.isOpen {
        if change != nil {
          let payload = peerDrain.payload
          let event: [String: Any] = ["v": 1, "type": "event", "event": "peer-buttons", "payload": payload]
          let sent = (try? JSONSerialization.data(withJSONObject: event)).map { peer.sendReliable($0) } == true
          if !sent { usePeer(false, replay: false) }
        }
        if inputOnPeer, peer.sendInput(bytes) { return }
      }
      // The same identities cross the socket before newer input. A late peer copy
      // can only acknowledge an existing revision, never press a button twice.
      if peerDrain.transferable {
        for batch in peerDrain.socketPayloads {
          sendRaw(["v": 1, "type": "event", "event": "peer-buttons", "payload": batch])
        }
      } else {
        // Before storage would omit a transition, establish the socket prefix.
        // Subsequent changes follow it on that same ordered route until its receipt.
        for batch in peerDrain.socketPayloads {
          sendRaw(["v": 1, "type": "event", "event": "peer-buttons", "payload": batch])
        }
        if let change {
          sendRaw(["v": 1, "type": "event", "event": "peer-buttons", "payload": [
            "epoch": peerDrain.epoch, "revision": change.revision, "buttons": [change.json]]])
        }
      }
    } else if inputOnPeer, let peer, peer.isOpen {
      let reliable = edge && InputPacer.Pacing.route(peer.route, premium: tier == "premium").reliableEdges
      if reliable ? peer.sendReliable(bytes) : peer.sendInput(bytes) {
        return
      }
    }
    // Suppress a socket copy only after this packet succeeded above. Avoid a
    // recursive pacer flush while its send callback changes the route.
    usePeer(false, replay: false)
    sendSocketInput(bytes, isRepeat: isRepeat)
  }
  // Ordinary fallback and the final handoff flush share the old socket's
  // negotiated format and sequence contract, before promotion replaces them.
  private func sendSocketInput(_ bytes: Data, isRepeat: Bool) {
    guard acceptsInput else { return }
    if wire {
      if pairing?.viaRelay == true, bytes.count >= 3 { lastRelaySequence = Int(bytes[1]) | (Int(bytes[2]) << 8) }
      socket?.send(.data(bytes)) { _ in }
      return
    }
    // Computers and games that predate wire format 1 get the full state as JSON.
    let state = pacer.snapshot
    if !isRepeat || !features.contains("input-time") { seq += 1 }
    var f: [String: Any] = ["v": 1, "type": "input", "seq": seq, "axes": state.axes, "buttons": state.buttons]
    if peerDrain.negotiated, bytes.count >= 3 {
      guard let common = PeerInputDrain.snapshot(bytes) else { return }
      f["axes"] = common.axes; f["buttons"] = common.buttons
      f["inputEpoch"] = peerDrain.epoch; f["inputSeq"] = Int(bytes[1]) | (Int(bytes[2]) << 8)
    }
    if features.contains("input-time") { f["at"] = pacer.snapshotWireAt }
    if let motion = state.motion { f["motion"] = motion } else if jsonMotion { f["motion"] = ["accel": [0, 0, 0], "gyro": [0, 0, 0]] }
    jsonMotion = state.motion != nil
    if pairing?.viaRelay == true { lastRelaySequence = seq }
    sendRaw(f)
  }
  /// A route's name on the glass ("Same Wi-Fi"), in the app's language.
  static func shownRoute(_ label: String) -> String {
    switch label {
    case "Same Wi-Fi": return tr("Same Wi-Fi")
    case "Game server": return tr("Game server")
    case "Direct": return tr("Direct")
    case "Pro server": return tr("Pro server")
    case "Via server": return tr("Via server")
    case "Nearby server": return tr("Nearby server")
    default: return label
    }
  }
  private func samplePing(_ sample: Double) {
    roundTrip = roundTrip.map { $0 * 0.7 + sample * 0.3 } ?? sample
    slowReplies = sample >= ControllerLinkStatus.slowMs ? min(2, slowReplies + 1) : 0
  }

  private func updateConnection() {
    guard let p = pairing else { return }
    let host = p.endpoint.host ?? ""
    let octets = host.split(separator: ".").compactMap { Int($0) }
    let local =
      host == "localhost" || host == "::1" || host.hasSuffix(".local") || host.hasSuffix(".test")
      || (octets.count == 4
        && (octets[0] == 10 || octets[0] == 127 || octets[0] == 192 && octets[1] == 168
          || octets[0] == 172 && (16...31).contains(octets[1])))
    let labels = [
      "local": "Same Wi-Fi", "developer": "Game server", "peer": "Direct",
      "relay": tier == "premium" ? "Pro server" : "Via server",
    ]
    // On a direct WebRTC link the label says how it was reached.
    let peerLabels = ["lan": "Same Wi-Fi", "p2p": "Direct", "turn": "Nearby server"]
    let onPeer = inputOnPeer && peer?.isOpen == true
    let label = onPeer ? peerLabels[peer?.route ?? "p2p"] ?? "Direct" : labels[route] ?? (local ? "Same Wi-Fi" : "Game server")
    let ping = roundTrip.map { $0 < 1 ? "<1 ms" : "\(Int($0.rounded())) ms" } ?? "—"
    let transport = onPeer ? "WebRTC" : p.endpoint.scheme == "wss" ? "Secure WebSocket" : "WebSocket"
    routeName = label
    metricRoute = LinkRoute.name(peerRoute: onPeer ? peer?.route ?? "p2p" : nil, socketRoute: route, premium: tier == "premium", local: local)
    if label != lastRoute { record("Route: " + label + " · " + transport); lastRoute = label }
    let address = DiagnosticPrivacy.localAddress(host).map { "\nLocal address: " + $0 } ?? ""
    connectionDetails = "\(displayPlayerID.uppercased()) · \(transport)\(address)\nRoute: \(label)\nRound-trip ping: \(ping)"
    if let roundTrip, slowReplies >= 2, roundTrip >= ControllerLinkStatus.slowMs, localIssue == nil || localIssue?.code.hasPrefix("M") == true {
      showIssue(.make("N4", ping: Int(roundTrip)))
    }
    else if localIssue?.code == "N4", (roundTrip ?? 0) < 100 { showIssue(nil) }
    onConnection?(Self.shownRoute(label) + " · " + (roundTrip.map { $0 < 1 ? tr("<1 ms") : tr("{0} ms", Int($0.rounded())) } ?? "—"))
  }
  /// The Pro proof goes only over TLS to a relay route on a trusted relay: controller.plus, the
  /// relay directory's relays and any the build lists (the same rule as joining a relay).
  func submitEntitlement(_ proof: String?) {
    guard ready, !closed, route == "relay", let proof, proof.utf8.count <= 12000, proof != submittedProof,
      let endpoint = pairing?.endpoint, endpoint.scheme == "wss", let host = endpoint.host else { return }
    let origin = "https://" + (host.contains(":") ? "[\(host)]" : host) + (endpoint.port.map { ":\($0)" } ?? "")
    guard Pairing.trustedRelay(origin) else { return }
    submittedProof = proof
    sendRaw(["v": 1, "type": "entitlement", "proof": proof])
  }
  /// The relay's answers to a Pro proof. Play goes on either way, so they are kept in Connection
  /// details and never shown on the controller.
  static let purchaseReplies: Set<String> = ["purchase_unavailable", "invalid_entitlement", "premium_unavailable"]
  private func sendRaw(_ frame: [String: Any], over task: SessionSocket? = nil) {
    guard !closed, !suspended, let data = try? JSONSerialization.data(withJSONObject: frame),
      let text = String(data: data, encoding: .utf8)
    else { return }
    (task ?? socket)?.send(.string(text)) { _ in }
  }
  /// Offers the current controls; the pacer decides whether and when they leave the phone.
  func sendInput(force: Bool = false, at: Double? = nil) {
    if approvalWaiting || hostPresent == false || issue?.code == "V3" { controls = Controls() }
    #if DEBUG
    if let captureInputSink { captureInputSink(["v":1,"type":"input","axes":controls.axes,"buttons":controls.buttons]); return }
    #endif
    guard ready, !closed else { return }
    retryRetiringFence()
    pacer.update(controls, at: at)
    if force { pacer.flush(at: at) }
  }
  /// A new hello updates the name on the same kept seat, including with older hosts.
  func rename(_ value: String) {
    name = PlayerName.clean(value)
    guard ready, !closed else { return }
    neutral()
    socket?.cancel(with: .goingAway, reason: nil)
    open()
  }
  func reportMotion(_ state: MotionState, force: Bool = false) {
    guard state.valid else { return }
    let changed = motionState != state
    motionState = state
    guard ready, !closed, features.contains("motion-state"), force || changed else { return }
    sendRaw(["v": 1, "type": "status", "motion": ["tilt": state.tilt, "receiving": state.receiving]])
  }
  func viewResult(_ id: String, _ status: String) {
    guard ready, !closed, features.contains("view-result"), (1...64).contains(id.utf16.count),
      ["shown", "fallback", "unsupported"].contains(status) else { return }
    sendRaw(["v": 1, "type": "view-result", "id": id, "status": status])
  }
  #if DEBUG
  // Capture tests receive the same event frame that the session sends to a paired host.
  var captureEventSink: (([String: Any]) -> Void)?
  var captureInputSink: (([String: Any]) -> Void)?
  #endif
  func event(_ name: String, _ payload: [String: Any] = [:]) {
    if issue?.code == "V3", ["swing", "flick", "remote-center"].contains(name) { return }
    var wirePayload = payload
    if ["swing", "flick", "remote-center"].contains(name), let time = payload["t"] as? Double {
      wirePayload["t"] = pacer.eventTimebase.elapsed(time)
    }
    let frame: [String: Any] = ["v": 1, "type": "event", "event": name, "payload": wirePayload]
    #if DEBUG
    if let captureEventSink { captureEventSink(frame); return }
    #endif
    guard ready else { return }
    if isComputer && name == "controller-mode" { return }
    if isComputer && desktopEvents.interval > 0 && ["trackpad-key", "type-text", "deck-key"].contains(name) {
      if !desktopEvents.offer(frame, now: uptimeMs, send: { self.sendRaw($0) }) { showIssue(.make("V2", computer: computerName)) }
      return
    }
    sendRaw(frame)
  }
  func neutral() {
    controls = Controls()
    sendInput(force: true)
  }
  func suspend() {
    guard !closed else { return }
    leaveConnection(.suspended, finalNeutral: true)
  }
  func resumeConnection() {
    if !closed && suspended {
      record("App returned to the foreground; reconnecting.")
      suspended = false
      open()
    }
  }
  func close() {
    if !closed { record("Connection closed.") }
    hostPresent = nil; roomPlayers = nil; approvalIssue = nil; pairingCode = ""
    awaitingController = false; approvalWaiting = false; hasJoined = false
    onHostPresence?(nil)
    localIssue = nil; hostNotice = nil; desktopIssue = nil; desktopProblem = nil; refreshIssue()
    leaveConnection(.stopped, finalNeutral: true)
  }
}

struct MotionState: Equatable {
  var tilt: String, receiving: Bool
  var valid: Bool { ["on", "off", "needs-permission", "denied", "unavailable"].contains(tilt) }
}

/// This app's version (CFBundleShortVersionString), sent in the hello so games can require a newer one.
enum AppVersion {
  static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0" }
  static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "" }
}
