import UIKit
import XCTest

/// Native regression evidence for R1/R2/R3/R4/R6, using the loopback fixture only.
final class ControllerLookPolishUITests: XCTestCase {
  /// tests/controller_notice_fixture.py; TEST_RUNNER_IOS_NOTICE_BASE names another port.
  private let base = ProcessInfo.processInfo.environment["IOS_NOTICE_BASE"] ?? "http://127.0.0.1:49035/"
  override func setUpWithError() throws { continueAfterFailure = false }
  private func request(_ path: String) throws -> [String:Any] {
    try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:URL(string:base+path)!)) as? [String:Any])
  }
  @MainActor private func wait(_ predicate: @escaping () -> Bool, timeout: TimeInterval = 8) {
    let ready = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in predicate() },object:nil)
    let result = XCTWaiter.wait(for:[ready],timeout:timeout)
    if result != .completed {
      let hierarchy = XCTAttachment(string:XCUIApplication().debugDescription)
      hierarchy.name = "Failure-hierarchy"; hierarchy.lifetime = .keepAlways; add(hierarchy)
      capture("Failure-screen")
    }
    XCTAssertEqual(result,.completed)
  }
  @MainActor private func launch(_ screen: String, portrait: Bool) throws -> XCUIApplication {
    // Remote permits both phone orientations; gamepad intentionally stays landscape.
    // Use it for Pro's rotation checks so the controller policy does not block the test.
    let mode = screen == "wheel" ? "wheel" : (portrait || screen == "pro") ? "remote" : "gamepad"
    XCUIDevice.shared.orientation = portrait ? .portrait : .landscapeLeft
    let app = XCUIApplication()
    var args = ["--capture","--initial-mode",mode,"-controller-mode",mode,"-orientation","device","-player-name","Ada","-press.sound","off","-feedback.sound","NO","-analytics.enabled","NO"]
    if ["desktop","ink-heist","signal-vault","wheel"].contains(screen) {
      try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_NOTICE_FIXTURE"] == "1")
      _ = try request("reset?mode="+screen)
      args += ["--join",base+"#v=1&room=POLISH&token=local-polish-placeholder"]
    } else if screen == "pro" { args += ["--screen","pro","--fake-price","fixture"] }
    else { args += ["--screen","remote","--support-page","report"] }
    app.launchArguments = args; app.launch()
    XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout:8)); return app
  }
  private func capture(_ name: String) {
    let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
  }
  @MainActor private func assertOnScreen(_ app: XCUIApplication, _ ids: [String]) {
    let frame = app.windows.firstMatch.frame
    for id in ids {
      let part = app.descendants(matching:.any).matching(identifier:id).firstMatch
      XCTAssertTrue(part.exists,id); XCTAssertTrue(frame.contains(part.frame),id+" "+part.frame.debugDescription)
    }
  }
  @MainActor func testDesktopFitsWithoutFormsAndSendsComputerActions() throws {
    for portrait in [true,false] {
      let app = try launch("desktop",portrait:portrait); defer { app.terminate() }
      let ids = ["surface.trackpad","surface.key.desktop-type","surface.key.desktop-enter","surface.key.desktop-play","surface.key.desktop-mute","surface.key.desktop-pad","surface.menu"]
      XCTAssertTrue(app.buttons["surface.key.desktop-pad"].waitForExistence(timeout:8))
      XCTAssertEqual(app.scrollViews.count,0); XCTAssertEqual(app.textFields.count,0); XCTAssertEqual(app.keyboards.count,0)
      assertOnScreen(app,ids); capture("desktop"+(portrait ? "-portrait" : "-landscape"))
      _ = try request("action?name=clear")
      for id in ["surface.key.desktop-enter","surface.key.desktop-play","surface.key.desktop-mute"] { app.buttons[id].tap() }
      app.buttons["surface.key.desktop-type"].tap()
      assertOnScreen(app,["surface.board.char:q","surface.board.enter:"])
      capture("desktop-keyboard"+(portrait ? "-portrait" : "-landscape"))
      app.buttons["surface.board.char:q"].tap()
      app.buttons["surface.key.desktop-type"].tap(); app.buttons["surface.key.desktop-type"].tap()
      app.buttons["surface.board.enter:"].tap()
      app.buttons["surface.key.desktop-type"].tap()
      let track = app.otherElements["surface.trackpad"]; track.tap()
      track.coordinate(withNormalizedOffset:CGVector(dx:0.3,dy:0.3)).press(forDuration:0.1,thenDragTo:track.coordinate(withNormalizedOffset:CGVector(dx:0.6,dy:0.5)))
      let state = try request("state"), frames = state["frames"] as? [[String:Any]] ?? []
      let payloads = frames.filter { $0["event"] as? String == "system" }.compactMap { $0["payload"] as? [String:Any] }
      for key in ["Enter","MediaPlayPause","VolumeMute"] {
        XCTAssertEqual(payloads.filter { $0["key"] as? String == key }.compactMap { $0["down"] as? Bool },[true,false])
      }
      XCTAssertTrue(payloads.contains { $0["text"] as? String == "q" })
      XCTAssertTrue(payloads.contains { $0["action"] as? String == "move" && ($0["x"] as? Int ?? 0) != 0 })
      XCTAssertTrue(payloads.contains { $0["action"] as? String == "click" && $0["down"] as? Bool == false })
      let geometry = Dictionary(uniqueKeysWithValues:ids.map { ($0,app.descendants(matching:.any).matching(identifier:$0).firstMatch.frame) })
      _ = try request("action?name=host-off")
      XCTAssertTrue(app.buttons["surface-disconnect"].waitForExistence(timeout:6))
      XCTAssertFalse(app.buttons["surface.key.desktop-play"].isEnabled)
      for id in ids { XCTAssertEqual(app.descendants(matching:.any).matching(identifier:id).firstMatch.frame,geometry[id]) }
      capture("desktop-lost"+(portrait ? "-portrait" : "-landscape"))
      _ = try request("action?name=host-on"); _ = try request("action?name=view&mode=desktop")
      wait { app.buttons["surface.key.desktop-play"].isEnabled }; capture("desktop-returned"+(portrait ? "-portrait" : "-landscape"))
      app.buttons["surface.key.desktop-pad"].tap()
      let end = try request("state")["frames"] as? [[String:Any]] ?? []
      XCTAssertTrue(end.contains { $0["event"] as? String == "desktop-mode" && ($0["payload"] as? [String:Any])?["enabled"] as? Bool == false })
      app.terminate()
    }
  }
  @MainActor func testDemoKeysKeepTheirShapeAndStillAcceptFirstTouches() throws {
    for game in ["ink-heist","signal-vault"] { for portrait in [true,false] {
      let app = try launch(game,portrait:portrait)
      let id = game == "ink-heist" ? "surface.board.char:q" : "surface.key.open"
      XCTAssertTrue(app.buttons[id].waitForExistence(timeout:8))
      let key = app.buttons[id], frame = key.frame
      XCTAssertLessThanOrEqual(frame.height/frame.width,1.41)
      XCTAssertGreaterThanOrEqual(frame.width/frame.height,0.70)
      XCTAssertLessThanOrEqual(frame.width/frame.height,2.21)
      if game == "signal-vault" && portrait {
        XCTAssertLessThan(app.buttons["surface.key.dial-0"].frame.maxY,app.buttons["surface.key.d1"].frame.minY)
        XCTAssertLessThan(app.buttons["surface.key.d0"].frame.maxY,key.frame.minY)
      }
      capture(game+(portrait ? "-portrait" : "-landscape"))
      _ = try request("action?name=clear"); key.tap()
      let frames = try request("state")["frames"] as? [[String:Any]] ?? []
      if game == "signal-vault" { XCTAssertTrue(frames.contains { $0["event"] as? String == "submit" }) }
      else {
        app.buttons["surface.board.enter:"].tap()
        let submitted = try request("state")["frames"] as? [[String:Any]] ?? []
        XCTAssertTrue(submitted.contains { $0["event"] as? String == "guess" && ($0["payload"] as? [String:Any])?["text"] as? String == "q" })
      }
      XCTAssertEqual(app.keyboards.count,0); XCTAssertEqual(app.scrollViews.count,0); app.terminate()
    } }
  }
  @MainActor func testReportPasteUsesTheAuthorizedControlWithoutASystemSheet() throws {
    for portrait in [true,false] {
      let text = "Report text copied in another app."
      UIPasteboard.general.string = text
      let app = try launch("report",portrait:portrait)
      XCTAssertTrue(app.buttons["report-edit"].waitForExistence(timeout:8)); app.buttons["report-edit"].tap()
      assertOnScreen(app,["report-paste","report-key-char:q","report-edit-done"])
      app.buttons["report-select-all"].tap(); capture("report"+(portrait ? "-portrait" : "-landscape"))
      app.buttons["report-paste"].tap()
      wait { app.textViews["report-body"].value as? String == text }
      XCTAssertFalse(app.alerts.firstMatch.exists)
      XCTAssertFalse(XCUIApplication(bundleIdentifier:"com.apple.springboard").alerts.firstMatch.exists)
      XCTAssertEqual(app.keyboards.count,0); capture("report-pasted"+(portrait ? "-portrait" : "-landscape"))
      app.buttons["report-edit-done"].tap(); app.buttons["report-copy"].tap()
      XCTAssertTrue(app.staticTexts["REPORT COPIED"].waitForExistence(timeout:4)); app.terminate()
    }
  }
  @MainActor func testProPlansTermsAndKeysAreReadableAndOneTapAway() throws {
    let plans = ["pro.controller.plus.monthly","pro.controller.plus.annual","pro.controller.plus"].map { "pro-plan-"+$0 }
    for portrait in [true,false] {
      let app = try launch("pro",portrait:portrait)
      XCTAssertTrue(app.buttons["pro-close"].waitForExistence(timeout:8))
      assertOnScreen(app,["pro-buy","pro-restore","pro-terms","pro-privacy","pro-close","pro-plan-terms"]+plans)
      XCTAssertFalse(app.textViews["pro-document"].exists,"no paged LCD to read through")
      capture("pro"+(portrait ? "-portrait" : "-landscape"))
      XCUIDevice.shared.orientation = portrait ? .landscapeLeft : .portrait
      wait { (app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height) == portrait }
      assertOnScreen(app,["pro-buy","pro-close"]+plans)
      capture("pro-rotated"+(portrait ? "-landscape" : "-portrait"))
      XCUIDevice.shared.orientation = portrait ? .portrait : .landscapeLeft
      wait { (app.windows.firstMatch.frame.height > app.windows.firstMatch.frame.width) == portrait }
      // One tap anywhere on a row chooses it, and the chosen plan's terms sit by Get Pro.
      for (id,terms) in [("pro.controller.plus.annual","Renews automatically"),("pro.controller.plus","for life"),("pro.controller.plus.monthly","Renews automatically")] {
        let row = app.buttons["pro-plan-"+id]
        row.coordinate(withNormalizedOffset:CGVector(dx:0.9,dy:0.5)).tap()
        XCTAssertTrue(row.isSelected)
        XCTAssertEqual(plans.filter { app.buttons[$0].isSelected },["pro-plan-"+id])
        XCTAssertTrue(app.staticTexts["pro-plan-terms"].label.contains(terms),app.staticTexts["pro-plan-terms"].label)
      }
      XCTAssertTrue(app.buttons["pro-buy"].isEnabled)
      XCTAssertFalse(app.alerts.firstMatch.exists); app.buttons["pro-close"].tap()
      wait { !app.otherElements["pro-controller"].exists }; app.terminate()
    }
  }
  @MainActor func testLongNoticeAdvancesAutomaticallyAndNextStillWorks() throws {
    for portrait in UIDevice.current.userInterfaceIdiom == .pad ? [false,true] : [false] {
      let app = try launch("wheel",portrait:portrait)
      XCTAssertTrue(app.buttons["wheel.gas"].waitForExistence(timeout:8))
      _ = try request("action?name=long-notice")
      let notice = app.buttons["connection-status"]
      wait { notice.exists && notice.label.contains("X42") }
      let first = notice.value as? String, suffix = portrait ? "-portrait" : "-landscape"
      capture("notice-first"+suffix)
      if first?.hasPrefix("Page ") == true {
        wait({ notice.value as? String != first },timeout:6); capture("notice-auto-next"+suffix)
        let next = notice.value as? String; notice.tap()
        XCTAssertNotEqual(notice.value as? String,next); capture("notice-tapped-next"+suffix)
      } else {
        XCTAssertTrue(notice.label.contains("Keep the phone connected to this game."))
        XCTAssertNil(first,"A notice that fits needs no page indicator")
        capture("notice-fits"+suffix)
      }
      app.terminate()
    }
  }
}
