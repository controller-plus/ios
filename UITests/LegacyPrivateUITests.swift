import UIKit
import XCTest

/// Native fallback controllers over a real loopback socket.
final class LegacyPrivateUITests: XCTestCase {
  private let base = "http://127.0.0.1:49045/"
  override func setUpWithError() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_INTEGRATION_FIXTURE"] == "1","Run the local integration fixture")
    continueAfterFailure = false
  }
  private func request(_ path: String) throws -> [String: Any] {
    try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:URL(string:base+path)!)) as? [String: Any])
  }
  @MainActor private func wait(_ predicate: @escaping () -> Bool) {
    let expectation = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in predicate() },object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[expectation],timeout:8),.completed)
  }
  @MainActor private func launch(_ mode: String, portrait: Bool) throws -> XCUIApplication {
    _ = try request("reset?mode="+mode)
    XCUIDevice.shared.orientation = portrait ? .portrait : .landscapeLeft
    let app = XCUIApplication(), initial = portrait ? "remote" : "gamepad"
    app.launchArguments = ["--capture","--initial-mode",initial,"--join",base+"#v=1&room=LEGACY&token=local-integration-review-token",
      "-controller-mode",initial,"-orientation","device","-player-name","Ada","-press.sound","off","-feedback.sound","NO","-analytics.enabled","NO"]
    app.launch(); addTeardownBlock { app.terminate() }
    XCTAssertTrue(app.buttons["surface.menu"].waitForExistence(timeout:10))
    wait { portrait == (app.windows.firstMatch.frame.height > app.windows.firstMatch.frame.width) }
    wait { !app.buttons["welcome-back"].exists }
    XCTAssertEqual(app.scrollViews.count,0); XCTAssertEqual(app.textFields.count,0); XCTAssertEqual(app.keyboards.count,0)
    return app
  }
  private func capture(_ name: String) {
    let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
  }
  private func events() throws -> [[String: Any]] {
    (try request("state")["frames"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "event" }
  }
  @MainActor private func assertOnScreen(_ app: XCUIApplication, _ ids: [String]) {
    for id in ids {
      let element = app.descendants(matching:.any).matching(identifier:id).firstMatch
      XCTAssertTrue(element.exists,id); XCTAssertTrue(app.windows.firstMatch.frame.contains(element.frame),id+" "+element.frame.debugDescription)
    }
  }
  @MainActor func testLongRoleNamesFitAndPrivateActionsWaitForAFreshViewAfterGameLoss() throws {
    for portrait in [true,false] {
      let app = try launch("legacy-role",portrait:portrait), suffix = portrait ? "portrait" : "landscape"
      let keys = (0..<3).map { "surface.key.choice-\($0)" }
      assertOnScreen(app,keys)
      XCTAssertEqual(app.buttons[keys[0]].label,"MMMMWWWWMMMMWWWWMMMMWWWW")
      capture("legacy-role-"+suffix)
      app.buttons[keys[2]].tap()
      wait { ((try? self.events()) ?? []).contains { $0["event"] as? String == "choose" && ($0["payload"] as? [String: Any])?["target"] as? String == "p4" } }
      _ = try request("action?name=host-off")
      let notice = app.buttons.matching(NSPredicate(format:"identifier == 'connection-status' AND label CONTAINS 'G2'")).firstMatch
      XCTAssertTrue(notice.waitForExistence(timeout:5)); XCTAssertFalse(app.buttons[keys[2]].isEnabled)
      let count = try events().count
      app.buttons[keys[2]].coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
      XCTAssertEqual(try events().count,count); capture("legacy-role-game-gone-"+suffix)
      _ = try request("action?name=host-on")
      XCTAssertTrue(notice.waitForNonExistence(timeout:5)); XCTAssertFalse(app.buttons[keys[2]].isEnabled)
      _ = try request("action?name=view&mode=legacy-role")
      wait { app.buttons[keys[2]].isEnabled }
      capture("legacy-role-fresh-"+suffix); app.terminate()
    }
  }
  @MainActor func testLegacyDrawingAndBundledKeyboardSendTheirOriginalGameEvents() throws {
    for portrait in [true,false] {
      let suffix = portrait ? "portrait" : "landscape"
      let artist = try launch("legacy-artist",portrait:portrait)
      assertOnScreen(artist,["surface.paper","surface.key.ink-1","surface.key.clear"])
      artist.buttons["surface.key.ink-1"].tap()
      let paper = artist.otherElements["surface.paper"]
      paper.coordinate(withNormalizedOffset:CGVector(dx:0.2,dy:0.3)).press(forDuration:0.1,thenDragTo:paper.coordinate(withNormalizedOffset:CGVector(dx:0.7,dy:0.6)))
      wait { ((try? self.events()) ?? []).contains { $0["event"] as? String == "stroke" && ($0["payload"] as? [String: Any])?["color"] as? String == "#e7604e" } }
      capture("legacy-artist-drawn-"+suffix)
      artist.buttons["surface.key.clear"].tap()
      wait { ((try? self.events()) ?? []).contains { $0["event"] as? String == "clear" } }
      artist.terminate()
      let guess = try launch("legacy-guess",portrait:portrait)
      assertOnScreen(guess,["surface.paper","surface.board.char:q","surface.board.enter:"])
      guess.buttons["surface.board.char:q"].tap(); capture("legacy-guess-typed-"+suffix)
      guess.buttons["surface.board.enter:"].tap()
      wait { ((try? self.events()) ?? []).contains { $0["event"] as? String == "guess" && ($0["payload"] as? [String: Any])?["text"] as? String == "q" } }
      XCTAssertEqual(guess.keyboards.count,0); guess.terminate()
    }
  }
  @MainActor func testLegacyKeypadAndPulseKeepPhysicalKeysAndReleaseInput() throws {
    for portrait in [true,false] {
      let suffix = portrait ? "portrait" : "landscape"
      let keypad = try launch("legacy-keypad",portrait:portrait)
      assertOnScreen(keypad,["surface.key.dial-2","surface.key.digit-7","surface.key.open"])
      keypad.buttons["surface.key.dial-2"].tap(); keypad.buttons["surface.key.digit-7"].tap(); keypad.buttons["surface.key.open"].tap()
      wait { ((try? self.events()) ?? []).contains { $0["event"] as? String == "dial" && ($0["payload"] as? [String: Any])?["index"] as? Int == 2 && ($0["payload"] as? [String: Any])?["value"] as? Int == 7 } }
      XCTAssertTrue(try events().contains { $0["event"] as? String == "submit" })
      capture("legacy-keypad-"+suffix); keypad.terminate()
      let sync = try launch("legacy-sync",portrait:portrait)
      assertOnScreen(sync,["surface.key.pulse"]); sync.buttons["surface.key.pulse"].press(forDuration:0.6)
      let frames = try request("state")["frames"] as? [[String: Any]] ?? []
      XCTAssertTrue(frames.contains { ($0["buttons"] as? [Double])?.first == 1 })
      XCTAssertEqual((frames.last { $0["type"] as? String == "input" }?["buttons"] as? [Double])?.first,0)
      capture("legacy-sync-"+suffix); sync.terminate()
    }
  }
  @MainActor func testApprovalErrorDisablesAPrivateControllerBeforeItsNextTouch() throws {
    let app = try launch("legacy-sync",portrait:true)
    _ = try request("action?name=approval-error")
    let issue = app.buttons.matching(NSPredicate(format:"identifier == 'connection-status' AND label CONTAINS 'J1'")).firstMatch
    XCTAssertTrue(issue.waitForExistence(timeout:5)); XCTAssertFalse(app.buttons["surface.key.pulse"].isEnabled)
    let before = try request("state")["frames"] as? [[String: Any]] ?? []
    app.buttons["surface.key.pulse"].coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
    let after = try request("state")["frames"] as? [[String: Any]] ?? []
    XCTAssertEqual(after.filter { ($0["buttons"] as? [Double])?.first == 1 }.count,before.filter { ($0["buttons"] as? [Double])?.first == 1 }.count)
  }
  @MainActor func testPortraitLCDKeepsLongNamesProportional() throws {
    let app = try launch("paused-name",portrait:true)
    capture("portrait-name-native")
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"value CONTAINS 'MMMMWWWWMMMMWWWWMMMMWWWW'")).firstMatch.exists)
  }
}
