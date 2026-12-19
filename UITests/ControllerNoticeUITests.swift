import XCTest

/// Uses the real app socket and tests/controller_notice_fixture.py; never opens external URLs.
final class ControllerNoticeUITests: XCTestCase {
  /// tests/controller_notice_fixture.py; TEST_RUNNER_IOS_NOTICE_BASE names another port.
  private let base = ProcessInfo.processInfo.environment["IOS_NOTICE_BASE"] ?? "http://127.0.0.1:49035/"
  private var controllerVariants: [String] {
    ProcessInfo.processInfo.environment["IOS_NOTICE_MODES"].map { $0.split(separator:",").map(String.init) }
      ?? ["remote","gamepad","wheel","flight","surface","keys"]
  }
  private func request(_ path: String) throws -> [String: Any] {
    try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:URL(string:base+path)!)) as? [String: Any])
  }
  override func setUpWithError() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_NOTICE_FIXTURE"] == "1","Run the local controller notice fixture")
    continueAfterFailure = false
  }
  @MainActor private func launch(_ mode: String, scenario: String = "normal", welcome: Bool = false) throws -> XCUIApplication {
    _ = try request("reset?mode="+mode+"&scenario="+scenario)
    XCUIDevice.shared.orientation = mode == "remote" ? .portrait : .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--capture","--screen",mode == "gamepad" ? "pad" : mode == "keys" ? "surface" : mode,"--join",base+"#v=1&room=NOTICEQA&token=local-notice-placeholder-0000","-controller-mode",["surface","keys"].contains(mode) ? "gamepad" : mode,"-player-name","Deniz","-remote.stick","YES","-press.sound","off","-feedback.sound","NO","-analytics.enabled","NO"]
    if welcome { app.launchArguments += ["--welcome-back"] }
    app.launch()
    let settled = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in
      let frame = app.windows.firstMatch.frame
      return (mode == "remote" || frame.width > frame.height) && self.parts(mode).allSatisfy { app.descendants(matching:.any).matching(identifier:$0).firstMatch.exists }
    },object:app)
    XCTAssertEqual(XCTWaiter.wait(for:[settled],timeout:10),.completed)
    return app
  }
  private func parts(_ mode: String) -> [String] {
    switch mode {
    case "remote": return ["face.south","face.east","remote-aim","remote-menu"]
    case "wheel": return ["wheel.gas","wheel.brake","wheel.start","Controller options","lcd"]
    case "flight": return ["flight.fire","flight.start","Controller options","lcd"]
    case "surface": return ["surface.key.swing","surface.key.lob","surface.menu"]
    case "keys": return ["surface.key.swing","surface.key.lob","surface-rail-menu"]
    default: return ["face.south","dpad.up","menu.start","Controller options","lcd"]
    }
  }
  @MainActor private func frames(_ app: XCUIApplication, _ mode: String) -> [String: CGRect] {
    Dictionary(uniqueKeysWithValues:parts(mode).map { ($0,app.descendants(matching:.any).matching(identifier:$0).firstMatch.frame) })
  }
  @MainActor private func assertNotice(_ app: XCUIApplication, contains: String) {
    let match = app.buttons.matching(NSPredicate(format:"label CONTAINS[c] %@",contains)).firstMatch
    XCTAssertTrue(match.waitForExistence(timeout:6),"Missing LCD text: "+contains)
  }
  @MainActor private func waitGone(_ element: XCUIElement) {
    let gone = XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:element)
    XCTAssertEqual(XCTWaiter.wait(for:[gone],timeout:12),.completed)
  }
  private func capture(_ name: String) {
    let attachment = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
    attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
  }

  @MainActor func testWelcomeJoinLeaveAndHostNoticesNeverMoveTheControls() throws {
    for mode in ["remote","gamepad","wheel","flight"] {
      let app = try launch(mode)
      // A transient notice must start after launch synchronization. Exercise the real
      // resumed-welcome callback instead of racing the Debug launch flag's 3.5 s lifetime.
      _ = try request("action?name=recover")
      assertNotice(app,contains:"Welcome back")
      let during = frames(app,mode)
      capture(mode+"-welcome")
      waitGone(app.buttons["welcome-back"])
      XCTAssertEqual(frames(app,mode),during)
      capture(mode+"-ready")
      _ = try request("action?name=join")
      assertNotice(app,contains:"Ada joined.")
      XCTAssertEqual(frames(app,mode),during); capture(mode+"-player-joined")
      _ = try request("action?name=leave")
      assertNotice(app,contains:"Ada left.")
      XCTAssertEqual(frames(app,mode),during); capture(mode+"-player-left")
      _ = try request("action?name=notice")
      assertNotice(app,contains:"X42")
      XCTAssertEqual(frames(app,mode),during); capture(mode+"-game-notice")
      _ = try request("action?name=clear")
      waitGone(app.buttons.matching(NSPredicate(format:"identifier == 'connection-status' AND label CONTAINS 'X42'")).firstMatch)
      XCTAssertEqual(frames(app,mode),during); capture(mode+"-notice-cleared")
      app.terminate()
    }
  }

  @MainActor func testHostLossRecoveryAndDisconnectOverTheRealSocket() throws {
    for mode in controllerVariants {
      let app = try launch(mode)
      let before = frames(app,mode)
      let selectID = ["remote":"remote-center","gamepad":"menu.select","wheel":"wheel.select","flight":"flight.select","keys":"surface-rail-select"][mode]
      let selectFrame = selectID.map { app.buttons[$0].frame }
      _ = try request("action?name=host-off")
      assertNotice(app,contains:"Game not responding")
      assertNotice(app,contains:"Waiting for it to return")
      let key = app.buttons.matching(NSPredicate(format:"label == 'Disconnect'")).firstMatch
      let disconnect = mode == "surface" ? app.buttons["surface-disconnect"] : key
      if mode == "remote" {
        // The Remote keeps CENTER (and MOTION) on its face; VIEW turns into the red DISCONNECT (1.17.1).
        XCTAssertTrue(app.buttons["remote-center"].exists)
        XCTAssertEqual(app.buttons["remote-view"].label,"Disconnect")
      } else {
        XCTAssertTrue(disconnect.waitForExistence(timeout:3))
        if let selectFrame { XCTAssertEqual(disconnect.frame,selectFrame) }
      }
      XCTAssertEqual(frames(app,mode),before); capture(mode+"-host-missing")
      if mode == "gamepad" {
        app.buttons["Controller options"].tap()
        let row = app.descendants(matching:.any).matching(identifier:"lcd-row").matching(NSPredicate(format:"label MATCHES '^[0-9]+[.] Shape.*'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout:5)); capture("gamepad-host-missing-settings")
        app.buttons["Controller options"].tap(); assertNotice(app,contains:"G2")
      }
      _ = try request("action?name=host-omit"); _ = try request("action?name=host-invalid")
      assertNotice(app,contains:"G2")
      _ = try request("action?name=host-on")
      if let selectID {
        XCTAssertTrue(app.buttons[selectID].waitForExistence(timeout:5))
        if mode != "remote" { XCTAssertEqual(app.buttons[selectID].label,"Select") }
      }
      waitGone(app.buttons.matching(NSPredicate(format:"identifier == 'connection-status' AND label CONTAINS 'G2'")).firstMatch)
      XCTAssertEqual(frames(app,mode),before); capture(mode+"-host-returned")
      _ = try request("action?name=host-off"); assertNotice(app,contains:"G2")
      let marker = (try request("state")["frames"] as? [[String: Any]] ?? []).count
      if mode == "remote" {
        // MENU → DISCONNECT: MENU opens the console, whose SELECT key reads DISCONNECT while the
        // game is gone.
        app.buttons["remote-menu"].tap()
        let consoleKey = app.buttons["menu.select"]
        XCTAssertTrue(consoleKey.waitForExistence(timeout:5)); XCTAssertEqual(consoleKey.label,"Disconnect")
        capture(mode+"-menu-disconnect")
        consoleKey.tap()
      } else {
        disconnect.tap()
      }
      // Home: the glass says SCAN QR CODE over the lime key (on the simulator the Remote's motion
      // notice can cover it; the LCD's own label still says it).
      let home = app.descendants(matching:.any).matching(identifier:"lcd").matching(NSPredicate(format:"label BEGINSWITH 'Scan QR code'")).firstMatch
      XCTAssertTrue(home.waitForExistence(timeout:6))
      capture(mode+"-disconnected-home")
      // The normal close handshake reaches the fixture; there is no reconnect or SELECT input.
      let closed = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in (try? self.request("state")["active"] as? Int) == 0 },object:app)
      XCTAssertEqual(XCTWaiter.wait(for:[closed],timeout:4),.completed)
      let after = try request("state")
      XCTAssertEqual(after["joins"] as? Int,1)
      let inputs = (after["frames"] as? [[String: Any]] ?? []).dropFirst(marker).filter { $0["type"] as? String == "input" }
      XCTAssertFalse(inputs.contains { ($0["buttons"] as? [Double])?[8] ?? 0 > 0 })
      app.terminate()
    }
  }

  @MainActor func testFullRoomsStayFullAndApprovalCodeIsOnTheLCD() throws {
    for mode in ["remote","gamepad","wheel","flight"] {
      let full = try launch(mode,scenario:"full")
      assertNotice(full,contains:"This game is full")
      XCTAssertFalse(full.buttons["connection-status"].label.contains("Reconnecting"))
      capture(mode+"-room-full")
      XCTAssertEqual(try request("state")["joins"] as? Int,1)
      full.terminate()
      let waiting = try launch(mode,scenario:"approval")
      assertNotice(waiting,contains:"482913"); assertNotice(waiting,contains:"Waiting to be let in")
      capture(mode+"-approval-code")
      let geometry = frames(waiting,mode)
      _ = try request("action?name=approve")
      waitGone(waiting.buttons.matching(NSPredicate(format:"identifier == 'connection-status' AND label CONTAINS '482913'")).firstMatch)
      // Waiting and the active game use the same physical controller.
      XCTAssertEqual(frames(waiting,mode),geometry); capture(mode+"-approved")
      waiting.terminate()
    }
  }

  @MainActor func testReadoutsAndSurfacesCannotHideReconnecting() throws {
    for mode in controllerVariants {
      let app = try launch(mode)
      let before = frames(app,mode)
      _ = try request("action?name=drop")
      assertNotice(app,contains:"Reconnecting")
      XCTAssertEqual(frames(app,mode),before)
      capture(mode+"-reconnecting")
      app.terminate()
    }
  }

  @MainActor func testLongNoticesStayOnTheGlassAndEveryPageCanBeRead() throws {
    for mode in controllerVariants {
      let app = try launch(mode)
      let before = frames(app,mode)
      _ = try request("action?name=long-notice")
      assertNotice(app,contains:"X42")
      let notice = app.buttons["connection-status"]
      let count = Int((notice.value as? String ?? "").split(separator:" ").last ?? "1") ?? 1
      for page in 1...count {
        if count > 1 { XCTAssertEqual(notice.value as? String,"Page \(page) of \(count)") }
        capture(mode+"-long-notice-page-\(page)")
        XCTAssertEqual(frames(app,mode),before)
        if count > 1 { notice.tap() }
      }
      XCTAssertTrue(notice.label.contains("stay open"))
      app.terminate()
    }
  }
}
