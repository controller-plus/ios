import XCTest
import UIKit

final class LooksPolishUITests:XCTestCase {
  /// Keeps a screenshot with the run, and as a PNG in POLISH_OUT (a host folder) when it is set.
  private func keep(_ shot:XCUIScreenshot,_ name:String) {
    let a=XCTAttachment(screenshot:shot);a.name=name;a.lifetime = .keepAlways;add(a)
    if let out=ProcessInfo.processInfo.environment["POLISH_OUT"] {
      let dir=URL(fileURLWithPath:out);try? FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
      try? shot.pngRepresentation.write(to:dir.appendingPathComponent(name+".png"))
    }
  }
  @MainActor func testFinishPreviewsProAndCancelThroughRealControls() {
    continueAfterFailure=false;XCUIDevice.shared.orientation = .landscapeLeft
    let app=XCUIApplication();app.launchArguments=["--capture","--screen","pad","--initial-mode","gamepad","--reset-look","--free","-controller-labels","standard","-analytics.enabled","NO","-press.sound","off"]
    app.launch();defer{app.terminate()}
    XCTAssertTrue(app.buttons["Controller options"].waitForExistence(timeout:10));app.buttons["Controller options"].tap();openMenuList(.look,app)
    func row(_ title:String)->XCUIElement {app.descendants(matching:.any).matching(identifier:"lcd-row").matching(NSPredicate(format:"label MATCHES %@","^[0-9]+[.] "+NSRegularExpression.escapedPattern(for:title)+"(?:,.*)?$")).firstMatch}
    for _ in 0..<64 where !row("Finish").exists {app.buttons["dpad.down"].tap()}
    if !row("Finish").isSelected {row("Finish").tap()};app.buttons["face.south"].tap()
    XCTAssertTrue(row("Classic").waitForExistence(timeout:3))
    let saved=app.otherElements["controller-pad"].screenshot().pngRepresentation
    // Right turns a page of the looks; a tap on one shows it on the controller.
    for _ in 0..<16 where !row("Cherry").exists {app.buttons["dpad.right"].tap()}
    XCTAssertTrue(row("Cherry").exists);if !row("Cherry").isSelected {row("Cherry").tap()};XCTAssertTrue(row("Cherry").isSelected)
    keep(XCUIScreen.main.screenshot(),"ios-chooser-pro-highlight")
    XCTAssertNotEqual(app.otherElements["controller-pad"].screenshot().pngRepresentation,saved)
    // Scrolling does not start the four-second mix-preview timeout.
    Thread.sleep(forTimeInterval:4.2);XCTAssertTrue(row("Cherry").isSelected)
    app.buttons["face.south"].tap();XCTAssertTrue(app.otherElements["pro-controller"].waitForExistence(timeout:4))
    keep(XCUIScreen.main.screenshot(),"ios-chooser-pro-page")
    app.buttons["pro-close"].tap();XCTAssertTrue(row("Cherry").waitForExistence(timeout:4))
    app.buttons["face.east"].tap();XCTAssertTrue(row("Finish").label.contains("Classic"))
    app.buttons["face.south"].tap();app.buttons["dpad.down"].tap();XCTAssertTrue(row("Brick").isSelected)
    app.buttons["face.south"].tap();app.buttons["dpad.right"].tap();app.buttons["face.east"].tap()
    XCTAssertTrue(row("Finish").label.contains("Brick"),"B restores the last saved finish, including a choice made in this list")
    app.terminate();app.launchArguments.removeAll{$0=="--reset-look"};app.launch()
    XCTAssertTrue(app.buttons["Controller options"].waitForExistence(timeout:10));app.buttons["Controller options"].tap();openMenuList(.look,app)
    for _ in 0..<64 where !row("Finish").exists {app.buttons["dpad.down"].tap()}
    XCTAssertTrue(row("Finish").label.contains("Brick"))
  }
  /// Pictures only, for a person to look at: TEST_RUNNER_TEST_PICTURES=1.
  @MainActor func testCaptureBothRemoteHands() throws {
    guard ProcessInfo.processInfo.environment["TEST_PICTURES"] == "1" else { throw XCTSkip("Takes pictures only: set TEST_RUNNER_TEST_PICTURES=1") }
    continueAfterFailure=false;XCUIDevice.shared.orientation = .portrait
    for hand in ["right","left"] {
      let app=XCUIApplication();app.launchArguments=["--capture","--screen","remote","--initial-mode","remote","--skin","galaxy","-remote.hand",hand,"-remote.stick","YES","-analytics.enabled","NO"]
      app.launch();XCTAssertTrue(app.buttons["remote-menu"].waitForExistence(timeout:8))
      keep(XCUIScreen.main.screenshot(),"ios-remote-"+hand);app.terminate()
    }
  }

}
