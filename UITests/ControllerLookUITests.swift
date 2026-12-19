import XCTest
import UIKit

/// Local UI checks; never open Mail, a store, Settings or the downloads URL.
final class ControllerLookUITests: XCTestCase {
  @MainActor private func launch(_ extra: [String], portrait: Bool = true) -> XCUIApplication {
    if portrait { XCUIDevice.shared.orientation = .portrait }
    let app = XCUIApplication()
    app.launchArguments = ["--capture","-controller-mode","remote","-press.sound","off","-feedback.sound","NO","-analytics.enabled","NO"]+extra
    app.launch(); return app
  }
  private func capture(_ name: String) {
    let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
  }
  @MainActor private func landscape(_ app: XCUIApplication) {
    XCUIDevice.shared.orientation = .landscapeLeft
    let settled = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in
      let frame = app.windows.firstMatch.frame
      return frame.width > frame.height && frame.contains(app.buttons["support-up"].frame) && frame.contains(app.buttons["support-close"].frame)
    },object:app)
    XCTAssertEqual(XCTWaiter.wait(for:[settled],timeout:5),.completed)
  }
  @MainActor func testReportCopyEditingPhotoAndPhysicalScrollKeys() throws {
    continueAfterFailure = false
    let app = launch(["--screen","remote","--support-page","report"])
    defer { app.terminate() }
    let report = app.textViews["report-body"]
    XCTAssertTrue(report.waitForExistence(timeout:8))
    let original = report.value as? String ?? ""
    XCTAssertTrue(original.contains("What happened?")); XCTAssertTrue(original.contains("Route:"))
    XCTAssertEqual(app.buttons["report-screenshot"].value as? String,"Off")
    capture("report-controller")
    app.buttons["support-down"].tap(); capture("report-scrolled")
    app.buttons["report-screenshot"].tap()
    XCTAssertEqual(app.buttons["report-screenshot"].value as? String,"On")
    capture("report-photo-on")
    app.buttons["report-edit"].tap()
    XCTAssertTrue(app.buttons["report-edit-done"].waitForExistence(timeout:3))
    capture("report-keyboard")
    app.buttons["report-select-all"].tap()
    app.buttons["report-key-shift:"].tap()
    XCTAssertEqual(report.value as? String,original,"Shift must preserve selected text")
    app.buttons["report-key-shift:"].tap()
    app.buttons["report-key-char:q"].tap()
    XCTAssertEqual(report.value as? String,"q")
    app.buttons["report-key-char:a"].tap()
    XCTAssertEqual(report.value as? String,"qa")
    app.buttons["report-edit-done"].tap()
    app.buttons["report-copy"].tap()
    XCTAssertTrue(app.staticTexts["REPORT COPIED"].waitForExistence(timeout:3))
    XCTAssertFalse(app.alerts.element.exists)
    capture("report-copied")
    app.buttons["support-close"].tap()
    XCTAssertTrue(app.buttons["remote-menu"].waitForExistence(timeout:3))
  }
  @MainActor func testContactAndDetailsUseLCDsAndPhysicalKeysInBothOrientations() throws {
    continueAfterFailure = false
    let app = launch(["--screen","contact"])
    XCTAssertTrue(app.textViews["support-text"].waitForExistence(timeout:5))
    XCTAssertTrue(app.buttons["desktop-downloads"].isHittable)
    XCTAssertTrue(app.buttons["contact-copy"].isHittable)
    capture("contact-portrait")
    app.buttons["contact-copy"].tap()
    XCTAssertTrue(app.textViews.matching(NSPredicate(format:"value CONTAINS 'Email copied'")).firstMatch.exists)
    app.buttons["support-down"].tap(); capture("contact-scrolled")
    landscape(app)
    capture("contact-landscape")
    for id in ["support-up","support-down","desktop-downloads","contact-report","support-close"] {
      XCTAssertTrue(app.windows.firstMatch.frame.contains(app.buttons[id].frame),id)
    }
    app.terminate()
    let details = launch(["--screen","remote","--status-code","L3","--support-page","details"])
    defer { details.terminate() }
    let log = details.textViews["connection-log"]
    XCTAssertTrue(log.waitForExistence(timeout:5))
    XCTAssertTrue((log.value as? String ?? "").contains("L3"))
    XCTAssertTrue((log.value as? String ?? "").contains("192.168.1.20"))
    capture("connection-details-portrait")
    landscape(details)
    capture("connection-details-landscape")
    details.buttons["support-report"].tap()
    XCTAssertTrue(details.textViews["report-body"].waitForExistence(timeout:6))
    capture("report-from-details")
  }
  @MainActor func testReportAndKeyboardInLandscape() {
    let app = launch(["--screen","remote","--support-page","report"])
    defer { app.terminate() }
    XCTAssertTrue(app.textViews["report-body"].waitForExistence(timeout:6))
    landscape(app); capture("report-landscape")
    app.buttons["report-edit"].tap()
    XCTAssertTrue(app.buttons["report-edit-done"].waitForExistence(timeout:3))
    let area = app.windows.firstMatch.frame
    for id in ["report-key-char:q","report-key-char:p","report-edit-done","support-up","support-down"] {
      XCTAssertTrue(area.contains(app.buttons[id].frame),id)
    }
    capture("report-keyboard-landscape")
  }

  @MainActor func testRemoteTouchReleaseAimAndSettings() {
    for hand in ["right","left"] {
      let app = launch(["--screen","remote","-remote.hand",hand,"-remote.buttons","2","-remote.stick","YES"])
      XCTAssertTrue(app.buttons["remote-menu"].waitForExistence(timeout:5))
      for id in ["face.south","face.east"] {
        let key = app.buttons[id]
        key.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.2,thenDragTo:key.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:-0.8)))
        XCTAssertEqual(key.value as? String,"Released")
      }
      let stick = app.descendants(matching:.any).matching(identifier:"remote-stick").firstMatch
      stick.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.2,thenDragTo:stick.coordinate(withNormalizedOffset:CGVector(dx:0.85,dy:0.5)))
      let aim = app.descendants(matching:.any).matching(identifier:"remote-aim").firstMatch
      aim.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.2,thenDragTo:aim.coordinate(withNormalizedOffset:CGVector(dx:0.85,dy:0.7)))
      app.buttons["remote-center"].tap()
      capture("remote-"+hand+"-centered")
      if app.windows.firstMatch.frame.width > 700 {
        XCUIDevice.shared.orientation = .landscapeLeft
        let rotated = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in
          let frame = app.windows.firstMatch.frame
          return frame.width > frame.height && frame.contains(app.buttons["face.south"].frame)
        },object:app)
        XCTAssertEqual(XCTWaiter.wait(for:[rotated],timeout:5),.completed)
        capture("remote-"+hand+"-landscape")
      }
      app.buttons["remote-menu"].tap()
      let mode = app.descendants(matching:.any).matching(identifier:"lcd-row").matching(NSPredicate(format:"label MATCHES '^[0-9]+[.] Shape.*'")).firstMatch
      XCTAssertTrue(mode.waitForExistence(timeout:5))
      capture("remote-"+hand+"-settings-lcd")
      app.buttons["Controller options"].tap()
      XCTAssertTrue(app.buttons["remote-center"].waitForExistence(timeout:5))
      app.terminate()
    }
  }

  @MainActor func testRequiredUpdateNoticeUsesTheControllerPanel() {
    let app = launch(["--screen","remote","--support-page","update"])
    defer { app.terminate() }
    let notice = app.textViews["connection-log"]
    XCTAssertTrue(notice.waitForExistence(timeout:6))
    XCTAssertTrue((notice.value as? String ?? "").contains("Living room game needs Controller+ 2.0.0"))
    XCTAssertTrue(app.buttons["support-update"].exists)
    XCTAssertFalse(app.buttons["support-report"].exists)
    XCTAssertFalse(app.alerts.element.exists)
    capture("update-notice")
    landscape(app); capture("update-notice-landscape")
    app.buttons["support-close"].tap()
    XCTAssertTrue(app.buttons["remote-menu"].waitForExistence(timeout:5))
  }
  @MainActor func testWelcomeNoticeKeepsTheRemoteControlsClear() {
    let app = launch(["--screen","remote","--welcome-back","-remote.stick","YES"])
    defer { app.terminate() }
    XCTAssertTrue(app.buttons["welcome-back"].waitForExistence(timeout:4))
    capture("welcome-back")
    let frame = app.windows.firstMatch.frame
    for id in ["face.south","face.east","remote-menu","welcome-back"] { XCTAssertTrue(frame.contains(app.buttons[id].frame),id) }
    let gone = XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:app.buttons["welcome-back"])
    XCTAssertEqual(XCTWaiter.wait(for:[gone],timeout:10),.completed)
  }

  @MainActor func testTabletRemoteConfigurationsInLandscape() {
    guard UIDevice.current.userInterfaceIdiom == .pad else { return }
    XCUIDevice.shared.orientation = .landscapeLeft
    for hand in ["right","left"] { for buttons in ["1","2"] { for stick in ["NO","YES"] {
      let app = XCUIApplication()
      app.launchArguments = ["--capture","--screen","remote","-controller-mode","remote","-remote.hand",hand,"-remote.buttons",buttons,"-remote.stick",stick,"-press.sound","off","-feedback.sound","NO","-analytics.enabled","NO"]
      app.launch()
      XCTAssertTrue(app.buttons["remote-menu"].waitForExistence(timeout:5))
      let ready = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height },object:app)
      XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:5),.completed)
      let frame = app.windows.firstMatch.frame
      XCTAssertTrue(frame.contains(app.buttons["face.south"].frame))
      if buttons == "2" { XCTAssertTrue(frame.contains(app.buttons["face.east"].frame)) }
      capture("remote-tablet-"+hand+"-"+buttons+"-"+(stick == "YES" ? "stick" : "buttons")+"-landscape")
      app.terminate()
    } } }
  }

  @MainActor func testSettingsReferenceUsesLCDAndScrollKeys() {
    for mode in ["remote","gamepad"] {
      if mode == "gamepad" { XCUIDevice.shared.orientation = .landscapeLeft }
      let app = launch(["--screen","guide","--guide-page","6","-controller-mode",mode],portrait:mode == "remote")
      let text = app.textViews["settings-guide-text"]
      XCTAssertTrue(text.waitForExistence(timeout:6))
      XCTAssertTrue((text.value as? String ?? "").contains("Button vibration".uppercased()))
      XCTAssertTrue(app.buttons["settings-guide-down"].isEnabled)
      if mode == "gamepad" {
        let ready = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height },object:app)
        XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:5),.completed)
      }
      capture("settings-guide-"+(mode == "remote" ? "portrait" : "landscape"))
      app.buttons["settings-guide-down"].tap()
      XCTAssertTrue(app.buttons["settings-guide-up"].isEnabled)
      let frame = app.windows.firstMatch.frame
      for id in ["settings-guide-up","settings-guide-down","settings-guide-close"] { XCTAssertTrue(frame.contains(app.buttons[id].frame)) }
      app.buttons["settings-guide-close"].tap()
      let gone = XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:text)
      XCTAssertEqual(XCTWaiter.wait(for:[gone],timeout:3),.completed)
      app.terminate()
    }
  }

}
