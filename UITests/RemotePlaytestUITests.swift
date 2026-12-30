import XCTest

final class RemotePlaytestUITests: XCTestCase {
  private func request(_ path: String) throws -> [String:Any] {
    let data = try Data(contentsOf:URL(string:"http://127.0.0.1:49521/"+path)!)
    return try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
  }
  @MainActor func testFeedbackHintIsOnTheLCDAndFireCuesReachTheNativePlayer() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_REMOTE_MODE_FIXTURE"] == "1","Requires the local Node fixture")
    continueAfterFailure = false
    _ = try request("reset")
    XCUIDevice.shared.orientation = .portrait
    let app = XCUIApplication()
    app.launchArguments = ["--capture","--join","http://127.0.0.1:49521/#v=1&room=PLAYQA&token=local-playtest-placeholder-0000",
      "--initial-mode","remote","-orientation","device","-player-name","Player","-press.sound","off",
      "-remote.hand","right","-remote.buttons","2","-remote.stick","NO",
      "-analytics.enabled","NO"]
    app.launch(); defer { app.terminate() }
    XCTAssertTrue(app.buttons["remote-menu"].waitForExistence(timeout:10))
    let primary = app.buttons["face.south"].frame, secondary = app.buttons["face.east"].frame
    XCTAssertGreaterThan(primary.width,secondary.width*1.5)
    XCTAssertGreaterThan(primary.midX,secondary.midX); XCTAssertGreaterThan(primary.midY,secondary.midY)
    print("Playtest feedback: turning both channels off in MENU")
    app.buttons["remote-menu"].tap(); openMenuList(.feel,app)
    for title in ["Game rumble","Game sounds"] {
      let row = app.descendants(matching:.any).matching(identifier:"lcd-row").matching(NSPredicate(format:"label MATCHES %@","^[0-9]+[.] "+NSRegularExpression.escapedPattern(for:title)+".*")).firstMatch
      for _ in 0..<32 { if row.exists { break }; app.buttons["dpad.down"].tap() }
      XCTAssertTrue(row.exists,title)
      row.tap()
      if !row.label.uppercased().contains("OFF") { app.buttons["dpad.left"].tap() }
      XCTAssertTrue(row.label.uppercased().contains("OFF"),row.label)
    }
    app.buttons["Controller options"].tap(); app.buttons["Controller options"].tap()
    XCTAssertTrue(app.buttons["remote-menu"].waitForExistence(timeout:3))
    _ = try request("view?title=Racket%20Demo&feedback=rumble,sound")
    let warning = app.buttons["game-feedback-off"]
    XCTAssertTrue(warning.waitForExistence(timeout:5))
    XCTAssertTrue(warning.label.contains("RUMBLE IS OFF")); XCTAssertTrue(warning.label.contains("SOUND IS OFF"))
    let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot()); shot.name = "remote-feedback-off"; shot.lifetime = .keepAlways; add(shot)
    _ = try request("feedback?mode=rumble&id=playtest-fire")
    _ = try request("feedback?mode=cue&id=playtest-hit")
    let arrived = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in
      let events = (try? self.request("state")["events"] as? [[String:Any]]) ?? []
      let ids = events.compactMap { ($0["payload"] as? [String:Any])?["id"] as? String }
      return ids.contains("playtest-fire") && ids.contains("playtest-hit")
    },object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[arrived],timeout:5),.completed)
    XCTAssertTrue(warning.waitForNonExistence(timeout:10),"The warning must give the game its LCD back")
    _ = try request("view")
    XCTAssertFalse(warning.waitForExistence(timeout:1),"Readout updates must not repeat the same warning")
  }
}
