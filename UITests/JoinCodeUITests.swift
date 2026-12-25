import UIKit
import XCTest

/// ENTER CODE on the scanner, typed on the controller's own keys. The lookup and the game behind
/// a found code are tests/join_code_fixture.py on 127.0.0.1:49620 (run it, then pass
/// TEST_RUNNER_JOIN_CODE_FIXTURE=1). TEST_RUNNER_JOIN_CODE_PICTURES=<folder> saves the screens.
final class JoinCodeUITests: XCTestCase {
  private let fixture = "http://127.0.0.1:49620"
  override func setUpWithError() throws { continueAfterFailure = false }
  private var usesFixture: Bool { ProcessInfo.processInfo.environment["JOIN_CODE_FIXTURE"] == "1" }
  @MainActor private func launch(_ mode: String, origin: String? = nil, screen: String = "scanner") -> XCUIApplication {
    XCUIDevice.shared.orientation = mode == "remote" ? .portrait : .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--capture", "--initial-mode", mode, "--screen", screen, "-controller-mode", mode, "-played-once", "YES", "-player-name", "Ada",
      "-press.sound", "off", "-feedback.sound", "NO", "-analytics.enabled", "NO", "--join-code-origin", origin ?? fixture]
    app.launch(); XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 8))
    return app
  }
  private func capture(_ name: String) {
    guard UIPictures.wanted || ProcessInfo.processInfo.environment["JOIN_CODE_PICTURES"] != nil else { return }
    let shot = XCUIScreen.main.screenshot()
    let attachment = XCTAttachment(screenshot: shot)
    attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    if let folder = ProcessInfo.processInfo.environment["JOIN_CODE_PICTURES"] {
      let url = URL(fileURLWithPath: folder)
      try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
      try? shot.pngRepresentation.write(to: url.appendingPathComponent(name + ".png"))
    }
  }
  @MainActor private func wait(_ timeout: TimeInterval = 8, file: StaticString = #filePath, line: UInt = #line, _ predicate: @escaping () -> Bool) {
    waitUntil(timeout, file: file, line: line, predicate)
  }
  private func cells(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any).matching(identifier: "join-code-cells").firstMatch }
  private func message(_ app: XCUIApplication) -> String { app.textViews["join-code-message"].value as? String ?? "" }
  private func key(_ app: XCUIApplication, _ character: Character) -> XCUIElement { app.buttons["join-code-key-char:" + String(character)] }
  /// Presses the controller's keys for each character (spaces and dashes are not keys).
  @MainActor private func type(_ app: XCUIApplication, _ text: String) {
    for character in text.uppercased() where character != " " && character != "-" { key(app, character).tap() }
  }
  @MainActor private func clear(_ app: XCUIApplication) {
    for _ in 0..<6 { app.buttons["join-code-key-delete"].tap() }
    wait { (self.cells(app).value as? String) == "Empty" }
  }
  private func fixtureState() throws -> [String: Any] {
    try JSONSerialization.jsonObject(with: Data(contentsOf: URL(string: fixture + "/codes")!)) as? [String: Any] ?? [:]
  }
  /// Opens ENTER CODE from the scanner and checks the LCD is waiting for the code.
  @MainActor private func openEntry(_ app: XCUIApplication) {
    let key = app.buttons["scanner-enter-code"]
    XCTAssertTrue(key.waitForExistence(timeout: 8))
    XCTAssertEqual(key.label, "Enter code")
    key.tap()
    XCTAssertTrue(cells(app).waitForExistence(timeout: 6))
    wait { self.message(app) == "TYPE THE CODE UNDER THE QR" }
  }
  /// The panel and its keys inside the window, apart, with the keys right under the panel: read
  /// from one snapshot of the app.
  @MainActor private func checkLayout(_ app: XCUIApplication, _ name: String) throws {
    let tree = try UITree(app)
    let window = try XCTUnwrap(tree.all(.window).first, name).frame
    let panel = try [tree.first("join-code-cells"), tree.first("join-code-back", .button), tree.first("join-code-join", .button), tree.first("join-code-message", .textView)]
      .map { try XCTUnwrap($0, "\(name): the panel") }
    let keys = tree.all(.button).filter { $0.identifier.hasPrefix("join-code-key-") }
    XCTAssertEqual(keys.count, 37, name)
    var keyboard = CGRect.null
    for key in keys { keyboard = keyboard.union(key.frame) }
    for part in panel + keys { XCTAssertTrue(window.contains(part.frame), "\(name): \(part.identifier) off screen") }
    for part in panel { XCTAssertFalse(part.frame.insetBy(dx: 0.5, dy: 0.5).intersects(keyboard), "\(name): \(part.identifier) under the keys") }
    // No empty gap between the panel and its keys: the shortest distance between them is small.
    let box = panel.map(\.frame).reduce(CGRect.null) { $0.union($1) }
    let dx = max(0, keyboard.minX - box.maxX, box.minX - keyboard.maxX), dy = max(0, keyboard.minY - box.maxY, box.minY - keyboard.maxY)
    XCTAssertLessThanOrEqual(hypot(dx, dy), 40, "\(name): \(hypot(dx, dy)) points between the panel and its keys")
    XCTAssertEqual(tree.all(.keyboard).count, 0, "\(name): no system keyboard")
    XCTAssertEqual(tree.all(.textField).count, 0, "\(name): no text field")
  }

  @MainActor func testFreshControllerOpensTheScannerAndTheCodePadDirectly() {
    let app = launch("gamepad", screen: "entry")
    // SCAN QR and ENTER CODE are the controller's own SELECT and START before a game.
    let scan = app.buttons["menu.select"], code = app.buttons["menu.start"]
    XCTAssertTrue(scan.waitForExistence(timeout: 8))
    XCTAssertEqual(scan.label, "Scan QR code"); XCTAssertEqual(code.label, "Enter code")
    XCTAssertTrue(scan.isHittable && code.isHittable)
    XCTAssertGreaterThanOrEqual(scan.frame.height, 44)
    XCTAssertFalse(scan.frame.intersects(code.frame))
    capture("home-scan-key")
    scan.tap()
    XCTAssertTrue(app.buttons["scanner-enter-code"].waitForExistence(timeout: 8))
    app.buttons["Close scanner"].tap()
    XCTAssertTrue(code.waitForExistence(timeout: 8))
    code.tap()
    XCTAssertTrue(cells(app).waitForExistence(timeout: 8))
  }

  @MainActor func testEnterCodeOnTheScannerTypesOnTheControllersKeys() throws {
    for mode in ["gamepad", "remote"] {
      let app = launch(mode)
      let enter = app.buttons["scanner-enter-code"]
      XCTAssertTrue(enter.waitForExistence(timeout: 8))
      XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'paste'")).firstMatch.exists)
      capture("scanner-enter-code-" + mode)
      openEntry(app)
      XCTAssertEqual(cells(app).value as? String, "Empty")
      XCTAssertFalse(app.buttons["join-code-join"].isEnabled)
      // The seven characters a code never uses are dimmed and cannot be pressed (every key read
      // from one snapshot).
      let keys = try UITree(app)
      for lookalike in "01ILOSZ" { XCTAssertEqual(keys.first("join-code-key-char:" + String(lookalike), .button)?.isEnabled, false, String(lookalike)) }
      for usable in "23456789ABCDEFGHJKMNPQRTUVWXY" { XCTAssertEqual(keys.first("join-code-key-char:" + String(usable), .button)?.isEnabled, true, String(usable)) }
      try checkLayout(app, mode + " empty")
      capture("code-empty-" + mode)
      type(app, "k7q-x4")
      key(app, "O").tap(); key(app, "0").tap(); key(app, "S").tap(); key(app, "Z").tap()
      wait { (self.cells(app).value as? String) == "K 7 Q X 4, 5 of 6" }
      XCTAssertFalse(app.buttons["join-code-join"].isEnabled)
      capture("code-typing-" + mode)
      type(app, "m")
      wait { (self.cells(app).value as? String) == "K 7 Q X 4 M" }
      XCTAssertTrue(app.buttons["join-code-join"].isEnabled)
      try checkLayout(app, mode + " typed")
      capture("code-typed-" + mode)
      // The upright Remote may turn (gamepad modes stay landscape on phones): the panel and its
      // keys take the new shape together and keep the code.
      if mode == "remote" {
        let before = app.buttons["join-code-key-delete"].frame
        XCUIDevice.shared.orientation = .landscapeLeft
        wait { app.buttons["join-code-key-delete"].frame != before }
        wait { let back = app.buttons["join-code-back"].frame; return back.width > back.height }
        try checkLayout(app, "remote turned")
        XCTAssertEqual(cells(app).value as? String, "K 7 Q X 4 M")
        capture("code-turned-" + mode)
        XCUIDevice.shared.orientation = .portrait
        wait { let back = app.buttons["join-code-back"].frame; return back.width > back.height && back.minX >= 0 }
      }
      app.buttons["join-code-back"].tap()
      wait { !self.cells(app).exists }
      XCTAssertTrue(app.buttons["scanner-enter-code"].waitForExistence(timeout: 6), "BACK returns to the scanner")
      app.terminate()
    }
  }

  @MainActor func testEveryAnswerShowsItsWordsOnTheLCD() throws {
    try XCTSkipUnless(usesFixture, "start tests/join_code_fixture.py and pass TEST_RUNNER_JOIN_CODE_FIXTURE=1")
    for mode in ["gamepad", "remote"] {
      _ = try Data(contentsOf: URL(string: fixture + "/reset?mode=" + mode)!)
      let app = launch(mode)
      openEntry(app)
      let answers = [("ABCDEF", "CODE NOT FOUND. CHECK IT ON YOUR COMPUTER.", "not-found"), ("MANY23", "TOO MANY TRIES. WAIT A MINUTE.", "limited"),
        ("BRKN55", "CAN'T CHECK THE CODE RIGHT NOW. SCAN THE QR INSTEAD.", "unavailable")]
      for (code, words, name) in answers {
        type(app, code)
        app.buttons["join-code-join"].tap()
        wait { self.message(app) == words }
        XCTAssertTrue(cells(app).exists, "the code stays to compare with the computer")
        capture("code-\(name)-" + mode)
        clear(app)
        XCTAssertEqual(message(app), "TYPE THE CODE UNDER THE QR")
      }
      XCTAssertEqual(try fixtureState()["lookups"] as? [String], ["ABCDEF", "MANY23", "BRKN55"])
      app.terminate()
      // Offline: nothing answers where controller.plus should be.
      let offline = launch(mode, origin: "http://127.0.0.1:49621")
      openEntry(offline)
      type(offline, "K7QX4M")
      offline.buttons["join-code-join"].tap()
      wait { self.message(offline) == "NO INTERNET. SCAN THE QR INSTEAD." }
      capture("code-offline-" + mode)
      offline.terminate()
    }
  }

  @MainActor func testAFoundCodeJoinsExactlyLikeAScannedQR() throws {
    try XCTSkipUnless(usesFixture, "start tests/join_code_fixture.py and pass TEST_RUNNER_JOIN_CODE_FIXTURE=1")
    for mode in ["gamepad", "remote"] {
      _ = try Data(contentsOf: URL(string: fixture + "/reset?mode=" + mode)!)
      let app = launch(mode)
      openEntry(app)
      type(app, "k7q x4m")
      wait { (self.cells(app).value as? String) == "K 7 Q X 4 M" }
      XCTAssertEqual(try fixtureState()["joins"] as? Int, 0, "typing never joins")
      app.buttons["join-code-join"].tap()
      XCTAssertTrue(app.buttons[mode == "remote" ? "remote-center" : "dpad.up"].waitForExistence(timeout: 10))
      wait { (try? self.fixtureState()["joins"] as? Int) == 1 }
      let state = try fixtureState()
      XCTAssertEqual(state["lookups"] as? [String], ["K7QX4M"], "the code is asked for in capitals, without spaces")
      XCTAssertFalse(cells(app).exists); XCTAssertFalse(app.buttons["scanner-enter-code"].exists)
      capture("code-joined-" + mode)
      app.terminate()
    }
  }

  @MainActor func testThePairingMenuOpensTheSameEntry() throws {
    let app = launch("gamepad", screen: "none")
    // The home's glass says SCAN QR CODE; MENU holds Enter code as its second row.
    let menu = app.buttons["Controller options"]
    XCTAssertTrue(menu.waitForExistence(timeout: 8))
    menu.tap()
    let row = app.descendants(matching: .any).matching(identifier: "lcd-row").matching(NSPredicate(format: "label MATCHES '^2[.] Enter code.*'")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 8))
    XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "lcd-row").matching(NSPredicate(format: "label CONTAINS[c] 'paste'")).firstMatch.exists)
    // The first tap picks the row, the second presses it (as on every LCD menu).
    row.tap()
    wait { row.isSelected }
    capture("pairing-menu-enter-code-gamepad")
    row.tap()
    XCTAssertTrue(cells(app).waitForExistence(timeout: 8))
    wait { self.message(app) == "TYPE THE CODE UNDER THE QR" }
    try checkLayout(app, "menu")
    capture("code-from-menu-gamepad")
    app.buttons["join-code-back"].tap()
    wait { !self.cells(app).exists }
    XCTAssertTrue(row.waitForExistence(timeout: 6), "BACK returns to the controller's menu")
    app.terminate()
  }
}
