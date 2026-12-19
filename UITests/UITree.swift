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
