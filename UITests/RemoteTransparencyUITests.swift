import XCTest

/// A disposable loopback fixture on ports 49021/49022; enable with TEST_RUNNER_IOS_REMOTE_FIXTURE=1.
final class RemoteTransparencyUITests: XCTestCase {
  private let join = "http://127.0.0.1:49021/#v=1&room=LOCALQA&token=local-qa-placeholder-00000"
  private func request(_ path: String) throws -> [String: Any] {
    let url = URL(string: "http://127.0.0.1:49021/"+path)!
    return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
  }
  private func frames() throws -> [[String: Any]] { try request("state")["frames"] as? [[String: Any]] ?? [] }
  private func capture(_ name: String) {
    Thread.sleep(forTimeInterval:0.15)
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    Thread.sleep(forTimeInterval:0.15)
  }
  @MainActor private func launch(hand: String = "right", stick: Bool = false, buttons: String = "2") -> XCUIApplication {
    XCUIDevice.shared.orientation = .portrait
    let app = XCUIApplication()
    app.launchArguments = ["--capture", "--join", join, "-controller-mode", "remote", "-remote.hand", hand, "-remote.stick", stick ? "YES" : "NO", "-remote.buttons", buttons,
      "-player-name", "Player", "-press.sound", "off", "-feedback.sound", "NO", "-analytics.enabled", "NO"]
    app.launch()
    XCTAssertTrue(app.otherElements["remote-mode"].waitForExistence(timeout: 10))
    let welcome = app.buttons["welcome-back"]
    if welcome.exists {
      let status = app.buttons["connection-status"]
      let lcd = app.descendants(matching: .any).matching(identifier: "lcd").firstMatch
      if status.exists, lcd.exists {
        XCTAssertGreaterThanOrEqual(status.frame.minY, lcd.frame.maxY, "The welcome strip must not move the LCD under its status")
      }
      let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format:"exists == false"), object: welcome)
      XCTAssertEqual(XCTWaiter.wait(for:[gone],timeout:6),.completed)
    }
    return app
  }
  @MainActor func testLayoutsAndSingleButton() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_REMOTE_FIXTURE"] == "1", "Requires the loopback fixture")
    continueAfterFailure = false
    _ = try request("reset")
    for hand in ["right", "left"] { for stick in [false, true] {
      let app = launch(hand: hand, stick: stick)
      let a = app.buttons["face.south"], b = app.buttons["face.east"]
      XCTAssertTrue(a.exists); XCTAssertTrue(b.exists)
      XCTAssertEqual(app.otherElements["remote-stick"].exists || app.buttons["remote-stick"].exists, stick)
      XCTAssertGreaterThanOrEqual(a.frame.width, 44)
      XCTAssertTrue(app.frame.contains(a.frame)); XCTAssertTrue(app.frame.contains(b.frame))
      XCTAssertEqual(a.frame.midX > app.frame.midX, hand == "right")
      capture("remote-\(hand)-\(stick ? "stick" : "buttons")")
      app.terminate()
    } }
    let app = launch(buttons: "1")
    XCTAssertTrue(app.buttons["face.south"].exists); XCTAssertFalse(app.buttons["face.east"].exists)
    capture("remote-one-button"); app.terminate()
  }
  @MainActor func testTouchReleaseFallbackAimCenterMenuAndHostNotice() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_REMOTE_FIXTURE"] == "1", "Requires the loopback fixture")
    continueAfterFailure = false
    _ = try request("reset")
    let app = launch(stick: true)
    defer { app.terminate() }
    let a = app.buttons["face.south"]
    a.coordinate(withNormalizedOffset: CGVector(dx:0.5,dy:0.5)).press(forDuration:0.3,
      thenDragTo: a.coordinate(withNormalizedOffset: CGVector(dx:0.5,dy:-0.8)))
    var inputs = try frames().filter { $0["type"] as? String == "input" }
    XCTAssertTrue(inputs.contains { ($0["buttons"] as? [Double])?.first == 1 })
    XCTAssertEqual((inputs.last?["buttons"] as? [Double])?.first, 0)
    let stick = app.descendants(matching:.any).matching(identifier:"remote-stick").firstMatch
    stick.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.2,
      thenDragTo:stick.coordinate(withNormalizedOffset:CGVector(dx:0.85,dy:0.5)))
    inputs = try frames().filter { $0["type"] as? String == "input" }
    XCTAssertTrue(inputs.contains { ($0["axes"] as? [Double])?.first ?? 0 > 0.5 })
    XCTAssertEqual((inputs.last?["axes"] as? [Double])?.first, 0)
    let aim = app.descendants(matching:.any).matching(identifier:"remote-aim").firstMatch
    XCTAssertTrue(aim.exists)
    aim.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.2,
      thenDragTo:aim.coordinate(withNormalizedOffset:CGVector(dx:0.85,dy:0.7)))
    inputs = try frames().filter { $0["type"] as? String == "input" }
    XCTAssertTrue(inputs.contains { let axes = $0["axes"] as? [Double] ?? []; return axes.count == 4 && axes[2] > 0.5 && axes[3] > 0.2 })
    app.buttons["remote-center"].tap()
    XCTAssertTrue(try frames().contains { $0["event"] as? String == "remote-center" && ($0["payload"] as? [String:Any])?["t"] as? Double != nil })
    app.buttons["remote-menu"].tap()
    let mode = app.descendants(matching:.any).matching(identifier:"lcd-row").matching(NSPredicate(format:"label MATCHES '^[0-9]+[.] Shape.*'")).firstMatch
    XCTAssertTrue(mode.waitForExistence(timeout:5))
    openMenuList(.controls,app); capture("remote-settings")
    let hand = app.descendants(matching:.any).matching(identifier:"lcd-row").matching(NSPredicate(format:"label MATCHES '^[0-9]+[.] Hand.*'")).firstMatch
    XCTAssertTrue(hand.waitForExistence(timeout:3))
    app.buttons["Controller options"].tap(); app.buttons["Controller options"].tap()
    XCTAssertTrue(app.buttons["remote-center"].waitForExistence(timeout:5))
    _ = try request("stage?name=unknown-notice")
    let unknown = XCTNSPredicateExpectation(predicate: NSPredicate(format:"label CONTAINS 'X42'"), object: app.buttons["connection-status"])
    XCTAssertEqual(XCTWaiter.wait(for:[unknown],timeout:5),.completed)
    capture("notice-X42")
    _ = try request("stage?name=notice")
    let status = app.buttons["connection-status"]
    XCTAssertTrue(status.waitForExistence(timeout:5)); XCTAssertTrue(status.label.contains("D1"))
    capture("notice-D1")
    status.tap()
    XCTAssertTrue(app.textViews["connection-log"].waitForExistence(timeout:5))
    capture("connection-details")
    app.buttons["support-report"].tap()
    XCTAssertTrue(app.textViews["report-body"].waitForExistence(timeout:5))
    let report = app.textViews["report-body"].value as? String ?? ""
    XCTAssertTrue(report.contains("What happened?")); XCTAssertTrue(report.contains("Route:"))
    XCTAssertFalse(report.contains("local-qa-placeholder")); XCTAssertFalse(report.contains("local-fixture-resume"))
    let screenshot = app.buttons["report-screenshot"]
    XCTAssertTrue(screenshot.exists); XCTAssertEqual(screenshot.value as? String, "Off")
    capture("report-template")
    let copy = app.buttons["report-copy"]
    XCTAssertTrue(copy.waitForExistence(timeout:3)); copy.tap()
    XCTAssertTrue(app.staticTexts["REPORT COPIED"].waitForExistence(timeout:3))
    capture("report-copied")
  }
  @MainActor func testRepeatedDirectFailuresKeepLocalSteps() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_REMOTE_FIXTURE"] == "1", "Requires the loopback fixture")
    continueAfterFailure = false
    _ = try request("reset")
    let app = launch()
    defer { app.terminate(); _ = try? request("reset") }
    let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS[c] 'Same Wi-Fi'"), object: app.descendants(matching: .any).matching(identifier: "lcd").firstMatch)
    XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
    XCTAssertTrue(try frames().contains { ($0["capabilities"] as? [String])?.contains("input.remote") == true })
    _ = try request("refuse")
    let local = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'L2'"), object: app.buttons["connection-status"])
    XCTAssertEqual(XCTWaiter.wait(for: [local], timeout: 10), .completed)
    capture("actual-direct-unreachable-L2")
    app.buttons["connection-status"].tap()
    let log = app.textViews["connection-log"]
    XCTAssertTrue(log.waitForExistence(timeout: 5))
    XCTAssertTrue((log.value as? String ?? "").contains("attempt 2")); XCTAssertTrue((log.value as? String ?? "").contains("trying the direct connection"))
    XCTAssertFalse((log.value as? String ?? "").contains("N2"))
    capture("direct-retry-details")
  }
  @MainActor func testSlowConnectionIsVisibleWithTouchFallback() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_REMOTE_FIXTURE"] == "1", "Requires the loopback fixture")
    continueAfterFailure = false
    _ = try request("reset")
    _ = try request("stage?name=slow")
    let app = launch()
    defer { app.terminate(); _ = try? request("reset") }
    let slow = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'N4' AND label CONTAINS 'ping'"), object: app.buttons["connection-status"])
    XCTAssertEqual(XCTWaiter.wait(for: [slow], timeout: 10), .completed)
    capture("actual-slow-connection-N4")
  }
  @MainActor func testRealPinMismatchAndExpiredJoin() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_REMOTE_FIXTURE"] == "1", "Requires the loopback fixture")
    continueAfterFailure = false
    _ = try request("reset")
    let app = XCUIApplication()
    XCUIDevice.shared.orientation = .portrait
    app.launchArguments = ["--capture", "--join", "http://127.0.0.1:49021/#v=1&room=LOCALQA&token=local-qa-placeholder-00000&tlsPort=49022&pin="+String(repeating:"a",count:64), "-controller-mode", "remote", "-player-name", "Player", "-press.sound", "off", "-feedback.sound", "NO"]
    app.launch()
    let status = app.buttons["connection-status"]
    let mismatch = XCTNSPredicateExpectation(predicate: NSPredicate(format:"label CONTAINS 'L3'"), object: status)
    XCTAssertEqual(XCTWaiter.wait(for:[mismatch],timeout:12),.completed)
    capture("actual-pin-mismatch-L3"); app.terminate()
    _ = try request("stage?name=error:unauthorized")
    let joined = launch()
    let expired = XCTNSPredicateExpectation(predicate: NSPredicate(format:"label CONTAINS 'S3'"), object: joined.buttons["connection-status"])
    XCTAssertEqual(XCTWaiter.wait(for:[expired],timeout:6),.completed)
    capture("actual-expired-code-S3"); joined.terminate()
    _ = try request("reset")
  }
}
