import XCTest

final class SurfaceUITests: XCTestCase {
  @MainActor private func launch(_ demo: String) -> XCUIApplication {
    XCUIDevice.shared.orientation = .landscapeRight
    let app = XCUIApplication()
    app.launchArguments = ["--screen","surface","--demo",demo,"--capture","--surface-test","-analytics.enabled","NO","-press.sound","off"]
    app.launch()
    XCTAssertTrue(app.staticTexts["surface.lcd"].waitForExistence(timeout:15))
    return app
  }
  @MainActor func testGuessSubmissionAndMenuReturn() throws {
    continueAfterFailure = false
    let app = launch("guess")
    for letter in ["c","a","t"] { app.buttons["surface.board.char:" + letter].tap() }
    XCTAssertEqual(app.staticTexts["surface.lcd"].value as? String,"cat")
    app.buttons["surface.menu"].tap()
    let row = app.descendants(matching:.any).matching(identifier:"lcd-row").matching(NSPredicate(format:"label MATCHES '^[0-9]+[.] Shape.*'")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout:3))
    app.buttons["Button B"].tap()
    XCTAssertTrue(app.buttons["surface.board.enter:"].waitForExistence(timeout:3))
    XCTAssertEqual(app.staticTexts["surface.lcd"].value as? String,"cat")
    app.buttons["surface.board.enter:"].tap()
    XCTAssertEqual(app.staticTexts["surface.lcd"].value as? String,"")
    let sent = try XCTUnwrap(app.staticTexts["surface.events"].value as? String)
    let events = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(sent.utf8)) as? [[String:Any]])
    let sentGuesses = events.filter { $0["event"] as? String == "guess" }; XCTAssertEqual(sentGuesses.count,1)
    XCTAssertEqual((sentGuesses[0]["payload"] as? [String:Any])?["text"] as? String,"cat")
    XCTAssertEqual(app.keyboards.count,0); XCTAssertEqual(app.scrollViews.count,0)
    let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot()); shot.name = "guess-submitted"; shot.lifetime = .keepAlways; add(shot)
    app.terminate()
  }
  @MainActor func testDrawAndUndo() throws {
    continueAfterFailure = false
    let app = launch("artist"), paper = app.otherElements["surface.paper"]
    XCTAssertTrue(paper.waitForExistence(timeout:3))
    let before = try XCTUnwrap(Int((paper.value as? String ?? "").components(separatedBy:" ")[0]))
    let start = paper.coordinate(withNormalizedOffset:CGVector(dx:0.2,dy:0.3)), end = paper.coordinate(withNormalizedOffset:CGVector(dx:0.75,dy:0.7))
    start.press(forDuration:0.1,thenDragTo:end)
    XCTAssertEqual(paper.value as? String,"\(before + 1) strokes")
    let sent = try XCTUnwrap(app.staticTexts["surface.events"].value as? String)
    let strokes = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(sent.utf8)) as? [[String:Any]])
    XCTAssertTrue(strokes.contains { $0["event"] as? String == "stroke" })
    for frame in strokes {
      let payload = try XCTUnwrap(frame["payload"] as? [String:Any]), points = try XCTUnwrap(payload["points"] as? [[Double]])
      XCTAssertGreaterThan(points.count,0); XCTAssertLessThanOrEqual(points.count,20)
    }
    app.buttons["surface.key.undo"].tap()
    XCTAssertEqual(paper.value as? String,"\(before) strokes")
    let after = try XCTUnwrap(app.staticTexts["surface.events"].value as? String)
    let events = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(after.utf8)) as? [[String:Any]])
    let undo = try XCTUnwrap(events.last); XCTAssertEqual(undo["event"] as? String,"undo")
    XCTAssertEqual((undo["payload"] as? [String:Any])?["stroke"] as? Int,(strokes[0]["payload"] as? [String:Any])?["stroke"] as? Int)
    XCTAssertEqual(app.keyboards.count,0); XCTAssertEqual(app.scrollViews.count,0)
    let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot()); shot.name = "artist-undone"; shot.lifetime = .keepAlways; add(shot)
    app.terminate()
  }
  @MainActor func testHeldButtonSelectionAndTrackpadDispatch() throws {
    continueAfterFailure = false
    var app = launch("vault-sync")
    let hold = app.buttons["surface.key.hold"]
    hold.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.4,thenDragTo:app.staticTexts["surface.lcd"].coordinate(withNormalizedOffset:CGVector(dx:0.2,dy:0.5)))
    var json = try XCTUnwrap(app.staticTexts["surface.events"].value as? String)
    var frames = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(json.utf8)) as? [[String:Any]])
    let inputs = frames.filter { $0["type"] as? String == "input" }.compactMap { $0["buttons"] as? [Double] }
    XCTAssertTrue(inputs.contains { $0.first == 1 }); XCTAssertEqual(inputs.last?.first,0)
    app.terminate()
    app = launch("vampire")
    XCTAssertEqual(app.buttons.matching(identifier:"surface.menu").count,1)
    XCTAssertEqual(app.staticTexts["surface.secret"].value as? String,"")
    XCTAssertFalse(app.buttons["surface.key.commit"].isEnabled)
    app.buttons["surface.key.p-b"].tap(); app.buttons["surface.key.commit"].tap()
    json = try XCTUnwrap(app.staticTexts["surface.events"].value as? String)
    frames = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(json.utf8)) as? [[String:Any]])
    XCTAssertEqual(frames.last?["event"] as? String,"accuse"); XCTAssertEqual((frames.last?["payload"] as? [String:Any])?["target"] as? String,"b")
    app.terminate()
    app = launch("trackpad")
    let trackpad = app.otherElements["surface.trackpad"]
    trackpad.tap()
    trackpad.coordinate(withNormalizedOffset:CGVector(dx:0.3,dy:0.3)).press(forDuration:0.6,thenDragTo:trackpad.coordinate(withNormalizedOffset:CGVector(dx:0.7,dy:0.6)))
    json = try XCTUnwrap(app.staticTexts["surface.events"].value as? String)
    frames = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(json.utf8)) as? [[String:Any]])
    XCTAssertTrue(frames.contains { $0["event"] as? String == "pointer" })
    let clicks = frames.filter { $0["event"] as? String == "click" }.compactMap { $0["payload"] as? [String:Any] }
    XCTAssertEqual(clicks.count,4); XCTAssertEqual(clicks.last?["down"] as? Bool,false)
    app.terminate()
  }

}

