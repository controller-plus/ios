import UIKit
import XCTest
@testable import ControllerPlus

/// The computer's QR code as a controller.plus link (QR-LINK-CONTRACT section 2): /j links read
/// beside the old local form, hostile `local` values, the join path both forms take (the
/// computer's own address first, then the relay), what a 1.13 app makes of a /j link, universal
/// links handed to the scene, names, and the entitlement in the project.
final class JoinLinkTests: XCTestCase {
  private static let pin = String(repeating: "ab", count: 32)
  private static let key = String(repeating: "K", count: 43)
  private static let token = "local-qr-link-token-0000000000"
  private static let relayToken = String(repeating: "q", count: 24)
  /// What a desktop's QR carries after its address today.
  private static let desktopFields = "v=1&room=DESK42&token=\(token)&tlsPort=49401&pin=\(pin)&key=\(key)&relay=WXYZ~\(relayToken)"
  private static let oldLink = "http://192.168.1.20:49400/join#" + desktopFields
  /// The same QR as a controller.plus link, written the way the desktops' URLSearchParams writes it.
  private static let newLink = "https://controller.plus/j#v=1&local=192.168.1.20%3A49400&room=DESK42&token=\(token)"
    + "&tlsPort=49401&pin=\(pin)&key=\(key)&relay=WXYZ%7E\(relayToken)&name=Kaan%27s+MacBook"
  /// For joins through GameViewController: a real socket, so nothing may listen there and there
  /// is no relay to fall back to (49412 is this task's own port; nothing is started on it).
  private static let localGameFields = "v=1&room=QRLINK&token=local-qr-link-placeholder-token"
  private static let localGame = "https://controller.plus/j#\(localGameFields)&local=127.0.0.1%3A49412"
  private static let localGameOld = "http://127.0.0.1:49412/join#\(localGameFields)"
  private let welcome = #"{"v":1,"type":"welcome","role":"player","playerId":"p1","wire":1,"resume":"seat-1"}"#

