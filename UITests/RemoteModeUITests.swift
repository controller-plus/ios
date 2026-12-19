import XCTest

/// Real session event frames against the disposable Node loopback host.
final class RemoteModeUITests: XCTestCase {
  private func request(_ path: String) throws -> [String:Any] {
    let data = try Data(contentsOf:URL(string:"http://127.0.0.1:49521/"+path)!)
    return try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
  }
  private func modes() throws -> [String] {
    (try request("state")["events"] as? [[String:Any]] ?? []).compactMap { ($0["payload"] as? [String:Any])?["mode"] as? String }
  }
  private func expect(_ expected: [String], timeout: TimeInterval = 8) {
    let until = Date().addingTimeInterval(timeout)
    while Date() < until {
      if (try? modes()) == expected { return }
      Thread.sleep(forTimeInterval:0.1)
    }
    XCTAssertEqual(try modes(),expected)
  }
  @MainActor func testMenuGameAndReconnectReportEachModeOnce() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_REMOTE_MODE_FIXTURE"] == "1","Requires the local Node fixture")
    continueAfterFailure = false
    _ = try request("reset")
    let app = XCUIApplication(); XCUIDevice.shared.orientation = .portrait
    app.launchArguments = ["--capture","--join","http://127.0.0.1:49521/#v=1&room=MODEQA&token=local-mode-placeholder-00000",
      "--initial-mode","gamepad","-orientation","device","-player-name","Player",
      "-press.sound","off","-feedback.sound","NO","-analytics.enabled","NO"]
    app.launch(); defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
    XCTAssertTrue(app.buttons["remote-menu"].waitForExistence(timeout:10)); expect(["remote"])
    app.buttons["remote-menu"].tap()
    let row = app.descendants(matching:.any).matching(identifier:"lcd-row").matching(NSPredicate(format:"label MATCHES '^[0-9]+[.] Shape.*'")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout:5)); row.tap(); app.buttons["dpad.right"].tap()
    expect(["remote","gamepad"])
    _ = try request("view"); Thread.sleep(forTimeInterval:0.4); XCTAssertEqual(try modes(),["remote","gamepad"])
    app.buttons["Controller options"].tap()
    _ = try request("view?preferred=flight"); expect(["remote","gamepad","flight"])
    _ = try request("drop"); expect(["remote","gamepad","flight","flight"],timeout:15)
    XCTAssertEqual(try request("state")["joins"] as? Int,2)
    _ = try request("view"); Thread.sleep(forTimeInterval:0.4)
    XCTAssertEqual(try modes(),["remote","gamepad","flight","flight"])
    let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot()); shot.name = "mode-flight-after-rejoin"; shot.lifetime = .keepAlways; add(shot)
  }
}