/// Runs only against the disposable desktop runtime and recording helper on the task ports.
final class SurfaceSwitchTypingUITests: XCTestCase {
  private var base: String { "http://127.0.0.1:" + (phase == "baseline" ? "49512" : "49515") + "/" }
  private var phase: String { ProcessInfo.processInfo.environment["SURFACE_SWITCH_PHASE"] ?? "" }
  private func state(_ path: String = "") throws -> [String:Any] {
    try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:URL(string:base+path)!)) as? [String:Any])
  }
  @MainActor func testPictures() throws {
    try XCTSkipUnless(phase == "after","Needs the local recording desktop fixture")
    continueAfterFailure = false
    let device = ProcessInfo.processInfo.environment["SURFACE_DEVICE"] ?? "iphone"
    for skin in ["classic","indigo"] {
      _ = try state("phase?name="+device+"-pictures&mode=keyboard")
      let join = try XCTUnwrap(state()["join"] as? String), app = XCUIApplication()
      app.launchArguments = ["--capture","--join",join,"--skin",skin,"-player-name","Surface test","-orientation","device","-press.sound","off","-feedback.sound","NO","-analytics.enabled","NO"]
      app.launch()
      XCTAssertTrue(app.buttons["surface.quick.surface-switch"].waitForExistence(timeout:15))
      for portrait in [false,true] {
        XCUIDevice.shared.orientation = portrait ? .portrait : .landscapeLeft
        let rotated = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in let r=app.windows.firstMatch.frame;return (r.height>r.width) == portrait },object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[rotated],timeout:8),.completed)
        for mode in ["trackpad","keyboard"] {
          _ = try state("choose?mode="+mode)
          let target = mode == "keyboard" ? app.buttons["surface.board.char:a"] : app.otherElements["surface.trackpad"]
          XCTAssertTrue(target.waitForExistence(timeout:5))
          XCTAssertTrue(app.staticTexts["surface.lcd"].waitForExistence(timeout:20))
          Thread.sleep(forTimeInterval:1.5)
          let quick = app.buttons["surface.quick.surface-switch"], menu = app.buttons["surface.menu"]
          XCTAssertGreaterThanOrEqual(min(quick.frame.width,quick.frame.height),43.9)
          XCTAssertGreaterThanOrEqual(min(menu.frame.width,menu.frame.height),43.9)
          let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=device+"-"+skin+"-"+mode+"-"+(portrait ? "portrait" : "landscape");shot.lifetime = .keepAlways;add(shot)
        }
      }
      app.terminate()
    }
  }
  @MainActor func testRealDesktopKeyboard() throws {
    try XCTSkipIf(phase.isEmpty,"Needs the local recording desktop fixture")
    continueAfterFailure = false
    _ = try state("phase?name=ios-"+phase)
    let config = try state(), join = try XCTUnwrap(config["join"] as? String)
    let cursor = (config["frames"] as? [[String:Any]] ?? []).count
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = XCUIApplication()
    app.launchArguments = ["--capture","--join",join,"-player-name","Surface test","-orientation","device","-press.sound","off","-feedback.sound","NO","-analytics.enabled","NO"]
    app.launch(); defer { app.terminate() }
    XCTAssertTrue(app.buttons["surface.board.char:a"].waitForExistence(timeout:15))
    app.buttons["surface.board.char:a"].tap(); app.buttons["surface.board.char:b"].tap()
    XCTAssertTrue(app.staticTexts["surface.lcd"].waitForExistence(timeout:12))
    XCTAssertEqual(app.staticTexts["surface.lcd"].value as? String,"ab")
    let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name="ios-"+phase+"-typed-ab";shot.lifetime = .keepAlways;add(shot)
    let before = try state(), frames = before["frames"] as? [[String:Any]] ?? []
    let sent = Array(frames.dropFirst(cursor)).filter { $0["phase"] as? String == "ios-"+phase && $0["direction"] as? String == "phone-to-desktop" }.compactMap { $0["frame"] as? [String:Any] }.filter { $0["type"] as? String == "event" }
    if phase == "baseline" || phase == "legacy-new" {
      XCTAssertFalse(sent.contains { $0["event"] as? String == "type-text" })
      app.buttons["surface.board.enter:"].tap()
      Thread.sleep(forTimeInterval:0.3)
      let after = try state(), all = after["frames"] as? [[String:Any]] ?? []
      XCTAssertTrue(Array(all.dropFirst(cursor)).contains { e in let f=e["frame"] as? [String:Any];return e["phase"] as? String == "ios-"+phase && e["direction"] as? String == "desktop-to-helper" && f?["action"] as? String == "text" && f?["text"] as? String == "ab" })
    } else {
      XCTAssertEqual(sent.filter { $0["event"] as? String == "keyboard-input" }.count,2)
      XCTAssertEqual(app.buttons["surface.board.enter:"].label,"Enter")
      for id in ["tab","esc","enter"] { app.buttons["surface.key."+id].tap() }
      app.buttons["surface.key.arrow-left"].press(forDuration:0.65)
      Thread.sleep(forTimeInterval:0.2)
      let keys = ((try state()["frames"] as? [[String:Any]]) ?? []).dropFirst(cursor).filter { $0["direction"] as? String == "desktop-to-helper" }.compactMap { $0["frame"] as? [String:Any] }.filter { $0["down"] as? Bool == true }.compactMap { $0["key"] as? String }
      for key in ["Tab","Escape","Enter","ArrowLeft"] { XCTAssertTrue(keys.contains(key),"Missing real key "+key) }
      XCTAssertGreaterThanOrEqual(keys.filter { $0 == "ArrowLeft" }.count,3)
      XCTAssertTrue(app.buttons["surface.quick.surface-switch"].exists)
      app.buttons["surface.quick.surface-switch"].tap()
      XCTAssertTrue(app.otherElements["surface.trackpad"].waitForExistence(timeout:3))
      app.buttons["surface.quick.surface-switch"].tap()
      XCTAssertTrue(app.buttons["surface.board.char:a"].waitForExistence(timeout:3))
    }
    let data = try JSONSerialization.data(withJSONObject:state(),options:[.prettyPrinted,.sortedKeys])
    let wire = XCTAttachment(data:data,uniformTypeIdentifier:"public.json");wire.name="ios-"+phase+"-wire";wire.lifetime = .keepAlways;add(wire)
  }
}

