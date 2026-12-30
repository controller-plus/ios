import XCTest
import UIKit

final class MixMatchUITests:XCTestCase {
  @MainActor private func launch(free:Bool=false,reset:Bool=true)->XCUIApplication {
    continueAfterFailure=false;XCUIDevice.shared.orientation = .landscapeLeft
    let app=XCUIApplication();app.launchArguments=["--capture","--screen","pad","--initial-mode","gamepad","-controller.layout","classic","-controller-labels","standard","-analytics.enabled","NO","-press.sound","off","-feedback.sound","NO"]
    if free{app.launchArguments.append("--free")};if reset{app.launchArguments.append("--reset-look")}
    app.launch();XCTAssertTrue(app.buttons["Controller options"].waitForExistence(timeout:10));return app
  }
  @MainActor private func row(_ name:String,_ app:XCUIApplication)->XCUIElement {
    app.descendants(matching:.any).matching(identifier:"lcd-row").matching(NSPredicate(format:"label MATCHES %@","^[0-9]+[.] "+NSRegularExpression.escapedPattern(for:name)+"(?:,.*)?$")).firstMatch
  }
  @MainActor private func select(_ name:String,_ app:XCUIApplication,by key:String = "dpad.down") {
    for _ in 0..<64 where !row(name,app).exists {app.buttons[key].tap()}
    XCTAssertTrue(row(name,app).exists,name);if !row(name,app).isSelected {row(name,app).tap()}
  }
  private func capture(_ name:String) {let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)}
  @MainActor func testAllFourPartRowsShareTheLookSection() {
    let app=launch();defer{app.terminate()};app.buttons["Controller options"].tap();openMenuList(.look,app)
    select("Body",app);app.buttons["dpad.right"].tap();app.buttons["dpad.right"].tap()
    select("Effect",app)
    for name in ["Body","Buttons","Screen","Effect"] {XCTAssertTrue(row(name,app).exists,name)}
    capture("ios-look-rows-all")
  }
  /// In the menu a mix that needs Pro stays (no four-second rollback); leaving the menu opens the
  /// Get Pro page once, and closing it without Pro brings the kept look back.
  @MainActor func testLookRowsHoldMixAndOfferProOnLeavingTheMenu() {
    let app=launch(free:true);defer{app.terminate()};app.buttons["Controller options"].tap();openMenuList(.look,app)
    select("Body",app);capture("ios-look-rows")
    app.buttons["dpad.right"].tap()
    XCTAssertTrue(row("Body",app).label.contains("Brick"),row("Body",app).label);capture("ios-free-preview")
    Thread.sleep(forTimeInterval:4.5)
    XCTAssertTrue(row("Body",app).label.contains("Brick"),"No rollback while editing in the menu")
    XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label CONTAINS[c] %@","part of Pro")).firstMatch.exists)
    let pro=app.otherElements["pro-controller"]
    // Back to the menu's first page keeps the mix; Back there leaves the menu.
    app.buttons["menu.select"].tap();XCTAssertFalse(pro.waitForExistence(timeout:1));app.buttons["menu.select"].tap()
    XCTAssertTrue(pro.waitForExistence(timeout:4));capture("ios-mix-pro-page")
    app.buttons["pro-close"].tap()
    XCTAssertTrue(pro.waitForNonExistence(timeout:4))
    app.buttons["Controller options"].tap();openMenuList(.look,app);select("Body",app)
    XCTAssertTrue(row("Body",app).label.contains("Classic"),row("Body",app).label)
    // Get Pro while a mix is held decides it the same way; the menu stays under the page.
    app.buttons["dpad.right"].tap();app.buttons["get-pro"].tap()
    XCTAssertTrue(pro.waitForExistence(timeout:4));app.buttons["pro-close"].tap();XCTAssertTrue(pro.waitForNonExistence(timeout:4))
    select("Body",app);XCTAssertTrue(row("Body",app).label.contains("Classic"),row("Body",app).label)
    // Once dismissed, leaving the menu shows no second page.
    app.buttons["menu.select"].tap();app.buttons["menu.select"].tap();Thread.sleep(forTimeInterval:1);XCTAssertFalse(pro.exists)
  }
  @MainActor func testOwnSwatchesSaveAndRecallAfterRelaunch() {
    let app=launch();app.buttons["Controller options"].tap();openMenuList(.look,app);select("Body",app)
    app.buttons["dpad.left"].tap();XCTAssertTrue(row("Colour",app).waitForExistence(timeout:3))
    select("Colour",app);app.buttons["dpad.right"].tap();capture("ios-own-body-swatches")
    app.buttons["menu.select"].tap();select("Buttons",app);app.buttons["dpad.left"].tap()
    XCTAssertTrue(row("Top",app).waitForExistence(timeout:3));select("Top",app);app.buttons["dpad.right"].tap();capture("ios-own-button-colours")
    app.buttons["menu.select"].tap();select("Save this look",app);app.buttons["menu.start"].tap()
    XCTAssertTrue(app.buttons["join-clear"].waitForExistence(timeout:3));app.buttons["join-clear"].tap()
    for ch in "sunset" {app.buttons["join-key-char:"+String(ch)].tap()};app.buttons["join-play"].tap()
    XCTAssertTrue(row("Save this look",app).waitForExistence(timeout:3),"back in the list it was saved from");select("Finish",app,by:"dpad.up");app.buttons["menu.start"].tap()
    XCTAssertTrue(row("sunset",app).waitForExistence(timeout:3));XCTAssertTrue(row("Mix",app).label.contains("Selected"));capture("ios-my-looks")
    app.terminate();let again=launch(reset:false);defer{again.terminate()};again.buttons["Controller options"].tap();openMenuList(.look,again);select("Finish",again)
    XCTAssertTrue(row("Finish",again).label.contains("Mix"));again.buttons["menu.start"].tap();XCTAssertTrue(row("sunset",again).exists)
    select("Classic",again);again.buttons["menu.start"].tap();select("sunset",again);again.buttons["menu.start"].tap()
    again.buttons["menu.select"].tap();XCTAssertTrue(row("Finish",again).label.contains("Mix"));capture("ios-saved-mix-recalled")
  }
}
