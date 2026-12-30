import XCTest
import UIKit

/// The real app: choosing "Shapes (PlayStation style)" in the LCD menu, the keys that then accept
/// and go back, the names VoiceOver speaks, and the same choice on the wheel, the flight stick
/// and the Remote.
final class ShapesUITests: XCTestCase {
  @MainActor private func launch(_ screen: String, portrait: Bool = false) -> XCUIApplication {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = portrait ? .portrait : .landscapeLeft
    let app = XCUIApplication()
    // No -controller-labels argument: the choice must be the one the app itself stored. The
    // layout is set for this launch only: another test can leave Two buttons stored, and this
    // pad needs its four face keys.
    app.launchArguments = ["--capture", "--screen", screen, "-controller.layout", "full", "-analytics.enabled", "NO", "-press.sound", "off", "-feedback.sound", "NO"]
    app.launch()
    return app
  }
  @MainActor private func row(_ name: String, _ app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: "lcd-row")
      .matching(NSPredicate(format: "label MATCHES %@", "^[0-9]+[.] " + NSRegularExpression.escapedPattern(for: name) + "(?:,.*)?$")).firstMatch
  }
  @MainActor private func select(_ name: String, _ app: XCUIApplication) {
    for _ in 0..<64 where !row(name, app).exists { app.buttons["dpad.down"].tap() }
    XCTAssertTrue(row(name, app).exists, name)
    if !row(name, app).isSelected { row(name, app).tap() }
  }
  @MainActor private func key(_ id: String, _ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }
  private func capture(_ name: String) {
    guard UIPictures.wanted else { return }
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
  }
  /// Opens the menu and turns Button letters until it reads `wanted`.
  @MainActor private func choose(_ wanted: String, _ app: XCUIApplication) {
    let menu = key("Controller options", app)
    XCTAssertTrue(menu.waitForExistence(timeout: 10)); menu.tap(); openMenuList(.controls, app)
    select("Button letters", app)
    for _ in 0..<4 where !row("Button letters", app).label.contains(wanted) { app.buttons["dpad.right"].tap() }
    XCTAssertTrue(row("Button letters", app).label.contains(wanted), row("Button letters", app).label)
  }

  /// Set once the test has put Follow the game back itself.
  private var restored = false
  @MainActor func testChoosingShapesChangesTheKeysTheirNamesAndEveryController() throws {
    var app = launch("pad")
    restored = false
    addTeardownBlock { @MainActor in
      // Leave the simulator as it was found: Follow the game. The test's last launch does it;
      // this is for a run that stopped before then.
      guard !self.restored else { return }
      let restore = self.launch("pad")
      self.choose("Follow the game", restore)
      restore.terminate()
    }
    choose("Shapes (PlayStation style)", app)
    // In the menu the console's two keys are the green OK key and the red Back key, whatever the
    // buttons show in a game (Kaan, 18 Dec 2026); with shapes, OK is the bottom one, where Cross is.
    XCTAssertEqual(key("face.south", app).label, "OK"); XCTAssertEqual(key("face.east", app).label, "Back")
    capture("ios-settings-shapes")
    // OK, the bottom key, opens a row; Back, the right key, goes back: from Controls to the first page.
    key("face.east", app).tap()
    // Without a saved computer, or during a game, My computers stands in Help and more.
    openMenuList(.help, app)
    select("My computers", app)
    key("face.south", app).tap()
    XCTAssertTrue(row("Scan a new one", app).waitForExistence(timeout: 4), "OK accepts")
    capture("ios-menu-ok-opened")
    key("face.east", app).tap()
    XCTAssertTrue(row("Scan a new one", app).waitForNonExistence(timeout: 2), "Back goes back")
    // Back returns to the row it came from (since 1.21.0), then to the first page, and Back there closes the menu.
    XCTAssertTrue(row("My computers", app).waitForExistence(timeout: 4), "Back returns to the list")
    key("face.east", app).tap()
    XCTAssertTrue(row("Help and more", app).waitForExistence(timeout: 4), "then to the first page")
    key("face.east", app).tap()
    XCTAssertTrue(key("face.north", app).waitForExistence(timeout: 4), "Back on the controller")
    // The gamepad: four shapes, each spoken by name.
    XCTAssertEqual(["face.north", "face.east", "face.south", "face.west"].map { key($0, app).label }, ["Triangle", "Circle", "Cross", "Square"])
    capture("ios-gamepad-shapes")
    app.terminate()
    // The choice is the phone's: every launch below reads the one it stored.
    // The wheel's four keys.
    app = launch("wheel")
    XCTAssertTrue(key("wheel.button0", app).waitForExistence(timeout: 10))
    XCTAssertEqual((0..<4).map { key("wheel.button\($0)", app).label }, ["Cross", "Circle", "Square", "Triangle"])
    capture("ios-wheel-shapes")
    app.terminate()
    // The flight stick: FIRE keeps its word; the other three are shapes.
    app = launch("flight")
    XCTAssertTrue(key("flight.fire", app).waitForExistence(timeout: 10))
    XCTAssertEqual(key("flight.fire", app).label, "Fire")
    XCTAssertEqual((1..<4).map { key("flight.button\($0)", app).label }, ["Circle", "Square", "Triangle"])
    capture("ios-flight-shapes")
    app.terminate()
    // The Remote: its A and B keys are Cross and Circle.
    app = launch("remote", portrait: true)
    XCTAssertTrue(key("face.south", app).waitForExistence(timeout: 10))
    XCTAssertEqual(key("face.south", app).label, "Cross"); XCTAssertEqual(key("face.east", app).label, "Circle")
    capture("ios-remote-shapes")
    app.terminate()
    // The gamepad after a relaunch, then Follow the game again, as the simulator was found.
    app = launch("pad")
    XCTAssertTrue(key("face.south", app).waitForExistence(timeout: 10))
    XCTAssertEqual(key("face.south", app).label, "Cross")
    choose("Follow the game", app); restored = true
    app.terminate()
  }

  /// Pictures of the running app with Shapes chosen, in three finishes: the D-pad and two-stick
  /// gamepads, the wheel and the flight stick in landscape, the Remote in portrait and landscape.
  /// The D-pad pad is also taken with letters, to compare the weight of shapes and letters.
  /// The choice is passed for this launch only, so nothing is stored. Pictures for a person to
  /// look at (TEST_RUNNER_TEST_PICTURES=1): the names it reads are checked by the test above and
  /// by ShapesTests.
  @MainActor func testPicturesOfShapesInThreeFinishes() throws {
    guard ProcessInfo.processInfo.environment["TEST_PICTURES"] == "1" else { throw XCTSkip("Takes pictures only: set TEST_RUNNER_TEST_PICTURES=1") }
    continueAfterFailure = false
    func open(_ screen: String, _ finish: String, portrait: Bool = false, labels: String = "playstation", extra: [String] = []) -> XCUIApplication {
      XCUIDevice.shared.orientation = portrait ? .portrait : .landscapeLeft
      let app = XCUIApplication()
      app.launchArguments = ["--capture", "--screen", screen, "--skin", finish, "-controller-labels", labels, "-controller-effects", "YES",
        "-analytics.enabled", "NO", "-press.sound", "off", "-feedback.sound", "NO"] + extra
      app.launch()
      return app
    }
    func shoot(_ app: XCUIApplication, _ wait: String, _ name: String) {
      XCTAssertTrue(key(wait, app).waitForExistence(timeout: 10), name)
      // Let the screen settle after the launch animation.
      Thread.sleep(forTimeInterval: 1.5)
      capture(name)
      app.terminate()
    }
    for finish in ["classic", "cobalt", "neon"] {
      var app = open("pad", finish, extra: ["-controller.layout", "classic"])
      XCTAssertTrue(key("face.south", app).waitForExistence(timeout: 10))
      XCTAssertEqual(["face.north", "face.east", "face.south", "face.west"].map { key($0, app).label }, ["Triangle", "Circle", "Cross", "Square"])
      shoot(app, "face.south", "pad-dpad-\(finish)-landscape")
      app = open("pad", finish, extra: ["-controller.layout", "full", "--complete"])
      shoot(app, "face.south", "pad-full-\(finish)-landscape")
      app = open("wheel", finish)
      shoot(app, "wheel.button0", "wheel-\(finish)-landscape")
      app = open("flight", finish)
      shoot(app, "flight.button1", "flight-\(finish)-landscape")
      app = open("remote", finish, portrait: true)
      XCTAssertTrue(key("face.south", app).waitForExistence(timeout: 10))
      XCTAssertEqual(key("face.south", app).label, "Cross"); XCTAssertEqual(key("face.east", app).label, "Circle")
      shoot(app, "face.south", "remote-\(finish)-portrait")
      app = open("remote", finish, portrait: true, labels: "standard")
      XCTAssertTrue(key("face.south", app).waitForExistence(timeout: 10))
      XCTAssertEqual(key("face.south", app).label, "A"); XCTAssertEqual(key("face.east", app).label, "B")
      shoot(app, "face.south", "remote-\(finish)-letters-portrait")
      app = open("remote", finish)
      shoot(app, "face.south", "remote-\(finish)-landscape")
      app = open("pad", finish, labels: "standard", extra: ["-controller.layout", "classic"])
      XCTAssertTrue(key("face.south", app).waitForExistence(timeout: 10))
      XCTAssertEqual(key("face.south", app).label, "Button A")
      shoot(app, "face.south", "pad-dpad-\(finish)-letters-landscape")
    }
    XCUIDevice.shared.orientation = .landscapeLeft
  }
}
