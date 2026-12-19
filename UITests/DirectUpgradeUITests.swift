import XCTest

/// Uses the disposable local relay/desktop fixture described in the task report.
final class DirectUpgradeUITests: XCTestCase {
  private func fixture(_ path: String, status expected: Int = 200) throws -> [String: Any] {
    let request = URLRequest(url: URL(string: "http://127.0.0.1:49033/" + path)!, timeoutInterval: 5)
    let done = expectation(description: path)
    var result: Result<[String: Any], Error>!
    URLSession.shared.dataTask(with: request) { data, response, error in
      defer { done.fulfill() }
      do {
        if let error { throw error }
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, expected)
        result = .success(try JSONSerialization.jsonObject(with: XCTUnwrap(data)) as! [String: Any])
      } catch { result = .failure(error) }
    }.resume()
    wait(for: [done], timeout: 6)
    return try result.get()
  }
  private func player() throws -> [String: Any]? {
    (try fixture("state")["players"] as? [[String: Any]])?.first { $0["connected"] as? Bool == true }
  }
  private func awaitPlayer(remote: Bool, timeout: Double = 20) throws -> [String: Any] {
    let end = Date().addingTimeInterval(timeout)
    while Date() < end {
      if let p = try player(), p["remote"] as? Bool == remote, p["pairing"] as? Bool == true,
        remote || p["handoff"] as? Bool != true { return p }
      Thread.sleep(forTimeInterval: 0.1)
    }
    XCTFail("Expected a paired \(remote ? "relay" : "direct") phone")
    return [:]
  }
  private func screenshot(_ name: String) {
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
  }
  @MainActor func testPairedPhoneUpgradesAndAnUnreachablePhoneStaysQuiet() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["DIRECT_UPGRADE_FIXTURE"] == "1", "Requires the task's local fixture")
    continueAfterFailure = false
    let app = XCUIApplication()
    _ = try fixture("unblock")
    let join = try XCTUnwrap(fixture("config")["join"] as? String)
    XCTAssertFalse(join.contains("key="), "Exercise migration from a leaf-only QR")
    app.launchArguments = ["--join", join, "--capture", "-controller-mode", "gamepad"]
    app.launch()
    let initial = try awaitPlayer(remote: false)
    let seat = try XCTUnwrap(initial["id"] as? String)
    XCTAssertTrue(app.buttons["face.south"].waitForExistence(timeout: 10))
    screenshot("direct-initial-pairing")
    // Drop the first QR connection in place: the pairing it just earned must authenticate
    // the fallback too, rather than joining the QR room as a second, unpaired seat.
    _ = try fixture("block")
    _ = try fixture("stage?name=relay-before-upgrade")
    XCTAssertEqual(try awaitPlayer(remote: true)["id"] as? String, seat)
    let lcd = app.descendants(matching: .any)["lcd"]
    XCTAssertTrue(lcd.waitForExistence(timeout: 5))
    let canonicalLCD = app.descendants(matching: .any).matching(identifier: "lcd")
      .matching(NSPredicate(format: "label CONTAINS[c] %@", "player " + String(seat.dropFirst()))).firstMatch
    XCTAssertTrue(canonicalLCD.waitForExistence(timeout: 5))
    screenshot("relay-before-upgrade")
    for kind in ["deck", "trackpad", "keyboard"] { _ = try fixture("choice?kind=" + kind, status: 409) }
    // Let the initial background probe fail, then open the *same* TLS listener.
    Thread.sleep(forTimeInterval: 3)
    let renewed = try fixture("reissue")
    XCTAssertEqual(renewed["sameKey"] as? Bool, true)
    XCTAssertEqual(renewed["differentLeaf"] as? Bool, true)
    _ = try fixture("stage?name=held-across-upgrade")
    _ = try fixture("feedback")
    _ = try fixture("unblock")
    // A real held touch crosses the background handshake and releases on the direct route.
    app.buttons["face.south"].press(forDuration: 15)
    let direct = try awaitPlayer(remote: false, timeout: 20)
    XCTAssertEqual(direct["id"] as? String, seat)
    XCTAssertEqual(direct["secure"] as? Bool, true)
    let end = Date().addingTimeInterval(5)
    while Date() < end, (try player()?["buttons"] as? [Double])?.contains(where: { $0 != 0 }) == true { Thread.sleep(forTimeInterval: 0.05) }
    XCTAssertTrue((try player()?["buttons"] as? [Double])?.allSatisfy { $0 == 0 } == true)
    _ = try fixture("verify-hold")
    XCTAssertFalse(lcd.label.localizedCaseInsensitiveContains("reconnecting"))
    XCTAssertTrue(lcd.label.localizedCaseInsensitiveContains("same wi-fi"), lcd.label)
    XCTAssertTrue(canonicalLCD.waitForExistence(timeout: 5))
    screenshot("direct-after-upgrade")
    for kind in ["deck", "trackpad", "keyboard"] {
      _ = try fixture("choice?kind=" + kind)
      Thread.sleep(forTimeInterval: 0.5)
      XCTAssertEqual((try player()?["view"] as? [String: Any])?["kind"] as? String, "surface")
      screenshot("direct-" + kind)
    }
    _ = try fixture("choice?kind=gamepad")
    // A separate real tap fits entirely inside a delayed authenticated welcome.
    _ = try fixture("block")
    XCTAssertEqual(try awaitPlayer(remote: true)["id"] as? String, seat)
    _ = try fixture("stage?name=tap-during-upgrade")
    _ = try fixture("unblock")
    let pendingEnd = Date().addingTimeInterval(20)
    var pending = false
    while Date() < pendingEnd {
      if try fixture("state")["pendingWelcome"] as? Bool == true { pending = true; break }
      Thread.sleep(forTimeInterval: 0.05)
    }
    XCTAssertTrue(pending)
    app.buttons["face.south"].tap()
    XCTAssertEqual(try awaitPlayer(remote: false)["id"] as? String, seat)
    _ = try fixture("verify-tap")
    app.terminate()
    _ = try fixture("block")
    _ = try fixture("stage?name=permanently-unreachable")
    app.launch()
    XCTAssertEqual(try awaitPlayer(remote: true)["id"] as? String, seat)
    XCTAssertTrue(canonicalLCD.waitForExistence(timeout: 5), "A different relay alias still displays the computer's seat")
    // Covers the initial, 10-second and 30-second retries without a visible reconnect.
    let quietEnd = Date().addingTimeInterval(45)
    while Date() < quietEnd {
      XCTAssertFalse(lcd.label.localizedCaseInsensitiveContains("reconnecting"), lcd.label)
      XCTAssertFalse((lcd.value as? String ?? "").localizedCaseInsensitiveContains("connecting"), lcd.value as? String ?? "")
      XCTAssertEqual(try player()?["remote"] as? Bool, true)
      Thread.sleep(forTimeInterval: 0.2)
    }
    screenshot("relay-stays-quiet")
    _ = try fixture("save")
    app.terminate()
  }
}
