import XCTest

/// The app's accessibility tree read in one trip to the app (XCUIElement.snapshot()): every
/// element's identifier, type, frame, label, value and state together, where a query per element
/// costs a trip each. For checks over many elements at one moment.
@MainActor struct UITree {
  let elements: [XCUIElementSnapshot]
  init(_ app: XCUIApplication) throws {
    var out = [XCUIElementSnapshot]()
    func walk(_ e: XCUIElementSnapshot) { out.append(e); e.children.forEach(walk) }
    walk(try app.snapshot())
    elements = out
  }
  /// The first element with this identifier (depth first, as a query's firstMatch), of `type` if given.
  func first(_ identifier: String, _ type: XCUIElement.ElementType? = nil) -> XCUIElementSnapshot? {
    elements.first { $0.identifier == identifier && (type == nil || $0.elementType == type) }
  }
  func all(_ type: XCUIElement.ElementType) -> [XCUIElementSnapshot] { elements.filter { $0.elementType == type } }
}

/// Screenshots attached for a person to look at. Tests check what they check without them;
/// TEST_RUNNER_TEST_PICTURES=1 attaches them as before. A failing UI test still gets XCTest's own.
enum UIPictures {
  static let wanted = ProcessInfo.processInfo.environment["TEST_PICTURES"] == "1"
}

/// Waits until `condition` holds, asking again every 50 ms (an XCTNSPredicateExpectation asks
/// about once a second). False, and a failure, after `timeout`.
@MainActor @discardableResult
func waitUntil(_ timeout: TimeInterval = 8, _ message: String = "Timed out waiting", file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) -> Bool {
  let end = Date().addingTimeInterval(timeout)
  while !condition() {
    if Date() >= end { XCTFail(message, file: file, line: line); return false }
    Thread.sleep(forTimeInterval: 0.05)
  }
  return true
}

/// The menu's first page has the rows people open the menu for. Every setting stands in one of the
/// four lists behind it.
enum MenuList: String { case controls = "Controls", look = "Look", feel = "Sound and vibration", help = "Help and more" }

/// Opens one of the four lists from the menu's first page as a player does: down to it, then OK.
/// Back returns to the first page, and Back there closes the menu.
@MainActor func openMenuList(_ list: MenuList, _ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
  let rows = app.descendants(matching: .any).matching(identifier: "lcd-row")
  let row = rows.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]+[.] " + list.rawValue + "(?:,.*)?$")).firstMatch
  XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5), "The menu is open", file: file, line: line)
  for _ in 0..<24 where !row.exists { app.buttons["dpad.down"].tap() }
  XCTAssertTrue(row.exists, list.rawValue, file: file, line: line)
  if !row.isSelected { row.tap() }
  app.buttons["menu.start"].tap()
  XCTAssertTrue(row.waitForNonExistence(timeout: 3), "OK opens " + list.rawValue, file: file, line: line)
}
