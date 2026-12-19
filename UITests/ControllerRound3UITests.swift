import UIKit
import XCTest

/// Real loopback sockets and native pixels. No hosted service or external application is opened.
final class ControllerRound3UITests: XCTestCase {
  /// tests/controller_notice_fixture.py; TEST_RUNNER_IOS_NOTICE_BASE names another port.
  private let base = ProcessInfo.processInfo.environment["IOS_NOTICE_BASE"] ?? "http://127.0.0.1:49035/"
  private var tablet: Bool { UIDevice.current.userInterfaceIdiom == .pad }
  override func setUpWithError() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_NOTICE_FIXTURE"] == "1","Run the local controller notice fixture")
    continueAfterFailure = false
  }
  private func request(_ path: String, _ query: [String: String] = [:]) throws -> [String: Any] {
    var url = URLComponents(string:base+path)!
    url.queryItems = query.map { URLQueryItem(name:$0.key,value:$0.value) }
    return try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url.url!)) as? [String: Any])
  }
  private func action(_ name: String, _ values: [String: String] = [:]) throws {
    _ = try request("action",values.merging(["name":name]) { _,new in new })
  }
  @MainActor private func wait(_ predicate: @escaping () -> Bool, seconds: Double = 8) {
    let condition = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in predicate() },object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[condition],timeout:seconds),.completed)
  }
  @MainActor private func launch(_ mode: String, scenario: String = "normal", join: Bool = true, fresh: Bool = false, orientation: UIDeviceOrientation? = nil, extra: [String] = []) throws -> XCUIApplication {
    _ = try request("reset",["mode":mode,"scenario":scenario])
    XCUIDevice.shared.orientation = orientation ?? (mode == "remote" ? .portrait : .landscapeLeft)
    let app = XCUIApplication()
    let initialMode = ["surface","keys"].contains(mode) ? orientation == .portrait ? "remote" : "gamepad" : mode
    app.launchArguments = ["--capture","--initial-mode",initialMode,"-press.sound","off","-feedback.sound","NO","-analytics.enabled","NO","-orientation","device"]
    if fresh { app.launchArguments += ["--fresh-name"] }
    else { app.launchArguments += ["-player-name",String(repeating:"W",count:24)] }
    if join { app.launchArguments += ["--join",base+"#v=1&room="+(fresh ? "N"+String(UUID().uuidString.prefix(8)) : "ROUND3")+"&token=local-round3-placeholder-0000"] }
    app.launchArguments += extra
    app.launch()
    XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout:8))
    return app
  }
  private func capture(_ name: String) {
    let attachment = XCTAttachment(screenshot:XCUIScreen.main.screenshot()); attachment.name = name
    attachment.lifetime = .keepAlways; add(attachment)
  }
  @MainActor private func notice(_ app: XCUIApplication, _ code: String) -> XCUIElement {
    let element = app.buttons.matching(NSPredicate(format:"identifier == 'connection-status' AND label BEGINSWITH %@",code)).firstMatch
    XCTAssertTrue(element.waitForExistence(timeout:8),"Missing code "+code)
    return element
  }
  private func frames() throws -> [[String: Any]] { try request("state")["frames"] as? [[String: Any]] ?? [] }
  @MainActor private func assertInput(_ index: Int, after marker: Int) {
    wait { ((try? self.frames()) ?? []).dropFirst(marker).contains { ($0["buttons"] as? [Double])?[index] ?? 0 > 0.5 } }
    wait { (((try? self.frames()) ?? []).last { $0["type"] as? String == "input" }?["buttons"] as? [Double])?[index] == 0 }
  }

  @MainActor func testGamesChooseControllersAndNewSurfacesTakeTouchesInEitherTurn() throws {
    for orientation in [UIDeviceOrientation.landscapeLeft,.landscapeRight] {
      let suffix = orientation == .landscapeLeft ? "left" : "right"
      let app = try launch("gamepad",scenario:"no-view",orientation:orientation)
      _ = notice(app,"G1"); capture("waiting-controller-"+suffix)
      try action("view",["mode":"gamepad","title":"Sky Slalom","modes":"unknown,flight,gamepad"])
      XCTAssertTrue(app.buttons["flight.fire"].waitForExistence(timeout:8))
      capture("auto-flight-"+suffix)
      var marker = try frames().count
      app.buttons["flight.fire"].tap(); assertInput(0,after:marker)
      // A real menu choice survives the next view for the same game.
      app.buttons["Controller options"].tap()
      let mode = app.descendants(matching:.any).matching(identifier:"lcd-row").matching(NSPredicate(format:"label MATCHES '^[0-9]+[.] Shape.*'")).firstMatch
      XCTAssertTrue(mode.waitForExistence(timeout:5))
      app.buttons["dpad.right"].tap(); app.buttons["dpad.right"].tap()
      app.buttons["Controller options"].tap()
      XCTAssertTrue(app.buttons["dpad.up"].waitForExistence(timeout:6))
      try action("view",["mode":"gamepad","title":"Sky Slalom","modes":"unknown,flight,gamepad"])
      XCTAssertTrue(app.buttons["dpad.up"].exists); capture("player-gamepad-"+suffix)
      app.buttons["Controller options"].tap()
      XCTAssertTrue(mode.waitForExistence(timeout:5))
      try action("view",["mode":"gamepad","title":"Bumper Circuit","modes":"wheel,gamepad"])
      wait { mode.exists && mode.label.contains("Wheel") }
      capture("auto-mode-settings-"+suffix)
      app.buttons["Controller options"].tap()
      XCTAssertTrue(app.buttons["wheel.gas"].waitForExistence(timeout:6))
      marker = try frames().count
      app.buttons["wheel.gas"].tap(); assertInput(7,after:marker)
      capture("auto-wheel-touch-"+suffix)
      try action("view",["mode":"remote","title":"Remote Rally","modes":"remote,gamepad"])
      XCTAssertTrue(app.buttons["remote-menu"].waitForExistence(timeout:8))
      if !tablet { wait { app.windows.firstMatch.frame.height > app.windows.firstMatch.frame.width } }
      marker = try frames().count
      app.buttons["face.south"].tap(); assertInput(0,after:marker)
      capture("auto-remote-touch-"+suffix)
      app.terminate()
    }
  }

  @MainActor func testPrivateScreenReallyReconnectsAndKeysStaySuspended() throws {
    for mode in ["surface","keys"] { for orientation in [UIDeviceOrientation.landscapeLeft,.portrait] {
      let suffix = orientation == .portrait ? "-portrait" : ""
      let app = try launch(mode,scenario:mode == "surface" ? "private" : "normal",orientation:orientation)
      let key = app.buttons["surface.key.swing"]
      XCTAssertTrue(key.waitForExistence(timeout:6)); XCTAssertTrue(key.isEnabled)
      wait { (app.windows.firstMatch.frame.height > app.windows.firstMatch.frame.width) == (orientation == .portrait) }
      wait { !app.buttons["welcome-back"].exists }
      let before = key.frame
      if mode == "surface" {
        app.buttons["surface.key.swing"].tap()
        wait { ((try? self.frames()) ?? []).contains { $0["event"] as? String == "point" } }
      }
      capture(mode+"-private-live"+suffix)
      try action("drop")
      _ = notice(app,"N3")
      wait { ((try? self.request("state")["joins"]) as? Int ?? 0) >= 2 }
      XCTAssertEqual(key.frame,before); XCTAssertFalse(key.isEnabled)
      if mode == "keys" { XCTAssertFalse(app.buttons["surface-rail-select"].isEnabled) }
      XCTAssertFalse(app.staticTexts.matching(NSPredicate(format:"identifier BEGINSWITH 'surface.timer.'")).firstMatch.exists)
      XCTAssertFalse(app.staticTexts.matching(NSPredicate(format:"value CONTAINS 'POINTED'")).firstMatch.exists)
      let count = try frames().filter { $0["type"] as? String == "event" }.count
      key.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
      XCTAssertEqual(try frames().filter { $0["type"] as? String == "event" }.count,count)
      capture(mode+"-private-reconnecting"+suffix)
      try action("recover")
      wait { key.isEnabled && !app.buttons["welcome-back"].exists && !app.buttons.matching(NSPredicate(format:"identifier == 'connection-status' AND label BEGINSWITH 'N3'")).firstMatch.exists }
      XCTAssertEqual(key.frame,before)
      if mode == "keys" { XCTAssertTrue(app.buttons["surface-rail-select"].isEnabled) }
      capture(mode+"-private-recovered"+suffix)
      if mode == "surface" {
        key.tap()
        wait { ((try? self.frames()) ?? []).filter { $0["event"] as? String == "point" }.count == 2 }
      }
      try action("error",["code":"approval_refused"])
      _ = notice(app,"J7"); capture(mode+"-terminal-refusal"+suffix)
      let disconnect = app.buttons[mode == "surface" ? "surface-disconnect" : "surface-rail-select"]
      XCTAssertTrue(disconnect.waitForExistence(timeout:5)); disconnect.tap()
      XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"lcd").matching(NSPredicate(format:"label BEGINSWITH 'Scan QR code'")).firstMatch.waitForExistence(timeout:5))
      app.terminate()
    } }
  }

  @MainActor func testInitialAttemptsApprovalAndTerminalAliasesKeepTheirCode() throws {
    let joining = try launch("gamepad",scenario:"connecting")
    _ = notice(joining,"N6"); capture("initial-connection-N6"); joining.terminate()
    let waiting = try launch("gamepad",scenario:"approval-error")
    let approval = notice(waiting,"J1"); XCTAssertTrue(approval.label.contains("482913"))
    capture("approval-error-matching-code")
    // Approval is allowed to outlast the ordinary 12-second first-connection deadline.
    let until = Date().addingTimeInterval(13)
    wait({ Date() >= until },seconds:15)
    XCTAssertEqual(try request("state")["joins"] as? Int,1); XCTAssertTrue(approval.exists)
    try action("approve")
    XCTAssertTrue(waiting.buttons["dpad.up"].waitForExistence(timeout:6))
    XCTAssertFalse(waiting.buttons.matching(NSPredicate(format:"identifier == 'connection-status' AND label CONTAINS '482913'")).firstMatch.exists); capture("approval-error-approved")
    try action("error",["code":"seat_moved"])
    _ = notice(waiting,"J6"); capture("terminal-seat-moved")
    let joins = try request("state")["joins"] as? Int
    XCTAssertEqual(joins,1)
    XCTAssertTrue(waiting.buttons["menu.select"].waitForExistence(timeout:5))
    XCTAssertEqual(waiting.buttons["menu.select"].label,"Disconnect")
    waiting.buttons["menu.select"].tap(); waiting.terminate()
    let full = try launch("gamepad",scenario:"full")
    _ = notice(full,"J5"); capture("initial-room-full-J5")
    XCTAssertEqual(try request("state")["joins"] as? Int,1)
    full.terminate()
  }

  @MainActor func testPairingNameIsAControllerAndJoiningWaitsForItsPlayKey() throws {
    let app = try launch("remote",fresh:true)
    let play = app.buttons["join-play"]
    XCTAssertTrue(play.waitForExistence(timeout:8)); XCTAssertTrue(app.keyboards.allElementsBoundByIndex.isEmpty)
    XCTAssertEqual(try request("state")["joins"] as? Int,0)
    capture("pairing-name-portrait")
    app.buttons["join-key-shift:"].tap(); app.buttons["join-key-char:A"].tap()
    app.buttons["join-key-char:d"].tap(); app.buttons["join-key-char:a"].tap()
    XCTAssertEqual(app.textViews["join-name"].value as? String,"Ada")
    XCUIDevice.shared.orientation = .landscapeLeft
    wait { app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height }
    let area = app.windows.firstMatch.frame
    for id in ["join-play","join-cancel","join-skip","join-paste","join-clear","join-key-char:q","join-key-char:p"] {
      XCTAssertTrue(area.contains(app.buttons[id].frame),id)
    }
    capture("pairing-name-landscape")
    play.tap()
    XCTAssertTrue(app.buttons["remote-menu"].waitForExistence(timeout:6))
    XCTAssertTrue(try frames().contains { $0["type"] as? String == "hello" && $0["name"] as? String == "Ada" })
    XCTAssertFalse(play.exists); capture("pairing-name-joined")
    app.terminate()
    for mode in ["gamepad","remote"] {
      let home = try launch(mode,join:false)
      XCTAssertTrue(home.descendants(matching:.any).matching(identifier:"lcd").matching(NSPredicate(format:"label BEGINSWITH 'Scan QR code'")).firstMatch.waitForExistence(timeout:6))
      XCTAssertEqual(home.buttons[mode == "remote" ? "remote-view" : "menu.select"].label, "Scan QR code")
      capture(mode+"-pairing-scan-primary")
      home.terminate()
    }
  }

  @MainActor func testLongReadoutsFitAllControllersAndTabletOrientations() throws {
    for mode in ["gamepad","wheel","flight","remote"] {
      let orientations: [UIDeviceOrientation] = tablet ? [.portrait,.landscapeLeft] : [mode == "remote" ? .portrait : .landscapeLeft]
      for orientation in orientations {
        let variants = mode == "remote" ? ["right","left"].flatMap { hand in [1,2].flatMap { buttons in [false,true].map { (hand,buttons,$0) } } } : [("right",2,false)]
        for (hand,buttons,stick) in variants {
          let extra = ["--screen",mode == "gamepad" ? "pad" : mode,"--worst-lcd","-remote.hand",hand,"-remote.buttons",String(buttons),"-remote.stick",stick ? "YES" : "NO"]
          let app = try launch(mode,join:false,orientation:orientation,extra:extra)
          let id = ["gamepad":"dpad.up","wheel":"wheel.gas","flight":"flight.fire","remote":"remote-menu"][mode]!
          XCTAssertTrue(app.buttons[id].waitForExistence(timeout:6))
          if tablet { wait { (app.windows.firstMatch.frame.height > app.windows.firstMatch.frame.width) == (orientation == .portrait) } }
          capture(mode+"-worst-values-"+(orientation == .portrait ? "portrait" : "landscape")+(mode == "remote" ? "-\(hand)-\(buttons)-\(stick ? "stick" : "buttons")" : ""))
          app.terminate()
        }
      }
    }
  }
}
