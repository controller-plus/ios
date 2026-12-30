import XCTest

/// Runs against a local ControllerHost fixture. All invitations are fetched at runtime.
final class SDKFeaturesUITests: XCTestCase {
  private let origin = ProcessInfo.processInfo.environment["CONTROLLER_PLUS_TEST_ORIGIN"] ?? "http://127.0.0.1:49430"
  private var device = "phone"
  private func request(_ path: String, _ body: [String: Any]? = nil) async throws -> [String: Any] {
    var request = URLRequest(url:try XCTUnwrap(URL(string:origin+path)))
    if let body { request.httpMethod = "POST"; request.httpBody = try JSONSerialization.data(withJSONObject:body); request.setValue("application/json",forHTTPHeaderField:"Content-Type") }
    let (data,response) = try await URLSession.shared.data(for:request)
    XCTAssertEqual((response as? HTTPURLResponse)?.statusCode,200)
    return try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String: Any])
  }
  @MainActor private func waitFor(_ predicate: ([String: Any]) -> Bool) async throws -> [String: Any] {
    for _ in 0..<80 {
      let state = try await request("/state")
      if predicate(state) { return state }
      try await Task.sleep(for:.milliseconds(100))
    }
    XCTFail("The local SDK host did not receive the expected result")
    return try await request("/state")
  }
  @MainActor private func stage(_ name: String, result: String = "shown") async throws {
    let view = try await request("/view",["stage":name])
    let id = try XCTUnwrap(view["id"] as? String)
    _ = try await waitFor { state in (state["results"] as? [[String: Any]] ?? []).contains { $0["id"] as? String == id && $0["status"] as? String == result } }
  }
  @MainActor private func capture(_ name: String) {
    let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
    shot.name = device+"-"+name; shot.lifetime = .keepAlways; add(shot)
  }
  @MainActor private func menu(_ app: XCUIApplication) {
    app.buttons["Controller options"].tap()
    XCTAssertTrue(app.descendants(matching:.any).matching(identifier:"lcd-row").firstMatch.waitForExistence(timeout:3))
  }
  /// From one of the lists: Back to the first page, then out of the menu.
  @MainActor private func closeMenu(_ app: XCUIApplication) async throws {
    app.buttons["Controller options"].tap(); app.buttons["Controller options"].tap()
    let rows = app.descendants(matching:.any).matching(identifier:"lcd-row").firstMatch
    let closed = XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:rows)
    XCTAssertEqual(XCTWaiter.wait(for:[closed],timeout:3),.completed)
    try await Task.sleep(for:.milliseconds(350))
  }
  @MainActor private func row(_ name: String, _ app: XCUIApplication) -> XCUIElement {
    let rows = app.descendants(matching:.any).matching(identifier:"lcd-row")
    for _ in 0..<64 {
      let match = rows.matching(NSPredicate(format:"label MATCHES %@","^[0-9]+[.] "+NSRegularExpression.escapedPattern(for:name)+".*")).firstMatch
      if match.exists { return match }
      app.buttons["dpad.down"].tap()
    }
    XCTFail("Missing settings row: "+name)
    return rows.firstMatch
  }
  @MainActor private func useGameLayout(_ app: XCUIApplication) async throws {
    menu(app); openMenuList(.controls,app)
    let layout=row("Layout",app)
    layout.tap()
    for _ in 0..<5 where !layout.label.hasSuffix(", Follow the game") { app.buttons["dpad.right"].tap() }
    XCTAssertTrue(layout.label.hasSuffix(", Follow the game"),"Game-declared layouts require the player's Follow the game setting.")
    try await closeMenu(app)
  }
  @MainActor private func launch(_ app: XCUIApplication, target: String = "main", tablet: Bool = false, freshName: Bool = false) async throws {
    let link = try await request("/join?target="+target)
    app.launchArguments = ["--capture","--initial-mode","gamepad","--join",try XCTUnwrap(link["url"] as? String),"-analytics.enabled","NO","-press.sound","off"]
    if freshName { app.launchArguments += ["--fresh-name"] }
    if tablet { app.launchArguments += ["-orientation","device"] }
    app.launch()
  }
  @MainActor func testRealAppMatrixAndNegotiatedFeatures() async throws {
    continueAfterFailure = false
    let context = try await request("/context")
    device = context["device"] as? String ?? "phone"
    let tablet = device.hasPrefix("ipad"), contract = context["contract"] as? Bool ?? true
    let before = try await request("/state"), connectionCount = (before["connections"] as? [Any])?.count
    XCUIDevice.shared.orientation = .landscapeRight
    let app = XCUIApplication()
    try await launch(app,tablet:tablet,freshName:true)
    defer { app.terminate() }
    let prompt = app.otherElements["join-name-controller"]
    XCTAssertTrue(prompt.waitForExistence(timeout:10))
    if app.buttons["Continue"].exists { app.buttons["Continue"].tap() }
    let pending = try await request("/state")
    XCTAssertEqual((pending["connections"] as? [Any])?.count,connectionCount,"Joining must wait for Play or Skip")
    capture("name-prompt")
    let action = context["action"] as? String ?? "Play", expectedName = action == "Skip" ? "Player" : context["name"] as? String ?? "Ada"
    if action == "Play" {
      for character in expectedName {
        let value = String(character), lower = value.lowercased()
        if value != lower { app.buttons["join-key-shift:"].tap() }
        app.buttons["join-key-char:"+value].tap()
      }
    }
    app.buttons[action == "Skip" ? "join-skip" : "join-play"].tap()
    _ = try await waitFor { state in
      let players = (state["players"] as? [String: [[String: Any]]])?["main"] ?? []
      return players.contains { $0["connected"] as? Bool == true && $0["name"] as? String == expectedName }
    }
    try await useGameLayout(app)
    let orientations: [UIDeviceOrientation] = tablet ? [.landscapeRight,.portrait] : [.landscapeRight]
    for orientation in orientations {
      XCUIDevice.shared.orientation = orientation
      let suffix = orientation == .portrait ? "portrait" : "landscape"
      for move in ["stick","dpad"] { for count in 1...4 {
        try await stage("compact-\(count)-\(move)")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH 'face.'")).count,count)
        XCTAssertEqual(app.buttons["menu.start"].exists,count%2 == 0)
        XCTAssertFalse(app.buttons["menu.select"].exists)
        capture("compact-\(count)-\(move)-"+suffix)
        if count == 1 && orientation != .portrait {
          app.buttons["face.south"].tap()
          if move == "dpad" { app.buttons["dpad.right"].tap() }
          else {
            let stick = app.descendants(matching:.any).matching(identifier:"stick.left").firstMatch
            stick.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.05,thenDragTo:stick.coordinate(withNormalizedOffset:CGVector(dx:0.85,dy:0.5)))
          }
        }
      } }
      try await stage("captions")
      capture("full-captions-"+suffix)
      menu(app); openMenuList(.controls,app)
      row("Layout",app).tap()
      app.buttons["dpad.right"].tap(); app.buttons["dpad.right"].tap()
      try await closeMenu(app)
      XCTAssertFalse(app.descendants(matching:.any).matching(identifier:"stick.right").firstMatch.exists)
      capture("classic-captions-"+suffix)
      menu(app); openMenuList(.controls,app); row("Layout",app).tap()
      app.buttons["dpad.left"].tap(); app.buttons["dpad.left"].tap(); try await closeMenu(app)
      try await stage("quiz")
      XCTAssertEqual(app.buttons["surface.key.a"].label,"Four slices for each friend")
      XCTAssertTrue(app.staticTexts["surface.lcd"].waitForExistence(timeout:5),"The temporary controller-mode notice clears before reading the quiz.")
      XCTAssertTrue(app.staticTexts["surface.lcd"].label.contains("How many slices does each friend get?"))
      capture("wrapped-quiz-"+suffix)
      let timer = app.staticTexts.matching(NSPredicate(format:"identifier BEGINSWITH 'surface.timer.'")).firstMatch
      let first = timer.value as? String
      try await Task.sleep(for:.milliseconds(1150))
      XCTAssertNotEqual(timer.value as? String,first)
      app.buttons["surface.key.a"].tap()
      try await stage("badges")
      capture("badges-before-"+suffix)
      _ = try await request("/patch",[:])
      try await Task.sleep(for:.milliseconds(120))
      capture("patched-flash-"+suffix)
      let ready = app.buttons["surface.key.ready"]
      XCTAssertTrue(ready.waitForExistence(timeout:3))
      let patched = XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == 'READY'"),object:ready)
      XCTAssertEqual(XCTWaiter.wait(for:[patched],timeout:3),.completed)
      try await Task.sleep(for:.milliseconds(1500))
      capture("patched-badges-"+suffix)
      XCTAssertEqual(app.buttons["surface.key.boost"].label,"Boost on")
      XCTAssertEqual(app.buttons["surface.key.boost"].value as? String,"x3")
      ready.press(forDuration:0.6)
      try await stage("quiz")
      let beforeResume = try await request("/state"), resultCount = (beforeResume["results"] as? [Any])?.count ?? 0
      let answerFrames = ["surface.key.a","surface.key.b"].map { app.buttons[$0].frame }
      _ = try await request("/reconnect",[:])
      let welcome = app.buttons["welcome-back"]
      XCTAssertTrue(welcome.waitForExistence(timeout:8))
      XCTAssertEqual(welcome.label,"Welcome back, "+expectedName)
      XCTAssertTrue(app.windows.firstMatch.frame.contains(welcome.frame),"The welcome fits on the controller's LCD.")
      XCTAssertEqual(["surface.key.a","surface.key.b"].map { app.buttons[$0].frame },answerFrames,"The LCD notice never moves the answer keys.")
      capture("welcome-clear-of-quiz-"+suffix)
      _ = try await waitFor { ($0["results"] as? [Any] ?? []).count > resultCount }
      try await Task.sleep(for:.milliseconds(3600))
      XCTAssertFalse(welcome.exists)
    }
    XCUIDevice.shared.orientation = .landscapeRight
    if contract {
      try await stage("fallback",result:"fallback")
      XCTAssertTrue(app.buttons["face.south"].waitForExistence(timeout:3))
      capture("legacy-fallback")
      try await stage("unsupported",result:"unsupported")
      try await stage("captions")
      menu(app); openMenuList(.controls,app); row("Tilt steering",app).tap(); app.buttons["dpad.right"].tap()
      app.buttons["Controller options"].tap(); app.buttons["Controller options"].tap()
      _ = try await waitFor { ($0["motion"] as? [[String: Any]] ?? []).contains { ($0["motion"] as? [String: Any])?["tilt"] as? String == "unavailable" } }
      menu(app); openMenuList(.help,app)
      let nameAction=app.descendants(matching:.any).matching(identifier:"lcd-row").matching(NSPredicate(format:"label MATCHES '^[0-9]+[.] Name.*' AND selected == true")).firstMatch
      for _ in 0..<64 where !nameAction.exists { app.buttons["dpad.down"].tap() }
      XCTAssertTrue(nameAction.waitForExistence(timeout:3),"The controller selects Name before confirming it.")
      XCTAssertFalse(app.buttons["join-clear"].exists,"Selecting the Name action does not open it before confirmation.")
      app.buttons["menu.start"].tap()
      XCTAssertTrue(app.buttons["join-clear"].waitForExistence(timeout:3))
      app.buttons["join-clear"].tap()
      app.buttons["join-key-shift:"].tap(); app.buttons["join-key-char:D"].tap()
      for character in "eniz" { app.buttons["join-key-char:"+String(character)].tap() }
      app.buttons["join-play"].tap()
      let namedState = try await waitFor { state in ((state["players"] as? [String: [[String: Any]]])?["main"] ?? []).contains { $0["connected"] as? Bool == true && $0["name"] as? String == "Deniz" } }
      let namedSeat = try XCTUnwrap(((namedState["players"] as? [String: [[String: Any]]])?["main"] ?? []).first { $0["connected"] as? Bool == true && $0["name"] as? String == "Deniz" }?["id"] as? String)
      app.buttons["Controller options"].tap()
      for target in ["old","oldJSON","timedJSON"] {
        app.terminate(); try await launch(app,target:target,tablet:tablet)
        XCTAssertFalse(app.alerts["What should the game call you?"].exists)
        let button = app.buttons["face.south"]
        XCTAssertTrue(button.waitForExistence(timeout:8))
        button.press(forDuration:0.7)
        let state = try await waitFor { state in (state["connections"] as? [[String: Any]] ?? []).last(where:{ $0["target"] as? String == target }).map { ($0["frames"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "input" }.count >= 2 } ?? false }
        let connection = try XCTUnwrap((state["connections"] as? [[String: Any]])?.last { $0["target"] as? String == target })
        let frames = connection["frames"] as? [[String: Any]] ?? []
        let inputs = frames.filter { $0["type"] as? String == "input" }
        if target.hasPrefix("old") {
          // Network status uses welcome.status, independently of the feature list.
          // This fixture still requests it; motion and view-result remain unnegotiated.
          XCTAssertFalse(frames.contains { $0["type"] as? String == "view-result" || $0["type"] as? String == "status" && $0["motion"] != nil })
          if target == "oldJSON" { XCTAssertFalse(frames.contains { $0["type"] as? String == "status" }) }
          XCTAssertTrue(inputs.allSatisfy { $0["at"] == nil && ($0["flags"] as? Int ?? 0)&32 == 0 })
          if target == "oldJSON" { XCTAssertTrue(inputs.allSatisfy { $0["binary"] == nil }) }
        } else {
          XCTAssertTrue(inputs.allSatisfy { $0["at"] is NSNumber && $0["binary"] == nil })
          XCTAssertTrue(zip(inputs,inputs.dropFirst()).contains { pair in pair.0["seq"] as? Int == pair.1["seq"] as? Int && pair.0["at"] as? Double == pair.1["at"] as? Double })
        }
        capture(target)
      }
      app.terminate(); try await launch(app,tablet:tablet)
      // Launch waits for UIKit to idle; verify the kept seat, then capture a fresh reconnect.
      _ = try await waitFor { state in ((state["players"] as? [String: [[String: Any]]])?["main"] ?? []).contains { $0["connected"] as? Bool == true && $0["id"] as? String == namedSeat && $0["name"] as? String == "Deniz" } }
      _ = try await request("/reconnect",[:])
      XCTAssertTrue(app.buttons["welcome-back"].waitForExistence(timeout:8))
      XCTAssertEqual(app.buttons["welcome-back"].label,"Welcome back, Deniz")
      capture("saved-name-resume")
    }
    let final = try await request("/state")
    let inputs = final["inputs"] as? [[String: Any]] ?? []
    XCTAssertTrue(inputs.contains { $0["target"] as? String == "main" && (($0["clock"] as? [String: Any])?["samples"] as? Int ?? 0) > 0 })
    XCTAssertEqual((final["errors"] as? [String]) ?? [],[])
  }
  @MainActor func testSettledClassicCapture() async throws {
    continueAfterFailure = false
    let context = try await request("/context")
    device = context["device"] as? String ?? "phone"
    XCUIDevice.shared.orientation = .landscapeRight
    let app = XCUIApplication()
    try await launch(app,tablet:device.hasPrefix("ipad"))
    defer { app.terminate() }
    try await stage("captions")
    try await useGameLayout(app)
    menu(app); openMenuList(.controls,app); row("Layout",app).tap()
    app.buttons["dpad.right"].tap(); app.buttons["dpad.right"].tap()
    try await closeMenu(app)
    capture("classic-captions-landscape")
    menu(app); openMenuList(.controls,app); row("Layout",app).tap()
    app.buttons["dpad.left"].tap(); app.buttons["dpad.left"].tap(); try await closeMenu(app)
  }
}
