import XCTest
import UIKit

/// Local Debug CoreMotion injection. No host, browser, camera, sound or external app.
final class RemoteV2UITests: XCTestCase {
  @MainActor private func launch(_ state: String = "live", hand: String = "right", stick: Bool = false, buttons: Int = 2) -> XCUIApplication {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = .portrait
    let app = XCUIApplication()
    app.launchArguments = ["--capture","--initial-mode","remote","--screen","remote","--remote-v2-test",state,
      "-remote.hand",hand,"-remote.buttons",String(buttons),"-remote.stick",stick ? "YES" : "NO","-player-name","Player",
      "-press.sound","off","-feedback.sound","NO","-analytics.enabled","NO"]
    app.launch()
    XCTAssertTrue(app.buttons["remote-center"].waitForExistence(timeout:8))
    XCTAssertTrue(app.buttons["remote-motion"].exists)
    XCTAssertFalse(app.buttons["pairing-scan"].exists)
    return app
  }
  @MainActor private func capture(_ name: String) {
    let attachment = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
    attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
  }
  @MainActor private func glass(_ app: XCUIApplication) -> XCUIElement {
    app.descendants(matching:.any).matching(identifier:"remote-aim").firstMatch
  }
  private func quaternion(_ element: XCUIElement) throws -> [Double] {
    let value = try XCTUnwrap(element.value as? String), first = try XCTUnwrap(value.split(separator:";").first)
    let q = first.dropFirst(2).split(separator:",").compactMap { Double($0) }
    XCTAssertEqual(q.count,4); return q
  }
  private func heading(_ q: [Double]) -> Double {
    let f = [2*(q[0]*q[1]-q[3]*q[2]),1-2*(q[0]*q[0]+q[2]*q[2])]
    let g = [-2*(q[0]*q[2]+q[3]*q[1]),-2*(q[1]*q[2]-q[3]*q[0])]
    let v = hypot(f[0],f[1]) >= hypot(g[0],g[1]) ? f : g
    return atan2(v[0],v[1])
  }
  @MainActor func testLiveThreePagesTapAndHalfSecondHoldCenterAndLandscape() throws {
    let app = launch(); defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
    let motion = glass(app), center = app.buttons["remote-center"]
    XCTAssertTrue(motion.label.contains("PHONE 3D"))
    let original = motion.value as? String ?? ""
    let moved = XCTNSPredicateExpectation(predicate:NSPredicate(format:"value != %@",original),object:motion)
    XCTAssertEqual(XCTWaiter.wait(for:[moved],timeout:3),.completed)
    capture("native-live-phone")
    app.buttons["remote-view"].tap()
    XCTAssertTrue(motion.label.contains("TURN SPEED")); XCTAssertTrue(motion.label.contains("page 2 of 3"))
    XCTAssertTrue((motion.value as? String)?.contains("degrees per second") == true)
    capture("native-live-turn-speed")
    center.tap(); XCTAssertEqual(center.value as? String,"1")
    XCTAssertTrue(motion.label.contains("TURN SPEED"))
    XCTAssertLessThan(abs(heading(try quaternion(motion))),0.2)
    app.buttons["remote-view"].tap()
    XCTAssertTrue(motion.label.contains("ACCELERATION")); XCTAssertTrue(motion.label.contains("page 3 of 3"))
    capture("native-live-acceleration")
    center.press(forDuration:0.65)
    XCTAssertEqual(center.value as? String,"2","The hold fires once and suppresses release")
    XCTAssertLessThan(abs(heading(try quaternion(motion))),0.25)
    app.buttons["remote-view"].tap(); XCTAssertTrue(motion.label.contains("PHONE 3D"))
    capture("native-hold-centered")
    XCUIDevice.shared.orientation = .landscapeLeft
    let rotated = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in app.frame.width > app.frame.height },object:app)
    XCTAssertEqual(XCTWaiter.wait(for:[rotated],timeout:5),.completed)
    for id in ["remote-center","remote-view","remote-motion","remote-menu","face.south","face.east"] {
      let key = app.buttons[id]; XCTAssertTrue(key.isHittable); XCTAssertTrue(app.frame.contains(key.frame))
    }
    for _ in 0..<3 { capture("native-landscape-"+motion.label.components(separatedBy:",")[0]); app.buttons["remote-view"].tap() }
  }
  @MainActor func testMotionOffOnAndRetryShareTheSavedPreference() {
    let app = launch(); defer { app.terminate() }
    let motion = glass(app), key = app.buttons["remote-motion"]
    XCTAssertTrue(key.isSelected,"Gold MOTION is the live sensor indicator")
    app.buttons["remote-view"].tap()
    key.tap()
    XCTAssertTrue(motion.label.contains("MOTION OFF")); XCTAssertTrue(motion.label.contains("Tap MOTION to turn on"))
    XCTAssertTrue((motion.value as? String)?.hasPrefix("No sensor values") == true)
    XCTAssertFalse(key.isSelected)
    XCTAssertTrue(motion.label.contains("page 2 of 3")); capture("native-motion-turned-off")
    key.tap()
    let live = XCTNSPredicateExpectation(predicate:NSPredicate(format:"value BEGINSWITH 'q '"),object:motion)
    XCTAssertEqual(XCTWaiter.wait(for:[live],timeout:4),.completed)
    XCTAssertTrue(key.isSelected)
    XCTAssertTrue(motion.label.contains("page 2 of 3")); capture("native-motion-restarted")
    app.buttons["remote-menu"].tap()
    XCTAssertTrue(app.buttons["Controller options"].waitForExistence(timeout:5))
    XCTAssertGreaterThan(app.frame.height,app.frame.width,"MENU must preserve portrait")
    capture("native-portrait-menu")
    app.buttons["Controller options"].tap()
    XCTAssertTrue(app.buttons["remote-motion"].waitForExistence(timeout:5))
    XCTAssertTrue(glass(app).label.contains("page 2 of 3")); capture("native-portrait-menu-return")
  }
  @MainActor func testStickCutoutsKeepBothHandsAndButtonCountsUsableInBothOrientations() {
    defer { XCUIDevice.shared.orientation = .portrait }
    for hand in ["right","left"] { for buttons in [1,2] {
      let app = launch("unavailable",hand:hand,stick:true,buttons:buttons)
      defer { app.terminate() }
      for orientation in [UIDeviceOrientation.portrait,.landscapeLeft] {
        XCUIDevice.shared.orientation = orientation
        let rotated = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in
          (app.frame.width > app.frame.height) == (orientation == .landscapeLeft)
        },object:app)
        XCTAssertEqual(XCTWaiter.wait(for:[rotated],timeout:5),.completed)
        let stick = app.descendants(matching:.any).matching(identifier:"remote-stick").firstMatch
        let primary = app.buttons["face.south"], secondary = app.buttons["face.east"]
        XCTAssertEqual(secondary.exists,buttons == 2)
        for control in [stick,primary]+(buttons == 2 ? [secondary] : []) {
          XCTAssertTrue(control.isHittable); XCTAssertTrue(app.frame.contains(control.frame))
          XCTAssertGreaterThanOrEqual(control.frame.width,44)
        }
        if buttons == 2 {
          XCTAssertGreaterThan(primary.frame.width,secondary.frame.width*1.5)
          XCTAssertGreaterThan((primary.frame.midX-secondary.frame.midX)*(hand == "left" ? -1 : 1),0)
          XCTAssertGreaterThan(primary.frame.midY,secondary.frame.midY)
        }
        stick.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.15,
          thenDragTo:stick.coordinate(withNormalizedOffset:CGVector(dx:0.8,dy:0.5)))
        primary.tap(); XCTAssertEqual(primary.value as? String,"Released")
        if buttons == 2 { secondary.tap(); XCTAssertEqual(secondary.value as? String,"Released") }
        capture("native-cutout-\(hand)-\(buttons)-stick-\(orientation == .portrait ? "portrait" : "landscape")")
      }
    } }
  }
  @MainActor func testNoSensorDragCenterAndMenuKeepPageAndBothOrientations() {
    for hand in ["right","left"] {
      let app = launch("unavailable",hand:hand), motion = glass(app)
      XCTAssertTrue(motion.label.contains("NO MOTION SENSOR")); XCTAssertTrue(motion.label.contains("Drag here"))
      motion.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.15,
        thenDragTo:motion.coordinate(withNormalizedOffset:CGVector(dx:0.85,dy:0.7)))
      XCTAssertFalse((motion.value as? String)?.hasSuffix("0.00,0.00") == true)
      capture("native-no-sensor-drag-"+hand)
      app.buttons["remote-center"].tap()
      XCTAssertTrue((motion.value as? String)?.hasSuffix("0.00,0.00") == true)
      app.buttons["remote-view"].tap(); app.buttons["remote-view"].tap()
      XCTAssertTrue(motion.label.contains("page 3 of 3"))
      XCUIDevice.shared.orientation = .landscapeLeft
      let rotated = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in app.frame.width > app.frame.height },object:app)
      XCTAssertEqual(XCTWaiter.wait(for:[rotated],timeout:5),.completed)
      app.buttons["remote-menu"].tap()
      XCTAssertTrue(app.buttons["Controller options"].waitForExistence(timeout:5))
      XCTAssertGreaterThan(app.frame.width,app.frame.height); capture("native-landscape-menu-"+hand)
      app.buttons["Controller options"].tap()
      XCTAssertTrue(app.buttons["remote-center"].waitForExistence(timeout:5))
      XCTAssertTrue(glass(app).label.contains("page 3 of 3"))
      XCTAssertTrue((glass(app).value as? String)?.hasPrefix("No sensor values") == true)
      capture("native-landscape-menu-return-"+hand)
      app.terminate(); XCUIDevice.shared.orientation = .portrait
    }
  }
  @MainActor func testBlockedOffStartingAndStoppedHaveExplicitRecoveryAndPermanentMotionKey() {
    for state in ["denied","off","waiting","stale"] {
      let app = launch(state), motion = glass(app)
      let expected = ["denied":"Tap MOTION for settings","off":"Tap MOTION to turn on","waiting":"Move your phone","stale":"Tap MOTION to retry"][state]!
      XCTAssertTrue(motion.label.contains(expected))
      XCTAssertTrue((motion.value as? String)?.hasPrefix("No sensor values") == true)
      XCTAssertFalse(app.buttons["remote-motion"].isSelected)
      app.buttons["remote-center"].press(forDuration:0.6)
      XCTAssertEqual(app.buttons["remote-center"].value as? String,"1")
      XCTAssertTrue(app.buttons["remote-motion"].isHittable)
      capture("native-motion-"+state)
      if state == "stale" {
        app.buttons["remote-motion"].tap()
        let restarted = XCTNSPredicateExpectation(predicate:NSPredicate(format:"value BEGINSWITH 'q '"),object:motion)
        XCTAssertEqual(XCTWaiter.wait(for:[restarted],timeout:4),.completed)
        capture("native-motion-stale-retried")
      }
      app.terminate()
    }
  }
}
