import XCTest

/// A computer's controller.plus link (https://controller.plus/j#…&local=…) handed to the app the
/// way the system hands over a universal link: --open-link at launch, or with --open-link-delay
/// while the app is open. The computer is tests/join_link_fixture.py on 127.0.0.1:49410 (plain)
/// and 49411 (pinned TLS): run it, then pass TEST_RUNNER_JOIN_LINK_FIXTURE=1.
/// TEST_RUNNER_JOIN_LINK_PICTURES=<folder> saves the screens.
final class JoinLinkUITests: XCTestCase {
  private let fixture = "http://127.0.0.1:49410"
  /// Seconds after launch at which the link arrives: a launch under test alone can take seven.
  private static let linkDelay = "16"
  override func setUpWithError() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["JOIN_LINK_FIXTURE"] == "1", "Run tests/join_link_fixture.py")
    continueAfterFailure = false
  }
  private func request(_ path: String) throws -> [String: Any] {
    try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: URL(string: fixture + path)!)) as? [String: Any])
  }
  private func link() throws -> String { try XCTUnwrap(request("/link")["link"] as? String) }
  /// name nil: a phone that has never been given a first name (--fresh-name).
  @MainActor private func launch(_ extra: [String], mode: String = "gamepad", name: String? = "Ada") throws -> XCUIApplication {
    _ = try request("/reset?mode=" + mode)
    XCUIDevice.shared.orientation = mode == "remote" ? .portrait : .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--capture", "--initial-mode", mode, "-controller-mode", mode,
      "-press.sound", "off", "-feedback.sound", "NO", "-analytics.enabled", "NO"] + (name.map { ["-player-name", $0] } ?? ["--fresh-name"]) + extra
    app.launch()
    XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 8))
    // A camera question left over from an earlier run would cover the controller in the pictures.
    let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
    if allow.waitForExistence(timeout: 1) { allow.tap() }
    return app
  }
  private func capture(_ name: String) {
    let shot = XCUIScreen.main.screenshot()
    let attachment = XCTAttachment(screenshot: shot)
    attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    if let folder = ProcessInfo.processInfo.environment["JOIN_LINK_PICTURES"] {
      let url = URL(fileURLWithPath: folder)
      try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
      try? shot.pngRepresentation.write(to: url.appendingPathComponent(name + ".png"))
    }
  }
  @MainActor private func wait(_ timeout: TimeInterval = 10, _ what: String, _ predicate: @escaping () -> Bool) {
    let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in predicate() }, object: nil)
    XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: timeout), .completed, what)
  }
  private func lcd(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)["lcd"] }
  /// Joined: past the mode's 2.6-second name on the LCD, so the picture shows the player's line.
  private func captureJoined(_ name: String) {
    Thread.sleep(forTimeInterval: 3)
    capture(name)
  }
  /// The phone joined the computer through the link's pinned TLS port with the link's room.
  @MainActor private func assertJoinedOverTLS(_ timeout: TimeInterval = 12, name: String = "Ada") throws {
    wait(timeout, "the computer saw a hello") { ((try? self.request("/state"))?["joins"] as? Int ?? 0) >= 1 }
    let state = try request("/state")
    XCTAssertEqual(state["sockets"] as? [String], ["tls"], "the link's tlsPort, pinned, and nothing else")
    let hello = try XCTUnwrap((state["hellos"] as? [[String: Any]])?.first)
    XCTAssertEqual(hello["room"] as? String, "QRLINK")
    XCTAssertEqual(hello["token"] as? String, "local-qr-link-fixture-token")
    XCTAssertEqual(hello["name"] as? String, name)
  }

  @MainActor func testALinkOpensTheAppAndJoinsTheComputer() throws {
    let app = try launch(["--open-link", try link()])
    try assertJoinedOverTLS()
    wait(10, "the controller shows its player") { self.lcd(app).label.contains("PLAYER 1") }
    captureJoined("ios-jlink-opened-gamepad")
  }

  @MainActor func testALinkWhileTheScannerIsOpenClosesItAndJoins() throws {
    let app = try launch(["--screen", "scanner", "--open-link", try link(), "--open-link-delay", Self.linkDelay])
    let enter = app.buttons["scanner-enter-code"]
    XCTAssertTrue(enter.waitForExistence(timeout: 8))
    XCTAssertEqual(try request("/state")["joins"] as? Int, 0)
    capture("ios-jlink-scanner-open")
    try assertJoinedOverTLS(24)
    wait(8, "the scanner closed") { !enter.exists }
    wait(10, "the controller shows its player") { self.lcd(app).label.contains("PLAYER 1") }
    captureJoined("ios-jlink-scanner-closed-joined")
  }

  @MainActor func testALinkWhileSettingsAreOpenClosesThemAndJoins() throws {
    let app = try launch(["--screen", "options", "--open-link", try link(), "--open-link-delay", Self.linkDelay])
    wait(8, "settings open") { self.lcd(app).label.hasPrefix("Menu") }
    capture("ios-jlink-settings-open")
    try assertJoinedOverTLS(24)
    wait(10, "settings closed and the controller shows its player") {
      !self.lcd(app).label.hasPrefix("Menu") && self.lcd(app).label.contains("PLAYER 1")
    }
    captureJoined("ios-jlink-settings-closed-joined")
  }

  @MainActor func testALinkReplacesAJoinWaitingForTheFirstName() throws {
    // A game's link (no certificate) waits for the first name; the computer's link arrives meanwhile.
    let game = fixture + "/join#v=1&room=QRGAME&token=local-qr-link-waiting-game-token"
    let app = try launch(["--join", game, "--open-link", try link(), "--open-link-delay", Self.linkDelay], name: nil)
    let panel = app.otherElements["join-name-controller"]
    XCTAssertTrue(panel.waitForExistence(timeout: 8))
    capture("ios-jlink-name-panel-waiting")
    try assertJoinedOverTLS(24, name: "Player")
    wait(8, "the name panel closed") { !panel.exists }
    Thread.sleep(forTimeInterval: 3)
    XCTAssertFalse(panel.exists, "the replaced game join does not ask for a name again")
    XCTAssertEqual(try request("/state")["sockets"] as? [String], ["tls"], "the waiting game link never joined")
    capture("ios-jlink-name-panel-replaced")
  }

  @MainActor func testTheUprightRemoteJoinsFromALink() throws {
    let app = try launch(["--open-link", try link()], mode: "remote")
    try assertJoinedOverTLS()
    XCTAssertTrue(app.buttons["face.south"].waitForExistence(timeout: 8))
    captureJoined("ios-jlink-opened-remote")
  }

  @MainActor func testABrokenLinkSaysSoAndJoinsNothing() throws {
    let broken = try link().replacingOccurrences(of: "local=127.0.0.1%3A49410", with: "local=127.0.0.1%2Fevil")
    XCTAssertNotEqual(broken, try link())
    let app = try launch(["--open-link", broken])
    wait(8, "S2 on the controller") { (self.lcd(app).value as? String ?? "").contains("S2") }
    Thread.sleep(forTimeInterval: 2)
    XCTAssertEqual(try request("/state")["joins"] as? Int, 0)
    XCTAssertEqual(try request("/state")["sockets"] as? [String], [])
    capture("ios-jlink-broken-link")
  }
}
