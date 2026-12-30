import XCTest

final class LCDListUITests:XCTestCase {
  @MainActor func testTouchSelectsThenChangesAndBReturns() {
    let app=XCUIApplication()
    app.launchArguments=["--capture","--screen","options","--menu-group","LOOK","--reset-look"]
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
    // Finish opened its shelf of looks: B returns to the Look list, then to the first page, each time on the row it came from.
    func on(_ row:String) -> XCUIElement { rows.matching(NSPredicate(format:"label MATCHES %@ AND selected == true","^[0-9]+[.] "+row+".*")).firstMatch }
    app.buttons["Back"].firstMatch.tap()
    XCTAssertTrue(on("Finish").waitForExistence(timeout:3),"B returns to the Look list")
    app.buttons["Back"].firstMatch.tap()
    XCTAssertTrue(on("Look").waitForExistence(timeout:3),"and then to the first page")
  }
}