  /// Every value a join depends on, the same in both pairings.
  private func assertSame(_ a: Pairing, _ b: Pairing, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.endpoint, b.endpoint, message, file: file, line: line)
    XCTAssertEqual(a.origin, b.origin, message, file: file, line: line)
    XCTAssertEqual(a.room, b.room, message, file: file, line: line)
    XCTAssertEqual(a.token, b.token, message, file: file, line: line)
    XCTAssertEqual(a.fingerprint, b.fingerprint, message, file: file, line: line)
    XCTAssertEqual(a.keyPin, b.keyPin, message, file: file, line: line)
    XCTAssertEqual(a.relayRoom?.origin, b.relayRoom?.origin, message, file: file, line: line)
    XCTAssertEqual(a.relayRoom?.room, b.relayRoom?.room, message, file: file, line: line)
    XCTAssertEqual(a.relayRoom?.token, b.relayRoom?.token, message, file: file, line: line)
    XCTAssertEqual(a.relayFallback()?.endpoint, b.relayFallback()?.endpoint, message, file: file, line: line)
    XCTAssertEqual(a.relayFallback()?.room, b.relayFallback()?.room, message, file: file, line: line)
    XCTAssertEqual(a.relayFallback()?.token, b.relayFallback()?.token, message, file: file, line: line)
    XCTAssertEqual(a.untrustedRelay, b.untrustedRelay, message, file: file, line: line)
    XCTAssertTrue(a.credential == nil && b.credential == nil, message, file: file, line: line)
    XCTAssertEqual(a.viaRelay, b.viaRelay, message, file: file, line: line)
    XCTAssertEqual(a.followsRelayMoves, b.followsRelayMoves, message, file: file, line: line)
  }
  /// Percent-encodes everything but unreserved characters, as encodeURIComponent does.
  private func encode(_ value: String) -> String {
    let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    return value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
  }
  @MainActor private func until(_ seconds: Double = 3, _ condition: () -> Bool) async throws {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
      if condition() { return }
      try await Task.sleep(for: .milliseconds(5))
    }
    XCTFail("Condition not met within \(seconds) s")
  }

  // MARK: Both forms

  @MainActor func testADesktopsControllerPlusLinkIsItsLocalLink() throws {
    let local = try Pairing(Self.oldLink), link = try Pairing(Self.newLink)
    assertSame(link, local)
    XCTAssertEqual(link.endpoint.absoluteString, "wss://192.168.1.20:49401/ws")
    XCTAssertEqual(link.origin, "http://192.168.1.20:49400")
    XCTAssertEqual(link.fingerprint, Self.pin)
    XCTAssertEqual(link.keyPin, Self.key)
    XCTAssertEqual(link.room, "DESK42")
    XCTAssertEqual(link.token, Self.token)
    let relay = try XCTUnwrap(link.relayFallback())
    XCTAssertEqual(relay.endpoint.absoluteString, "wss://controller.plus/relay/ws")
    XCTAssertEqual(relay.room, "WXYZ")
    XCTAssertEqual(relay.token, Self.relayToken)
    let localForm = try XCTUnwrap(JoinLink.localForm(Self.newLink))
    XCTAssertTrue(localForm.hasPrefix("http://192.168.1.20:49400/join#v=1&local=192.168.1.20%3A49400&room=DESK42&"), localForm)
    XCTAssertTrue(JoinLink.isControllerPlus(Self.newLink))
    XCTAssertFalse(JoinLink.isControllerPlus(Self.oldLink))
    XCTAssertTrue(ControllerSession.skipsNamePrompt(Self.newLink), "a computer's code never waits for a name")
  }

  func testEveryOtherFieldMeansWhatItMeansInTheLocalLink() throws {
    let address = "192.168.1.20:49400"
    let good = [
      "v=1&room=DESK42&token=\(Self.token)",
      "v=1&room=DESK42&token=\(Self.token)&tlsPort=49401&pin=\(Self.pin.uppercased())",
      "v=1&room=DESK42&token=\(Self.token)&tlsPort=49401&pin=\(Self.pin)&key=\(Self.key)",
      Self.desktopFields,
      Self.desktopFields + "&relayorigin=https://asia.relay.test",
      Self.desktopFields + "&relayorigin=https://ASIA.relay.test:443",
      Self.desktopFields + "&relayorigin=http://asia.relay.test",
      "v=1&room=DESK42&token=\(Self.token)&path=/game/ws",
      "v=1&room=DESK42&token=\(Self.token)&name=Living+room&future=ignored",
      "v=1&room=DESK42&token=\(Self.token)&relay=not-a-relay-room",
    ]
    for fields in good {
      let local = try Pairing("http://\(address)/join#" + fields)
      for link in ["https://controller.plus/j#\(fields)&local=\(address)", "https://controller.plus/j#local=192.168.1.20%3A49400&" + fields] {
        assertSame(try Pairing(link), local, link)
      }
    }
    let bad = [
      "v=2&room=DESK42&token=\(Self.token)", "room=DESK42&token=\(Self.token)", "v=1&room=desk42&token=\(Self.token)",
      "v=1&room=DESK42&token=short", "v=1&room=DESK42&token=\(Self.token)&tlsPort=49401", "v=1&room=DESK42&token=\(Self.token)&pin=\(Self.pin)",
      "v=1&room=DESK42&token=\(Self.token)&key=\(Self.key)", "v=1&room=DESK42&token=\(Self.token)&tlsPort=49401&pin=xyz",
      "v=1&room=DESK42&token=\(Self.token)&room=DESK43", "v=1&room=DESK42&token=\(Self.token)&path=//evil.test",
      "v=1&room=DESK42&token=\(Self.token)&tlsPort=0&pin=\(Self.pin)",
    ]
    for fields in bad {
      XCTAssertThrowsError(try Pairing("http://\(address)/join#" + fields), fields)
      XCTAssertThrowsError(try Pairing("https://controller.plus/j#\(fields)&local=\(address)"), fields)
    }
  }

  /// One rule on every client (QR-LINK-CONTRACT section 1): an IPv4 address or a DNS host name, then
  /// a port from 1 to 65535. The host is kept in lower case.
  func testTheAddressesLocalMayHold() throws {
    let fields = "v=1&room=DESK42&token=\(Self.token)"
    let cases: [(local: String, endpoint: String, origin: String)] = [
      ("192.168.1.20:49400", "ws://192.168.1.20:49400/ws", "http://192.168.1.20:49400"),
      ("192.168.1.20%3A49400", "ws://192.168.1.20:49400/ws", "http://192.168.1.20:49400"),
      ("192.168.1.20%3a49400", "ws://192.168.1.20:49400/ws", "http://192.168.1.20:49400"),
      ("10.0.0.7:1", "ws://10.0.0.7:1/ws", "http://10.0.0.7:1"),
      ("10.0.0.7:65535", "ws://10.0.0.7:65535/ws", "http://10.0.0.7:65535"),
      ("0.0.0.0:8080", "ws://0.0.0.0:8080/ws", "http://0.0.0.0:8080"),
      ("255.255.255.255:8080", "ws://255.255.255.255:8080/ws", "http://255.255.255.255:8080"),
      ("desk.local:49400", "ws://desk.local:49400/ws", "http://desk.local:49400"),
      ("localhost:49400", "ws://localhost:49400/ws", "http://localhost:49400"),
      ("Kaans-MacBook.local:49400", "ws://kaans-macbook.local:49400/ws", "http://kaans-macbook.local:49400"),
      ("desk-2.lan.1x:49400", "ws://desk-2.lan.1x:49400/ws", "http://desk-2.lan.1x:49400"),
      // Foundation shows a punycode host in Unicode in the origin, as it always has for the local link.
      ("xn--bcher-kva.example:8080", "ws://xn--bcher-kva.example:8080/ws", "http://b\u{00FC}cher.example:8080"),
    ]
    for c in cases {
      let link = try Pairing("https://controller.plus/j#\(fields)&local=\(c.local)")
      XCTAssertEqual(link.endpoint.absoluteString, c.endpoint, c.local)
      XCTAssertEqual(link.origin, c.origin, c.local)
      let address = try XCTUnwrap(c.local.removingPercentEncoding).lowercased()
      XCTAssertEqual(JoinLink.address(try XCTUnwrap(c.local.removingPercentEncoding)), address, c.local)
      assertSame(link, try Pairing("http://\(address)/join#\(fields)"), c.local)
    }
  }

  func testHostileLocalValuesAreRefused() {
    let hostile = [
      // The port is required.
      "desk.local", "192.168.1.20", "localhost",
      // No IPv6, bracketed or not.
      "[fd00::20]:49400", "[2001:db8::1]:80", "[::ffff:192.168.1.20]:49400", "[::1]:80", "[2001:db8::1]", "::1:80",
      // A name ending in a number must be a whole IPv4 address: resolvers read these as other addresses.
      "999.1.1.1:80", "256.1.1.1:80", "1.1.1.256:80", "1.2.3:80", "1.2.3.4.5:80", "010.1.1.1:80", "192.168.001.1:80", "0x7f000001:80",
      "0x7F.0.0.1:80", "foo.0x1F:80", "0x:80", "example.123:80", "2130706433:80",
      "", " ", ":", ":80", "evil.test:", "evil.test/x", "evil.test/", "evil.test?x=1", "evil.test#x", "evil.test;x", "evil.test,good.test",
      "user@evil.test", "user:pass@evil.test", "evil.test:80@good.test", "good.test@evil.test", "http://evil.test", "https://evil.test:443",
      "//evil.test", "evil.test\\@good.test", "\\\\evil.test", "evil.test:0", "evil.test:65536", "evil.test:99999", "evil.test:123456",
      "evil.test:-1", "evil.test:+80", "evil.test:080", "evil.test:8 0", "evil.test:0x50", "evil.test:80:81", "evil.test:80/x",
      "[fe80::1%en0]:80", "[fe80::1%25en0]:80", "[fd00::1", "fd00::1]:80", "fd00::1:80", "fd00::1", "[fd00::1]80", "[fd00::1]:",
      "[fd00::1]:80:81", "[fd00::1]/x", "[[fd00::1]]:80", "[fd00:::1]:80", "[zzzz::1]:80", "[]:80", "[1.2.3.4]:80", "[ fd00::1]:80",
      " evil.test", "evil.test ", "ev il.test", "evil.test\r\n", "evil.test\n", "evil.test\t", "\u{0}evil.test", "evil.test\u{0}",
      "-evil.test", "evil-.test", "evil.-test", "a..b", ".evil.test", "evil.test.", "evil_corp.test", "*.evil.test", "evil.test%00",
      "%65vil.test", "%5Bfd00::1%5D:80", String(repeating: "a", count: 64) + ".test", String(repeating: "a.", count: 127) + "aa",
      String(repeating: "1", count: 301), "\u{00EB}vil.test", "evil\u{202E}tset.com", "\u{FF45}vil.test", "evil\u{3002}test",
      "\u{200B}evil.test", "evil.test\u{FEFF}", "localhost:80/../../etc", "127.0.0.1:80&room=X", "127.0.0.1'", "<script>",
    ]
    for value in hostile {
      XCTAssertNil(JoinLink.address(value), value.debugDescription)
      let link = "https://controller.plus/j#\(Self.desktopFields)&local=" + encode(value)
      XCTAssertNil(JoinLink.localForm(link), value.debugDescription)
      XCTAssertThrowsError(try Pairing(link), value.debugDescription)
    }
    // Written into the link as they are, without encoding.
    for raw in ["evil.test/x", "evil.test#x", "evil.test?x", "user@evil.test", "evil.test:80@good.test", "[fe80::1%en0]:80", "evil.test%2Fx"] {
      XCTAssertThrowsError(try Pairing("https://controller.plus/j#\(Self.desktopFields)&local=" + raw), raw)
    }
  }

  func testALinkNeedsExactlyOneLocalAddress() {
    let address = "192.168.1.20:49400"
    let links = [
      "https://controller.plus/j#" + Self.desktopFields,
      "https://controller.plus/j#\(Self.desktopFields)&local=",
      "https://controller.plus/j#\(Self.desktopFields)&local",
      "https://controller.plus/j#\(Self.desktopFields)&local=\(address)&local=192.168.1.21:49400",
      "https://controller.plus/j#\(Self.desktopFields)&local=\(address)&local=\(address)",
      "https://controller.plus/j#\(Self.desktopFields)&local=\(address)&loc%61l=\(address)",
      "https://controller.plus/j", "https://controller.plus/j#", "https://controller.plus/j#local=\(address)",
      "https://user@controller.plus/j#\(Self.desktopFields)&local=\(address)",
      "https://user:secret@controller.plus/j#\(Self.desktopFields)&local=\(address)",
      // A second # (the desktops escape it): parsers disagree on what follows.
      "https://controller.plus/j#\(Self.desktopFields)&local=\(address)#more",
      "https://controller.plus/j#local=\(address)#\(Self.desktopFields)",
    ]
    for link in links { XCTAssertThrowsError(try Pairing(link), link) }
  }

  func testOnlyControllerPlusSlashJReadsLocal() throws {
    let fields = Self.desktopFields + "&local=10.9.8.7:1234"
    for prefix in ["https://controller.plus/j#", "HTTPS://CONTROLLER.PLUS/j#", "https://Controller.Plus/j#", "https://controller.plus:443/j#",
      "https://controller.plus/j?ref=qr#"] {
      XCTAssertTrue(JoinLink.isControllerPlus(prefix + fields), prefix)
      let p = try Pairing(prefix + fields)
      XCTAssertEqual(p.origin, "http://10.9.8.7:1234", prefix)
      XCTAssertEqual(p.endpoint.absoluteString, "wss://10.9.8.7:49401/ws", prefix)
    }
    // Everything else reads as before: its own origin is where to connect, and local means nothing.
    // The path is exactly /j: /j/ and an escaped /%6A are other links.
    for prefix in ["https://controller.plus/j/#", "https://controller.plus/%6A#", "https://controller.plus/j/?ref=qr#",
      "http://controller.plus/j#", "https://controller.plus/join#", "https://controller.plus/#", "https://controller.plus/J#",
      "https://controller.plus/j/x#", "https://controller.plus/jx#", "https://controller.plus:8443/j#", "https://www.controller.plus/j#",
      "https://controller.plus.evil.test/j#", "https://evil.test/j#", "http://192.168.1.20:49400/join#", "http://192.168.1.20:49400/j#"] {
      let link = prefix + fields
      XCTAssertFalse(JoinLink.isControllerPlus(link), prefix)
      XCTAssertEqual(JoinLink.localForm(link), link, prefix)
      let p = try Pairing(link)
      assertSame(p, try Pairing(originLink: link), prefix)
      XCTAssertNotEqual(p.origin, "http://10.9.8.7:1234", prefix)
    }
  }

  func testOldLinksReadExactlyAsBefore() throws {
    let links = [
      Self.oldLink, "http://127.0.0.1:49641/#v=1&room=CODEJOIN&token=local-join-code-placeholder",
      "https://controller.plus/join#v=1&room=ABCD&token=\(Self.token)&path=/relay/ws",
      "https://controller.plus/#v=1&room=ABCD&token=\(Self.token)", "http://[fd00::20]:49400/join#" + Self.desktopFields,
      "https://192.168.1.20:49400/#" + Self.desktopFields + "&relayorigin=https://asia.relay.test",
    ]
    for link in links {
      XCTAssertEqual(JoinLink.localForm(link), link)
      assertSame(try Pairing(link), try Pairing(originLink: link), link)
    }
    // An old link's own address wins over a local field it carries.
    XCTAssertEqual(try Pairing(Self.oldLink + "&local=10.9.8.7:1234").origin, "http://192.168.1.20:49400")
  }

  // MARK: The join path

  @MainActor func testTheComputersOwnAddressIsTriedFirst() async throws {
    let m = LinkSockets(), s = m.session
    addTeardownBlock { @MainActor in s.close() }
    m.replies["wss://192.168.1.20:49401/ws"] = [welcome]
    try s.join(Self.newLink, name: "Ada")
    try await until(3) { s.ready }
    XCTAssertEqual(m.addresses, ["wss://192.168.1.20:49401/ws"])
    let hello = try XCTUnwrap(m.sockets[0].hello)
    XCTAssertEqual(hello["room"] as? String, "DESK42")
    XCTAssertEqual(hello["token"] as? String, Self.token)
    XCTAssertNotNil(hello["remember"], "a computer is asked to remember this phone, as with the local link")
  }

  @MainActor func testOffTheComputersWiFiTheRelayTakesOver() async throws {
    let m = LinkSockets(), s = m.session
    addTeardownBlock { @MainActor in s.close() }
    m.replies["wss://controller.plus/relay/ws"] = [welcome]
    try s.join(Self.newLink, name: "Ada")
    try await until(6) { s.ready }
    XCTAssertEqual(m.addresses, ["wss://192.168.1.20:49401/ws", "wss://controller.plus/relay/ws"])
    XCTAssertTrue(m.sockets[0].closed)
    XCTAssertEqual(m.sockets[1].hello?["room"] as? String, "WXYZ")
    XCTAssertEqual(m.sockets[1].hello?["token"] as? String, Self.relayToken)
  }

  /// The relay would refuse a seat kept at the computer's own address, and with it a code that is good.
  @MainActor func testTheRelayIsOnlyAskedForASeatItGave() async throws {
    let atTheComputer = "wss://192.168.1.20:49401/ws/DESK42#" + Self.pin, onTheRelay = "wss://controller.plus/relay/ws/WXYZ#system-trust"
    defer { SeatStore.write(atTheComputer, nil); SeatStore.write(onTheRelay, nil) }
    for kept in [nil, "relay-seat"] {
      SeatStore.write(atTheComputer, "computer-seat"); SeatStore.write(onTheRelay, kept)
      let m = LinkSockets(), s = m.session
      defer { s.close() }
      m.replies["wss://controller.plus/relay/ws"] = [welcome]
      try s.join(Self.newLink, name: "Ada")
      try await until(6) { s.ready }
      XCTAssertEqual(m.sockets.map { $0.hello?["resume"] as? String }, ["computer-seat", kept])
    }
  }

  @MainActor func testAOneThirteenAppJoinsAJLinkThroughTheRelay() async throws {
    // What every app before this one makes of a /j link: controller.plus is the computer.
    let old = try Pairing(originLink: Self.newLink)
    XCTAssertEqual(old.origin, "https://controller.plus:443")
    XCTAssertEqual(old.endpoint.absoluteString, "wss://controller.plus:49401/ws")
    XCTAssertEqual(old.fingerprint, Self.pin)
    // That try fails (controller.plus has neither the port nor the computer's certificate) and the
    // relay fields take over: the relay room the new app falls back to.
    XCTAssertEqual(old.relayFallback()?.endpoint, try XCTUnwrap(Pairing(Self.newLink).relayFallback()).endpoint)
    let m = LinkSockets(), s = m.session
    addTeardownBlock { @MainActor in s.close() }
    m.replies["wss://controller.plus/relay/ws"] = [welcome]
    s.pairing = old
    s.closed = false
    s.open()
    try await until(6) { s.ready }
    XCTAssertEqual(m.addresses, ["wss://controller.plus:49401/ws", "wss://controller.plus/relay/ws"])
    XCTAssertEqual(m.sockets[1].hello?["room"] as? String, "WXYZ")
    XCTAssertEqual(m.sockets[1].hello?["token"] as? String, Self.relayToken)
  }

  @MainActor func testARememberedComputerKeepsItsRealAddress() async throws {
    let c = RememberedComputer(id: "qr-link-" + UUID().uuidString, name: "Desk", os: "macOS", host: "192.168.1.9", port: 49401,
      path: "/ws", fingerprint: Self.pin, origin: "http://192.168.1.9:49400", lastUsed: Date(),
      relayOrigin: "https://controller.plus", relayID: String(repeating: "r", count: 22), keyPin: nil)
    ComputerStore.save(c, secret: String(repeating: "s", count: 43))
    let m = LinkSockets(), s = m.session
    addTeardownBlock { @MainActor in s.close(); ComputerStore.remove(c.id) }
    try s.join(Self.newLink, name: "Ada")
    let saved = try XCTUnwrap(ComputerStore.all().first { $0.id == c.id })
    XCTAssertEqual(saved.host, "192.168.1.20")
    XCTAssertEqual(saved.port, 49401)
    XCTAssertEqual(m.addresses.first, "wss://192.168.1.20:49401/ws")
    XCTAssertEqual(s.computerID, c.id, "the phone comes back as the remembered phone")
    // A 1.13 app scanning the same code saves controller.plus and the TLS port instead.
    let old = try Pairing(originLink: Self.newLink)
    XCTAssertEqual(old.endpoint.host, "controller.plus")
    XCTAssertEqual(old.endpoint.port, 49401)
  }

  // MARK: Universal links

  @MainActor private func linkedController() throws -> (SceneDelegate, GameViewController, UIWindowScene) {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    let controller = GameViewController()
    window.rootViewController = controller
    controller.loadViewIfNeeded()
    let delegate = SceneDelegate()
    delegate.window = window
    addTeardownBlock { @MainActor in
      controller.session.close()
      window.rootViewController = nil
      window.isHidden = true
    }
    return (delegate, controller, scene)
  }
  private func browsing(_ link: String?) -> NSUserActivity {
    let activity = NSUserActivity(activityType: NSUserActivityTypeBrowsingWeb)
    activity.webpageURL = link.flatMap(URL.init(string:))
    return activity
  }
  @MainActor private func named(_ body: () throws -> Void) rethrows {
    let defaults = UserDefaults.standard, saved = defaults.object(forKey: "player-name")
    defaults.set("Ada", forKey: "player-name")
    defer { defaults.set(saved, forKey: "player-name") }
    try body()
  }

  @MainActor func testAUniversalLinkJoinsWhereAScanJoins() throws {
    var events: [(String, [String: Any])] = []
    let savedTrack = JoinLink.track
    JoinLink.track = { events.append(($0, $1)) }
    defer { JoinLink.track = savedTrack }
    try named {
      let (delegate, linked, scene) = try linkedController()
      delegate.scene(scene, continue: browsing(Self.localGame))
      let byScan = GameViewController()
      byScan.loadViewIfNeeded()
      defer { byScan.session.close() }
      byScan.join(Self.localGameOld, method: "qr")
      let link = try XCTUnwrap(linked.session.pairing), scan = try XCTUnwrap(byScan.session.pairing)
      assertSame(link, scan)
      XCTAssertEqual(link.endpoint.absoluteString, "ws://127.0.0.1:49412/ws")
      XCTAssertEqual(link.origin, "http://127.0.0.1:49412")
    }
    XCTAssertEqual(events.map(\.0), ["qr_scan"])
    XCTAssertEqual(events.first?.1["via"] as? String, "link")
    XCTAssertEqual(events.first?.1.count, 1, "nothing from the link goes into usage data")
  }

  @MainActor func testALinkThatOpensTheAppJoinsToo() throws {
    try named {
      let (delegate, linked, _) = try linkedController()
      XCTAssertTrue(delegate.open([browsing(Self.localGame)]))
      XCTAssertEqual(linked.session.pairing?.endpoint.absoluteString, "ws://127.0.0.1:49412/ws")
    }
  }

  @MainActor func testOtherHandoversAreIgnored() throws {
    try named {
      let (delegate, linked, scene) = try linkedController()
      let other = NSUserActivity(activityType: "plus.controller.something-else")
      other.webpageURL = URL(string: Self.localGame)
      XCTAssertFalse(delegate.open([other]))
      XCTAssertFalse(delegate.open([browsing(nil)]))
      XCTAssertFalse(delegate.open([]))
      delegate.scene(scene, continue: other)
      XCTAssertNil(linked.session.pairing)
      let empty = SceneDelegate()
      XCTAssertFalse(empty.open([browsing(Self.localGame)]), "no controller yet: nothing to hand it to")
    }
  }

  @MainActor func testALinkThatIsNotAJoinLinkSaysSoAndJoinsNothing() throws {
    var events: [String] = []
    let savedTrack = JoinLink.track
    JoinLink.track = { name, _ in events.append(name) }
    defer { JoinLink.track = savedTrack }
    try named {
      for link in ["https://controller.plus/jobs", "https://controller.plus/j", "https://controller.plus/join#room=WXYZ&token=\(Self.relayToken)",
        "https://controller.plus/j#\(Self.localGameFields)&local=evil.test%2Fx", "https://controller.plus/j#\(Self.localGameFields)"] {
        let (delegate, linked, scene) = try linkedController()
        delegate.scene(scene, continue: browsing(link))
        XCTAssertNil(linked.session.pairing, link)
        if JoinLink.invitation(link) == nil {
          XCTAssertNil(linked.session.issue, "unrelated URLs must leave the current screen alone")
        } else {
          XCTAssertEqual(linked.session.issue?.code, "S2", link)
        }
      }
    }
    XCTAssertEqual(events, [], "only join links count as scans")
  }

  // MARK: Names

  func testNamesReadTheWayTheDesktopsWriteThem() {
    XCTAssertEqual(JoinLink.name(in: Self.newLink), "Kaan's MacBook")
    let cases: [(String, String?)] = [
      ("name=Bumper%20Circuit", "Bumper Circuit"), ("name=Bumper+Circuit", "Bumper Circuit"), ("name=C%2B%2B+Arena", "C++ Arena"),
      ("name=100%25", "100%"), ("title=Living+room", "Living room"), ("name=+%20Desk+", "Desk"), ("name=%E2%80%AEevil", "evil"),
      ("name=a%0Ab", "ab"), ("name=%C3%87ay+Oca%C4%9F%C4%B1", "\u{00C7}ay Oca\u{011F}\u{0131}"), ("name=", nil), ("name=+++", nil), ("x=1", nil),
    ]
    for (fields, name) in cases {
      XCTAssertEqual(JoinLink.name(in: "https://controller.plus/j#v=1&" + fields), name, fields)
      XCTAssertEqual(JoinLink.name(in: "http://127.0.0.1:49412/#v=1&" + fields), name, fields)
      XCTAssertEqual(JoinCode.name(in: "http://127.0.0.1:49412/#v=1&" + fields), name, fields)
    }
    let long = String(repeating: "W", count: 80)
    XCTAssertEqual(JoinLink.name(in: "https://controller.plus/j#name=" + long)?.count, 32)
    XCTAssertEqual(JoinLink.name(in: "https://controller.plus/j#name=" + long, limit: 64)?.count, 64)
    XCTAssertEqual(JoinCode.name(in: "https://controller.plus/j#name=" + long)?.count, 32)
  }

  func testWebHandOffKeepsTheGameHostAndCode() throws {
    let fields = "#v=1&room=ABCD&token=" + String(repeating:"t",count:24) + "&path=%2Frelay%2Fws"
    for url in ["https://controller.plus/g","https://www.controller.plus/open/g"] {
      let link = try XCTUnwrap(JoinLink.invitation(url + fields))
      XCTAssertEqual(link, "https://controller.plus/g" + fields)
      XCTAssertEqual(try Pairing(link).endpoint.absoluteString, "wss://controller.plus/relay/ws")
    }
    XCTAssertEqual(JoinLink.invitation("https://www.controller.plus/open/j" + fields), "https://controller.plus/j" + fields)
    for url in ["https://controller.plus/join", "https://controller.plus/", "https://example.com/g", "https://www.controller.plus/g", "http://controller.plus/g", "https://controller.plus/g/"] {
      XCTAssertNil(JoinLink.invitation(url + fields))
    }
  }

  // MARK: The entitlement

  func testTheAppAsksForControllerPlusUniversalLinks() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let file = root.appendingPathComponent("BuildSupport/ControllerPlus.entitlements")
    guard FileManager.default.isReadableFile(atPath: file.path) else { throw XCTSkip("The source tree is not readable from this run.") }
    let entitlements = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? NSDictionary)
    XCTAssertEqual(entitlements, ["com.apple.developer.associated-domains": ["applinks:controller.plus", "applinks:www.controller.plus"]] as NSDictionary)
    let project = try String(contentsOf: root.appendingPathComponent("project.yml"), encoding: .utf8)
    XCTAssertTrue(project.contains("CODE_SIGN_ENTITLEMENTS[sdk=iphoneos*]: BuildSupport/ControllerPlus.entitlements"))
    let xcode = try String(contentsOf: root.appendingPathComponent("ControllerPlus.xcodeproj/project.pbxproj"), encoding: .utf8)
    let setting = "\"CODE_SIGN_ENTITLEMENTS[sdk=iphoneos*]\" = BuildSupport/ControllerPlus.entitlements;"
    XCTAssertEqual(xcode.components(separatedBy: setting).count - 1, 2, "the app's Debug and Release builds")
    XCTAssertEqual(xcode.components(separatedBy: "CODE_SIGN_ENTITLEMENTS").count - 1, 2, "nothing else signs with it")
    // Simulator builds keep their own Keychain identity and need no signing.
    let simulator = try XCTUnwrap(PropertyListSerialization.propertyList(
      from: Data(contentsOf: root.appendingPathComponent("BuildSupport/Simulator.entitlements")), format: nil) as? NSDictionary)
    XCTAssertNil(simulator["com.apple.developer.associated-domains"])
  }
}

/// A socket that answers the frames queued for its exact address and records what the phone sent.
private final class LinkSocket: SessionCandidate, @unchecked Sendable {
  let url: URL?
  private let lock = NSLock()
  private var queue = [String](), sentText = [String](), isClosed = false
  var maximumMessageSize = 0
  var closeCode = URLSessionWebSocketTask.CloseCode.normalClosure
  init(_ url: URL?, frames: [String]) { self.url = url; queue = frames }
  var closed: Bool { lock.withLock { isClosed } }
  var sent: [String] { lock.withLock { sentText } }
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

/// A session whose sockets go nowhere: each new socket gets the frames queued for its address.
@MainActor private final class LinkSockets {
  let session = ControllerSession(observeNetwork: false)
  var sockets = [LinkSocket]()
  var replies = [String: [String]]()
  init() {
    session.socketFactory = { [unowned self] _, request in
      let socket = LinkSocket(request.url, frames: replies[request.url?.absoluteString ?? ""] ?? [])
      sockets.append(socket)
      return socket
    }
  }
  var addresses: [String] { sockets.map { $0.url?.absoluteString ?? "" } }
}
