import UIKit
import XCTest

/// F6 and F7 stay covered by native captures; typing a computer's code is JoinCodeUITests.
final class ControllerLookFixesUITests: XCTestCase {
  /// tests/controller_notice_fixture.py; TEST_RUNNER_IOS_NOTICE_BASE names another port.
  private let base = ProcessInfo.processInfo.environment["IOS_NOTICE_BASE"] ?? "http://127.0.0.1:49035/"
  override func setUpWithError() throws { continueAfterFailure = false }
  @MainActor private func launch(_ mode: String, _ screen: String) -> XCUIApplication {
    XCUIDevice.shared.orientation = mode == "remote" ? .portrait : .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--capture","--initial-mode",mode,"--screen",screen,"-controller-mode",mode,"-player-name","Ada","-press.sound","off","-feedback.sound","NO","-analytics.enabled","NO"]
    app.launch(); XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout:8))
    return app
  }
  private func capture(_ name: String) {
    guard UIPictures.wanted else { return }
    let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
    shot.name = name; shot.lifetime = .keepAlways; add(shot)
  }
  @MainActor private func wait(file: StaticString = #filePath, line: UInt = #line, _ predicate: @escaping () -> Bool) {
    waitUntil(8, file: file, line: line, predicate)
  }
  @MainActor func testEveryGuidePageUsesLCDsAndPhysicalKeysInBothOrientations() throws {
    let titles = ["Your phone is a controller.","Four controller modes.","Make it yours.","Play on your computer.","Play together.","Go Pro."]
    for mode in ["remote","gamepad"] {
      let app = launch(mode,"guide")
      for page in 0..<6 {
        let heading = app.textViews["guide-heading"], document = app.textViews["guide-text"]
        wait { (heading.value as? String) == titles[page] }
        // The page's keys inside the window once it has slid in, its text, no page dots and no
        // alert: read from one snapshot.
        var tree = try UITree(app)
        waitUntil(8, "\(mode) page \(page): every key inside the window") {
          if let window = tree.all(.window).first?.frame, ["guide-up","guide-down","guide-previous","guide-next","guide-close"].allSatisfy({ id in tree.first(id,.button).map { window.contains($0.frame) } ?? false }) { return true }
          if let next = try? UITree(app) { tree = next }
          return false
        }
        let text = tree.first("guide-text",.textView)
        XCTAssertNotNil(text); XCTAssertFalse((text?.value as? String ?? "").isEmpty)
        XCTAssertTrue(tree.all(.pageIndicator).isEmpty)
        XCTAssertTrue(tree.all(.alert).isEmpty); capture("guide-\(mode)-\(page)")
        if page == 1 {
          XCTAssertTrue((document.value as? String ?? "").contains("REMOTE"))
          for demo in ["gamepad","wheel","flight","remote"] {
            let key = app.buttons["guide-mode-"+demo]; key.tap()
            XCTAssertTrue(key.isSelected); capture("guide-demo-\(mode)-"+demo)
          }
          for _ in 0..<20 where app.buttons["guide-down"].isEnabled { app.buttons["guide-down"].tap() }
          XCTAssertFalse(app.buttons["guide-down"].isEnabled); capture("guide-modes-read-end-"+mode)
          if app.buttons["guide-up"].isEnabled {
            app.buttons["guide-up"].tap(); XCTAssertTrue(app.buttons["guide-down"].isEnabled)
          }
        }
        app.buttons["guide-next"].tap()
      }
      XCTAssertTrue(app.textViews["settings-guide-text"].waitForExistence(timeout:6)); capture("guide-\(mode)-6")
      app.buttons["settings-guide-close"].tap()
      XCTAssertFalse(app.textViews["settings-guide-text"].exists)
      app.terminate()
    }
  }
  @MainActor func testGuideBackCloseAndScanArePhysicalActions() {
    let app = launch("remote","guide")
    XCTAssertTrue(app.buttons["guide-next"].waitForExistence(timeout:6))
    XCTAssertFalse(app.buttons["guide-previous"].isEnabled)
    app.buttons["guide-next"].tap()
    wait { (app.textViews["guide-heading"].value as? String) == "Four controller modes." }
    app.buttons["guide-previous"].tap()
    wait { (app.textViews["guide-heading"].value as? String) == "Your phone is a controller." }
    app.buttons["SCAN QR"].firstMatch.tap()
    XCTAssertTrue(app.buttons["Close scanner"].waitForExistence(timeout:6))
    app.buttons["Close scanner"].tap(); app.terminate()
    let close = launch("remote","guide")
    close.buttons["guide-close"].tap()
    XCTAssertFalse(close.textViews["guide-text"].exists); close.terminate()
  }
  @MainActor func testRemoteCenterAndMotionStayOnFaceAndDisconnectLivesInMenu() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_NOTICE_FIXTURE"] == "1")
    let orientations: [UIDeviceOrientation] = UIDevice.current.userInterfaceIdiom == .pad ? [.portrait,.landscapeLeft] : [.portrait]
    for hand in ["right","left"] { for orientation in orientations {
      _ = try Data(contentsOf:URL(string:base+"reset?mode=remote")!)
      let app = XCUIApplication(); XCUIDevice.shared.orientation = orientation
      app.launchArguments = ["--capture","--initial-mode","remote","--join",base+"#v=1&room=LOOKSLOT&token=local-look-fix-placeholder","-player-name","Ada","-remote.hand",hand,"-remote.buttons","2","-remote.stick","YES","-press.sound","off","-feedback.sound","NO","-analytics.enabled","NO"]
      app.launch(); XCTAssertTrue(app.buttons["remote-center"].waitForExistence(timeout:8))
      let ids = ["remote-center","remote-menu","remote-view","remote-motion","remote-aim","face.south","face.east","remote-stick"]
      XCTAssertFalse(app.buttons["pairing-scan"].exists)
      let frame = Dictionary(uniqueKeysWithValues:ids.map { ($0,app.descendants(matching:.any).matching(identifier:$0).firstMatch.frame) })
      let suffix = hand+(orientation == .portrait ? "-portrait" : "-landscape")
      capture("remote-ready-"+suffix)
      _ = try Data(contentsOf:URL(string:base+"action?name=host-off")!)
      let lcd = app.descendants(matching:.any).matching(identifier:"lcd").firstMatch
      wait { (lcd.value as? String ?? "").contains("G2") }
      XCTAssertTrue(app.buttons["remote-motion"].exists)
      XCTAssertFalse(app.buttons["remote-disconnect"].exists)
      XCTAssertTrue(app.buttons["remote-center"].exists)
      for id in ids { XCTAssertEqual(app.descendants(matching:.any).matching(identifier:id).firstMatch.frame,frame[id]) }
      capture("remote-game-gone-"+suffix)
      app.buttons["remote-menu"].tap()
      let disconnect = app.descendants(matching:.any).matching(identifier:"lcd-row").matching(NSPredicate(format:"label MATCHES '^[0-9]+[.] Disconnect.*'")).firstMatch
      XCTAssertTrue(disconnect.waitForExistence(timeout:5))
      capture("remote-menu-disconnect-"+suffix)
      app.buttons["Controller options"].tap()
      XCTAssertTrue(app.buttons["remote-center"].waitForExistence(timeout:5))
      _ = try Data(contentsOf:URL(string:base+"action?name=host-on")!)
      XCTAssertTrue(app.buttons["remote-center"].waitForExistence(timeout:6)); XCTAssertFalse(disconnect.exists)
      for id in ids { XCTAssertEqual(app.descendants(matching:.any).matching(identifier:id).firstMatch.frame,frame[id]) }
      capture("remote-returned-"+suffix); app.terminate()
    } }
  }
}
