import XCTest

final class SurfacePlaytestUITests: XCTestCase {
  @MainActor private func launch(_ demo: String, portrait: Bool = true) -> XCUIApplication {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = portrait ? .portrait : .landscapeRight
    let app = XCUIApplication()
    app.launchArguments = ["--capture","--initial-mode","remote","--screen","surface","--demo",demo,"--surface-test",
      "-orientation","device","-analytics.enabled","NO","-press.sound","off"]
    app.launch()
    XCTAssertTrue(app.buttons["surface.menu"].waitForExistence(timeout:10))
    addTeardownBlock { app.terminate() }
    return app
  }
  private func capture(_ name: String) {
    let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
  }
  @MainActor func testPortraitLockedDrawingUsesLandscapeAndMapsTheStrokeThroughItsRotation() throws {
    let app = launch("artist"), paper = app.otherElements["surface.paper"]
    XCTAssertGreaterThan(app.windows.firstMatch.frame.height,app.windows.firstMatch.frame.width)
    XCTAssertEqual(paper.frame.height/paper.frame.width,1.5,accuracy:0.02)
    for key in ["ink-0","ink-1","width-4","undo","clear"] {
      let frame = app.buttons["surface.key."+key].frame
      XCTAssertGreaterThanOrEqual(min(frame.width,frame.height),44-0.01,key)
    }
    app.buttons["surface.key.ink-1"].tap()
    paper.coordinate(withNormalizedOffset:CGVector(dx:0.2,dy:0.3)).press(forDuration:0.1,
      thenDragTo:paper.coordinate(withNormalizedOffset:CGVector(dx:0.75,dy:0.7)))
    let raw = try XCTUnwrap(app.staticTexts["surface.events"].value as? String)
    let frames = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [[String:Any]])
    let strokes = frames.filter { $0["event"] as? String == "stroke" }.compactMap { $0["payload"] as? [String:Any] }
    let first = try XCTUnwrap((strokes.first?["points"] as? [[Double]])?.first)
    XCTAssertEqual(first[0],0.3,accuracy:0.05); XCTAssertEqual(first[1],0.8,accuracy:0.05)
    XCTAssertEqual(strokes.first?["color"] as? String,"#e7604e")
    capture("portrait-locked-artist-drawn")
    app.buttons["surface.key.undo"].tap()
    XCTAssertTrue((paper.value as? String ?? "").hasPrefix("3 "))
    XCTAssertEqual(app.keyboards.count,0); XCTAssertEqual(app.scrollViews.count,0)
  }
  @MainActor func testPortraitVotesAndGuessKeysAreFullSizeAndSendTheirActions() throws {
    var app = launch("vampire")
    for key in ["p-b","p-c","p-d","p-e","commit"] {
      let frame = app.buttons["surface.key."+key].frame
      XCTAssertGreaterThanOrEqual(min(frame.width,frame.height),44-0.01,key)
    }
    XCTAssertFalse(app.buttons["surface.key.commit"].isEnabled)
    app.buttons["surface.key.p-b"].tap(); app.buttons["surface.key.commit"].tap()
    XCTAssertTrue((app.staticTexts["surface.events"].value as? String ?? "").contains("accuse"))
    capture("portrait-locked-vote"); app.terminate()
    app = launch("guess")
    for letter in ["c","a","t"] { app.buttons["surface.board.char:"+letter].tap() }
    XCTAssertEqual(app.staticTexts["surface.lcd"].value as? String,"cat")
    app.buttons["surface.board.enter:"].tap()
    XCTAssertEqual(app.staticTexts["surface.lcd"].value as? String,"")
    XCTAssertTrue((app.staticTexts["surface.events"].value as? String ?? "").contains("guess"))
    capture("portrait-locked-guess")
  }
  @MainActor func testLandscapeDrawingAndKeypadStillUseTheWholeController() {
    var app = launch("artist",portrait:false)
    let paper = app.otherElements["surface.paper"]
    XCTAssertEqual(paper.frame.width/paper.frame.height,1.5,accuracy:0.02)
    capture("landscape-artist"); app.terminate()
    app = launch("vault",portrait:false)
    for key in ["dial-0","d1","d9","d0","open"] {
      let frame = app.buttons["surface.key."+key].frame
      XCTAssertGreaterThanOrEqual(min(frame.width,frame.height),44-0.01,key)
    }
    app.buttons["surface.key.d9"].tap()
    XCTAssertTrue((app.staticTexts["surface.events"].value as? String ?? "").contains("dial"))
    capture("landscape-vault")
  }
}
