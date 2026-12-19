import XCTest

final class LCDListUITests:XCTestCase {
  @MainActor func testTouchSelectsThenChangesAndBReturns() {
    let app=XCUIApplication()
    app.launchArguments=["--capture","--screen","options"]
    app.launch()
    defer { app.terminate() }
    let rows=app.descendants(matching:.any).matching(identifier:"lcd-row")
    XCTAssertTrue(rows.firstMatch.waitForExistence(timeout:8))
    let first=rows.element(boundBy:0), before=first.label
    first.coordinate(withNormalizedOffset:CGVector(dx:0.85,dy:0.5)).tap()
    XCTAssertNotEqual(rows.element(boundBy:0).label,before,"The selected row's right half changes its value")
    let second=rows.element(boundBy:1), value=second.label
    second.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
    XCTAssertEqual(rows.element(boundBy:1).label,value,"The first tap selects")
    app.buttons["Button B"].firstMatch.tap()
    XCTAssertFalse(rows.firstMatch.label.contains("Shape"))
  }
}
