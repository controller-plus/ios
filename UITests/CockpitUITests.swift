import XCTest

/// A real round with a game's own wheel and its list on the menu pad: the app joins a Car Demo that runs
/// in a browser on this Mac, and every step is checked on both ends. A helper holds that page open and
/// answers on 127.0.0.1: /link is the room's join link, /state what the car does, /shot takes a picture of
/// the page and of the phone, /pause opens the game's list from the page a little later, /held says which
/// buttons the phone held just before that and just after, /leave closes the page.
/// TEST_RUNNER_COCKPIT_ROUND is the helper's address.
final class CockpitUITests: XCTestCase {
  private var helper = ""
  override func setUpWithError() throws {
    helper = ProcessInfo.processInfo.environment["COCKPIT_ROUND"] ?? ""
    try XCTSkipIf(helper.isEmpty, "Needs a Car Demo in a browser and its helper")
    continueAfterFailure = false
  }
  @discardableResult private func ask(_ path: String) throws -> [String: Any] {
    let url = try XCTUnwrap(URL(string: helper + path))
    return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any], path)
  }
  /// What the car does now. The menu is the row chosen on the page, and -1 while none is open.
  private func car(_ key: String) -> Double { ((try? ask("/state"))?[key] as? NSNumber)?.doubleValue ?? -100 }

  @MainActor func testACarIsDrivenAndPutBackOnTheRoad() throws {
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication(), link = try XCTUnwrap(ask("/link")["link"] as? String)
    app.launchArguments = ["--capture", "--free", "-player-name", "Ada", "-press.sound", "off", "-feedback.sound", "NO", "-analytics.enabled", "NO", "--join", link]
    app.launch()
    defer { app.terminate() }
    let key = { (id: String) in app.buttons[id].firstMatch }
    let rows = app.descendants(matching: .any).matching(identifier: "lcd-row")

    // The game's own wheel: its two buttons and START, and nothing it does not use.
    XCTAssertTrue(key("wheel.button2").waitForExistence(timeout: 30), "the car's wheel is on the phone")
    XCTAssertEqual(key("wheel.button2").label, "DRIFT"); XCTAssertEqual(key("wheel.button0").label, "BOOST")
    for id in ["wheel.dpad", "wheel.select", "wheel.l", "wheel.r", "wheel.button1", "wheel.button3"] { XCTAssertFalse(key(id).exists, id) }
    Thread.sleep(forTimeInterval: 3)
    try ask("/shot?name=1-wheel&after=0")

    // The gas stays where the thumb leaves it, so the thumb is free for BOOST.
    let gas = key("wheel.gas")
    gas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: gas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)))
    waitUntil(10, "the car drives") { car("speed") > 12 }
    let full = car("nitro")
    try ask("/shot?name=2-boost&after=900")
    key("wheel.button0").press(forDuration: 1.8)
    XCTAssertLessThan(car("nitro"), full - 0.3, "BOOST burns the tank for as long as it is held")
    try ask("/shot?name=3-drift&after=600")
    key("wheel.button2").press(forDuration: 1.2)
    try ask("/shots")

    // The game opens its list while BOOST is held and the gas is on: the phone lets go of both at once,
    // although the thumb is still down.
    try ask("/pause?after=900")
    key("wheel.button0").press(forDuration: 2.6)
    let held = try ask("/held")
    XCTAssertEqual(held["before"] as? [Int], [0, 7]); XCTAssertEqual(held["after"] as? [Int], [])
    XCTAssertTrue(rows.firstMatch.exists); XCTAssertEqual(car("menu"), 0, "the thumb that comes up chooses nothing")
    key("face.south").tap()
    waitUntil(5, "back to the road") { car("menu") == -1 }
    XCTAssertTrue(key("wheel.start").waitForExistence(timeout: 5))

    // START: the list stands on the phone and on the page, and the arrows move both.
    key("wheel.start").tap()
    XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5), "the list is on the phone")
    waitUntil(5, "and on the page") { car("menu") == 0 }
    XCTAssertEqual(rows.allElementsBoundByIndex.map { $0.label }, ["1. RESUME", "2. RESET CAR", "3. CHANGE VIEW, BEHIND"])
    XCTAssertFalse(key("menu.select").exists); XCTAssertFalse(key("wheel.gas").exists)
    key("dpad.down").tap()
    waitUntil(5, "one row down") { car("menu") == 1 }
    waitUntil(5, "also on the phone") { rows.element(boundBy: 1).isSelected }
    try ask("/shot?name=4-menu"); try ask("/shots")

    // The check key chooses RESET CAR: the car is back on the road and the wheel back on the phone.
    let resets = car("resets")
    key("face.east").tap()
    waitUntil(5, "RESET CAR") { car("resets") == resets + 1 && car("menu") == -1 }
    try ask("/shot?name=5-reset")
    XCTAssertTrue(key("wheel.start").waitForExistence(timeout: 5)); XCTAssertFalse(rows.firstMatch.exists)
    try ask("/shots")

    // The same by a tap on the row itself, and the back key leaves everything as it is.
    key("wheel.start").tap(); XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
    rows.element(boundBy: 1).tap()
    waitUntil(5, "a tap on RESET CAR") { car("resets") == resets + 2 && car("menu") == -1 }
    XCTAssertTrue(key("wheel.start").waitForExistence(timeout: 5))
    key("wheel.start").tap(); XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
    key("face.south").tap()
    waitUntil(5, "back") { car("menu") == -1 }
    XCTAssertTrue(key("wheel.start").waitForExistence(timeout: 5)); XCTAssertEqual(car("resets"), resets + 2)

    // With the game its list goes too, and nothing stays held.
    key("wheel.start").tap(); XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
    try ask("/leave")
    XCTAssertTrue(rows.firstMatch.waitForNonExistence(timeout: 30), "no game, no list of a game")
    let start = key("wheel.start")
    waitUntil(10, "START is the way out") { start.exists && start.label == "Disconnect" }
    try ask("/shot?name=6-gone"); try ask("/shots")
    start.tap()
    waitUntil(10, "the room is left") { !start.exists || start.label != "Disconnect" }
    try ask("/shot?name=7-home&after=800"); try ask("/shots")
  }
}
