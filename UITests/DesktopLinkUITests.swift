import XCTest

/// WEBSITE / APP and SHARE in the settings console and on the scanner. Each launch passes its
/// settings as arguments, so nothing is left stored; --record-desktop-link (debug builds) records
/// what the keys would open or share instead of leaving the app.
final class DesktopLinkUITests: XCTestCase {
  private let share = "shared: Turn your phone into a gamepad: get the free Controller+ desktop app at https://controller.plus/?ref=app-share"
  private let open = "opened: https://controller.plus/?ref=app-open"
  private func launch(_ extra: [String]) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["--capture", "--record-desktop-link", "-press.sound", "off", "-feedback.sound", "NO", "-analytics.enabled", "NO"] + extra
    app.launch(); return app
  }
  /// WEBSITE / APP stays in the app: the page Play on your computer. Its keys send the link on or open
  /// the site on this phone; SHARE sends the link at once.
  @MainActor private func check(_ app: XCUIApplication, website: XCUIElement, share key: XCUIElement) {
    let record = app.otherElements["desktop-link-record"]
    website.tap()
    XCTAssertTrue(app.buttons["computer-send"].waitForExistence(timeout: 4), "the page with the two steps"); XCTAssertTrue(app.buttons["computer-scan"].exists)
    XCTAssertFalse(record.exists, "nothing has left the app yet")
    app.buttons["computer-open"].tap()
    XCTAssertTrue(record.waitForExistence(timeout: 3)); XCTAssertEqual(record.value as? String, open)
    app.buttons["support-close"].tap()
    XCTAssertTrue(key.waitForExistence(timeout: 4)); key.tap()
    XCTAssertEqual(record.value as? String, share)
  }
  @MainActor func testTheLandscapeSettingsConsoleHasBothKeysAcrossFromGetPro() {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = launch(["-controller-mode", "gamepad", "--screen", "options"]); defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
    let website = app.buttons["website-app"], share = app.buttons["share-link"]
    XCTAssertTrue(website.waitForExistence(timeout: 8), "WEBSITE / APP is next to Get Pro in settings")
    XCTAssertTrue(share.exists && app.buttons["get-pro"].exists)
    XCTAssertLessThan(share.frame.maxX, app.buttons["get-pro"].frame.minX, "on the other side of the display")
    XCTAssertGreaterThan(share.frame.minX, website.frame.maxX, "SHARE right beside it")
    check(app, website: website, share: share)
  }
  @MainActor func testTheUprightRemoteSettingsHaveBothKeysUnderGetPro() {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = .portrait
    let app = launch(["-controller-mode", "remote"]); defer { app.terminate() }
    XCTAssertTrue(app.buttons["remote-menu"].waitForExistence(timeout: 10)); app.buttons["remote-menu"].tap()
    let website = app.buttons["website-app"], share = app.buttons["share-link"], pro = app.buttons["get-pro"]
    XCTAssertTrue(website.waitForExistence(timeout: 5) && share.exists && pro.exists, "both keys in the upright settings")
    XCTAssertGreaterThan(website.frame.minY, pro.frame.maxY, "the link row under Get Pro")
    XCTAssertGreaterThan(share.frame.minX, website.frame.maxX, "SHARE right beside WEBSITE / APP")
    check(app, website: website, share: share)
  }
  @MainActor func testTheScannerOffersThemOnlyWithoutASavedComputer() {
    continueAfterFailure = false
    for (saved, shown) in [("0", true), ("1", false)] {
      let app = launch(["-controller-mode", "gamepad", "--screen", "scanner", "--saved-computers", saved])
      XCTAssertTrue(app.buttons["Close scanner"].waitForExistence(timeout: 8))
      let website = app.buttons["scanner-website-app"], share = app.buttons["scanner-share-link"]
      if shown {
        XCTAssertTrue(website.waitForExistence(timeout: 3) && share.exists, "no computer yet: the scanner offers the website")
        check(app, website: website, share: share)
      } else {
        XCTAssertFalse(website.waitForExistence(timeout: 2), "with a saved computer the scanner keeps to scanning")
        XCTAssertFalse(share.exists)
      }
      app.terminate()
    }
  }
}
