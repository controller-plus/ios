import XCTest

/// Runs only against the owned, local recording companion. It never controls the Mac.
final class ConnectionTruthUITests: XCTestCase {
  private let base="http://127.0.0.1:49630/qa/"
  private func request(_ path:String) throws -> [String:Any] {
    try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:URL(string:base+path)!)) as? [String:Any])
  }
  private func marker(_ name:String) { _ = try? request("marker?label="+(name.addingPercentEncoding(withAllowedCharacters:.urlQueryAllowed) ?? name)) }
  private func capture(_ label:String) {
    let image=XCTAttachment(screenshot:XCUIScreen.main.screenshot());image.name=label;image.lifetime = .keepAlways;add(image)
  }
  @MainActor private func launch(_ extra:[String]=[]) -> XCUIApplication {
    let app=XCUIApplication()
    app.launchArguments=["--capture","--initial-mode","gamepad","-player-name","Truth","-press.sound","off","-feedback.sound","NO","-analytics.enabled","NO"]+extra
    app.launch();return app
  }
  @MainActor private func closeMenu(_ app: XCUIApplication) {
    for _ in 0..<2 {
      if app.buttons.matching(identifier:"lcd-row").count == 0 {return}
      app.buttons["face.east"].tap();Thread.sleep(forTimeInterval:0.25)
    }
  }
  @MainActor func testRealDirectControllersAndPanels() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["TRUTH_FIXTURE"]=="1")
    continueAfterFailure=false
    let config=try request("config")
    XCUIDevice.shared.orientation = .portrait
    for route in ["direct","relay","webrtc"] {
      _ = try request("peer?enabled="+(route=="relay" ? "0":"1"))
      _ = try request("mode?kind=gamepad")
      let join=try XCTUnwrap(config[route=="direct" ? "ios":"relay"] as? String)
      let app=launch(["--join",join]);defer{app.terminate();_ = try? request("save")}
      XCTAssertTrue(app.buttons["face.south"].waitForExistence(timeout:12))
      Thread.sleep(forTimeInterval:1)
      marker("ios-"+route+"-gamepad-touch");app.buttons["face.south"].tap()
      app.buttons["Controller options"].tap();capture("ios-"+route+"-gamepad-settings");closeMenu(app)
      for mode in ["trackpad","keyboard"] {
        marker("ios-"+route+"-"+mode)
        _ = try request("mode?kind="+mode)
        let control=route != "direct" ? app.buttons["face.south"] : mode=="trackpad" ? app.descendants(matching:.any).matching(identifier:"surface.trackpad").firstMatch : app.buttons["surface.key.enter"]
        closeMenu(app)
        if !control.waitForExistence(timeout:6) {capture("missing-"+route+"-"+mode);let tree=XCTAttachment(string:app.debugDescription);tree.name="missing-control-tree";tree.lifetime = .keepAlways;add(tree)}
        XCTAssertTrue(control.exists);control.tap()
        if route=="direct" && mode=="keyboard" {control.tap(withNumberOfTaps:10,numberOfTouches:1)}
        let menu=app.buttons["surface.menu"]
        if menu.exists {menu.tap();capture("ios-"+route+"-"+mode+"-settings");closeMenu(app)}
        capture("ios-"+route+"-"+mode)
        let seats=(try request("state")["seats"] as? [[String:Any]] ?? []).map { seat in
          ["id":seat["id"] ?? "", "route":seat["route"] ?? "local socket", "remote":seat["remote"] ?? false, "paired":seat["paired"] ?? false]
        }
        let state=XCTAttachment(data:try JSONSerialization.data(withJSONObject:seats),uniformTypeIdentifier:"public.json")
        state.name="routes-"+route+"-"+mode;state.lifetime = .keepAlways;add(state)
      }
      app.terminate()
    }
    _ = try request("mode?kind=gamepad")
    let details=launch(["--join",try XCTUnwrap(config["ios"] as? String),"--screen","details"])
    XCTAssertTrue(details.otherElements["support-controller"].waitForExistence(timeout:6));capture("ios-connected-details");details.terminate()
  }
  @MainActor func testOrientationTransitions() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["TRUTH_CAPTURES"]=="1")
    continueAfterFailure=false
    for orientation in [UIDeviceOrientation.portrait,.landscapeLeft] {
      XCUIDevice.shared.orientation=orientation
      for screen in ["details","options","scanner","practice","gamepad"] {
        let label="\(orientation == .portrait ? "held-portrait":"held-landscape")-\(screen)"
        marker("begin-"+label)
        let app=launch(screen=="practice" ? ["--practice"] : ["--screen",screen])
        Thread.sleep(forTimeInterval:1.5);capture(label)
        if screen=="gamepad" {
          marker("background-"+label);XCUIDevice.shared.press(.home);Thread.sleep(forTimeInterval:0.4);app.activate();Thread.sleep(forTimeInterval:0.8);capture(label+"-return")
        }
        marker("end-"+label);app.terminate()
      }
    }
    _ = try request("save")
  }
  @MainActor func testRotationLockTransitions() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["TRUTH_CAPTURES"]=="1")
    XCUIDevice.shared.orientation = .portrait;XCUIDevice.shared.press(.home)
    let spring=XCUIApplication(bundleIdentifier:"com.apple.springboard")
    func toggle(_ wanted:Bool) -> Bool {
      let from=spring.coordinate(withNormalizedOffset:CGVector(dx:0.95,dy:0.01))
      from.press(forDuration:0.1,thenDragTo:spring.coordinate(withNormalizedOffset:CGVector(dx:0.95,dy:0.7)))
      let button=spring.buttons.matching(NSPredicate(format:"label CONTAINS[c] 'Orientation' OR label CONTAINS[c] 'Rotation' OR label CONTAINS[c] 'Portrait'")).firstMatch
      guard button.waitForExistence(timeout:2) else {capture("rotation-lock-control-unavailable");let tree=XCTAttachment(string:spring.debugDescription);tree.name="Control Center tree";tree.lifetime = .keepAlways;add(tree);XCUIDevice.shared.press(.home);return false}
      let value=String(describing:button.value ?? "")
      marker("rotation-lock-value-"+value)
      guard ["0","1","On","Off"].contains(value) else {XCUIDevice.shared.press(.home);return false}
      if (["1","On"].contains(value)) != wanted {button.tap()}
      XCUIDevice.shared.press(.home);return true
    }
    guard toggle(true) else {throw XCTSkip("Simulator did not expose a readable rotation-lock control")}
    defer {_ = toggle(false)}
    for orientation in [UIDeviceOrientation.portrait,.landscapeLeft] {
      XCUIDevice.shared.orientation=orientation
      for screen in ["details","options","scanner","practice","gamepad"] {
        let label="lock-on-\(orientation == .portrait ? "held-portrait":"held-landscape")-\(screen)"
        marker("begin-"+label)
        let app=launch(screen=="practice" ? ["--practice"] : ["--screen",screen])
        Thread.sleep(forTimeInterval:1.5);capture(label);app.terminate();marker("end-"+label)
      }
    }
  }
}