/// Combined app/desktop check. Opt in only with the local recording fixture.
final class IntegratedConnectionSurfaceUITests: XCTestCase {
  private func request(_ path:String) throws -> [String:Any] {
    try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:URL(string:"http://127.0.0.1:49662/"+path)!)) as? [String:Any])
  }
  private func until(_ message:String,_ test:() throws -> Bool) throws {
    for _ in 0..<160 { if try test() { return };Thread.sleep(forTimeInterval:0.05) };XCTFail(message)
  }
  private func capture(_ name:String) {
    let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)
  }
  @MainActor func testPairingReconnectTypingAccentsSwitchAndDetails() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["INTEGRATE_TRUTH"]=="1")
    continueAfterFailure=false
    _ = try request("reset")
    let join=try XCTUnwrap(request("config")["join"] as? String)
    XCUIDevice.shared.orientation = .portrait
    let app=XCUIApplication();app.launchArguments=["--capture","--initial-mode","gamepad","--join",join,"-player-name","Integration iPhone","-orientation","device","-press.sound","off","-feedback.sound","NO","-analytics.enabled","NO"]
    app.launch();defer{app.terminate();_ = try? request("save")}
    try until("Waiting phone missing") { (try self.request("state")["seats"] as? [[String:Any]])?.contains{$0["approved"] as? Bool == false} == true }
    capture("ios-waiting")
    _ = try request("approve")
    try until("Pairing did not arrive on the existing socket") {
      let state=try self.request("state");return state["sockets"] as? Int == 1 && (state["seats"] as? [[String:Any]])?.contains{$0["paired"] as? Bool == true && $0["approved"] as? Bool == true} == true
    }
    _ = try request("choose?kind=keyboard")
    XCTAssertTrue(app.buttons["surface.board.char:a"].waitForExistence(timeout:12))
    app.buttons["surface.board.char:a"].tap();app.buttons["surface.board.char:b"].tap()
    // Hold e and slide onto its second painted alternate (é). XCUITest taps
    // coordinates; tapping the overlapping spoken control would just type e.
    let e=app.buttons["surface.board.char:e"], r=e.frame, window=app.windows.firstMatch.frame
    let scale=min(window.width/940,window.height/450), gap=6*scale
    let size=min(max(44,r.width),64*scale), width=7*size+6*gap
    let centred=max(8*scale,min(window.width-8*scale-width,r.midX-width/2))
    let y=max(8*scale,min(window.height-8*scale-size,r.minY-gap-size-gap))
    // The row keeps 6 units clear of the round MENU and quick keys: where its centred place is
    // taken it stands just left or right of them, whichever clear place is nearer.
    let round=[app.buttons["surface.menu"].frame,app.buttons["surface.quick.surface-switch"].frame]
    func blocked(_ at:CGFloat) -> Bool { round.contains { at < $0.maxX+gap && at+width > $0.minX-gap && y < $0.maxY+gap && y+size > $0.minY-gap } }
    var sides:[CGFloat]=[];for key in round { sides.append(key.minX-gap-width);sides.append(key.maxX+gap) }
    sides=sides.filter { $0 >= 8*scale && $0 <= window.width-8*scale-width && !blocked($0) }
    let x=blocked(centred) ? try XCTUnwrap(sides.min { abs($0-centred) < abs($1-centred) },"The accent row wraps here; this check follows one row only") : centred
    let alternate=app.coordinate(withNormalizedOffset:.zero).withOffset(CGVector(dx:x+size+gap+size/2,dy:y+size/2))
    e.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.6,thenDragTo:alternate)
    capture("ios-keyboard-accent-selected-held-portrait")
    capture("ios-keyboard-live-held-portrait")
    app.buttons["surface.quick.surface-switch"].tap()
    XCTAssertTrue(app.otherElements["surface.trackpad"].waitForExistence(timeout:4));capture("ios-trackpad-held-portrait")
    let pad=app.otherElements["surface.trackpad"]
    pad.coordinate(withNormalizedOffset:CGVector(dx:0.4,dy:0.4)).press(forDuration:0.1,thenDragTo:pad.coordinate(withNormalizedOffset:CGVector(dx:0.6,dy:0.5)))
    Thread.sleep(forTimeInterval:0.35);app.buttons["surface.quick.surface-switch"].tap()
    XCTAssertTrue(app.buttons["surface.board.char:a"].waitForExistence(timeout:4))
    XCUIDevice.shared.orientation = .landscapeLeft
    capture("ios-keyboard-held-landscape")
    app.buttons["surface.menu"].tap(); openMenuList(.help,app)
    // Connection details uses the controller's orientation policy.
    let details=app.descendants(matching:.any).matching(identifier:"lcd-row").matching(NSPredicate(format:"label MATCHES '^[0-9]+[.] Connection details.*'")).firstMatch
    for _ in 0..<40 where !details.exists { app.buttons["dpad.down"].tap() }
    XCTAssertTrue(details.exists);details.tap()
    XCTAssertTrue(app.otherElements["support-controller"].waitForExistence(timeout:4));capture("ios-connection-details")
    app.terminate();app.launch()
    XCTAssertTrue(app.buttons["surface.board.char:a"].waitForExistence(timeout:15))
    let mark=(try request("state")["frames"] as? [[String:Any]] ?? []).count
    _ = try request("restart")
    try until("Saved pairing did not reconnect after desktop restart") {
      let s=try self.request("state");return (s["seats"] as? [[String:Any]])?.contains{$0["paired"] as? Bool == true && $0["approved"] as? Bool == true && $0["connected"] as? Bool == true} == true
    }
    XCTAssertTrue(app.buttons["surface.board.char:a"].waitForExistence(timeout:15));app.buttons["surface.board.char:a"].tap();capture("ios-reconnected-keyboard")
    let frames=try request("state")["frames"] as? [[String:Any]] ?? []
    let outgoing=frames.filter{$0["direction"] as? String == "desktop-to-phone"}.compactMap{$0["frame"] as? [String:Any]}
    XCTAssertFalse(outgoing.contains{$0["type"] as? String == "error"})
    XCTAssertFalse(frames.contains{let f=$0["frame"] as? [String:Any];return $0["direction"] as? String == "close" && f?["reason"] as? String == "Let in"})
    let welcomes=frames.dropFirst(mark).compactMap{$0["frame"] as? [String:Any]}.filter{$0["type"] as? String == "welcome"}
    XCTAssertFalse(welcomes.contains{$0["pending"] as? Bool == true || $0["pairingCode"] != nil})
    let edits=frames.filter{$0["direction"] as? String == "desktop-to-helper"}.compactMap{$0["frame"] as? [String:Any]}.filter{$0["action"] as? String == "edit"}
    XCTAssertTrue(edits.contains{$0["text"] as? String == "a"});XCTAssertTrue(edits.contains{$0["text"] as? String == "é"})
  }
}
