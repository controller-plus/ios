import XCTest

/// Run with a loopback settings fixture; the origin is configurable for isolated release runs.
final class SettingsUITests: XCTestCase {
  private let origin = ProcessInfo.processInfo.environment["CONTROLLER_PLUS_SETTINGS_ORIGIN"] ?? "http://127.0.0.1:47064"
  private func fixture(_ path: String, value: [String:Any]? = nil) throws -> [String:Any] {
    var url = URLComponents(string:origin+"/" + path)!
    if let value {
      url.queryItems = [URLQueryItem(name:"value",value:String(decoding:try JSONSerialization.data(withJSONObject:value),as:UTF8.self))]
    }
    return try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:try XCTUnwrap(url.url))) as? [String:Any])
  }
  @MainActor private func waitFor(_ predicate: ([String:Any]) -> Bool) async throws -> [String:Any] {
    for _ in 0..<80 {
      let state = try fixture("state")
      if predicate(state) { return state }
      try await Task.sleep(for:.milliseconds(100))
    }
    XCTFail("The app did not report the expected settings to the loopback host")
    return try fixture("state")
  }
  private func connections(_ state: [String:Any]) -> [[String:Any]] { state["connections"] as? [[String:Any]] ?? [] }
  private func rows(_ state: [String:Any]) -> [[String:Any]] { connections(state).last?["settings"] as? [[String:Any]] ?? [] }
  private func value(_ id: String, _ state: [String:Any]) -> String? { rows(state).first(where:{ $0["id"] as? String == id })?["value"] as? String }
  @MainActor func testRealSettingsFramesModeLabelsReconnectAndUnnegotiatedHost() async throws {
    continueAfterFailure = false
    _ = try fixture("reset")
    XCUIDevice.shared.orientation = .landscapeRight
    let app = XCUIApplication()
    app.launchArguments = ["--capture","--join",origin+"/#v=1&room=IOSDELTA&token=local-fixture-placeholder-token-0000"]
    app.launch()
    defer { app.terminate() }
    _ = try await waitFor { !self.rows($0).isEmpty }
    _ = try fixture("set",value:["mode":"gamepad","layout":"full","labels":"auto"])
    _ = try await waitFor { self.value("layout",$0) == "full" && self.value("labels",$0) == "auto" }
    XCTAssertTrue(app.buttons["face.south"].waitForExistence(timeout:5))
    XCTAssertEqual(app.buttons["face.south"].label,"Button B")
    let before = (connections(try fixture("state")).last?["frames"] as? [[String:Any]])?.count
    _ = try fixture("view",value:["kind":"gamepad","completeControls":true,"labels":"standard",
      "faceLabels":["face.south":"B","face.east":"A","face.west":"X","face.north":"Y"],"instruments":["rpm":0.8,"shift":true]])
    try await Task.sleep(for:.milliseconds(200))
    XCTAssertEqual((connections(try fixture("state")).last?["frames"] as? [[String:Any]])?.count,before)
    _ = try fixture("set",value:["labels":"standard","triggers":"off"])
    _ = try await waitFor { self.value("labels",$0) == "standard" && self.value("triggers",$0) == "off" }
    XCTAssertEqual(app.buttons["face.south"].label,"Button B","The host's swapped letters take priority over the player's label style.")
    _ = try fixture("set",value:["mode":"wheel","steering":"drag","wheel-turn":"135"])
    var state = try await waitFor { self.value("mode",$0) == "wheel" && self.value("wheel-turn",$0) == "135" }
    XCTAssertTrue(app.otherElements["wheel-mode"].waitForExistence(timeout:5))
    XCTAssertNil(value("layout",state)); XCTAssertEqual(value("steering",state),"drag")
    _ = try fixture("set",value:["mode":"flight","flying":"drag","pitch":"inverted","sensitivity":"25"])
    state = try await waitFor { self.value("mode",$0) == "flight" && self.value("sensitivity",$0) == "25" }
    XCTAssertTrue(app.otherElements["flight-mode"].waitForExistence(timeout:5))
    XCTAssertEqual(value("pitch",state),"inverted"); XCTAssertNil(value("wheel-turn",state))
    _ = try fixture("set",value:["mode":"gamepad","layout":"classic","labels":"standard"])
    _ = try await waitFor { self.value("mode",$0) == "gamepad" && self.value("layout",$0) == "classic" }
    // Local LCD changes take the same path and are reported back to this host.
    app.buttons["Controller options"].tap(); openMenuList(.controls,app)
    app.buttons["dpad.down"].tap()
    app.buttons["dpad.right"].tap()
    _ = try await waitFor { self.value("layout",$0) == "stick" }
    app.buttons["Button B"].tap(); app.buttons["Button B"].tap()
    _ = try fixture("reconnect?offer=1")
    state = try await waitFor { self.connections($0).count >= 2 && self.value("layout",$0) == "stick" }
    XCTAssertFalse((connections(state).last?["frames"] as? [[String:Any]] ?? []).isEmpty)
    _ = try fixture("reconnect?offer=0")
    _ = try await waitFor { self.connections($0).count >= 3 }
    try await Task.sleep(for:.milliseconds(400))
    _ = try fixture("set",value:["layout":"two","labels":"classic"])
    try await Task.sleep(for:.milliseconds(200))
    XCTAssertEqual(app.buttons["face.south"].label,"Button B","The host's letters remain after reconnecting without settings negotiation.")
    XCTAssertTrue(app.buttons["face.north"].exists)
    app.buttons["Controller options"].tap(); openMenuList(.controls,app)
    app.buttons["dpad.down"].tap(); app.buttons["dpad.right"].tap()
    try await Task.sleep(for:.milliseconds(200))
    state = try fixture("state")
    XCTAssertTrue((connections(state).last?["frames"] as? [[String:Any]] ?? []).isEmpty)
  }
}
