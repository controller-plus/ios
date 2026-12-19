import UIKit
import XCTest

/// Independent release-gate checks over local WebSockets, including real pinned TLS.
final class AppIntegrationFixesUITests: XCTestCase {
  override func setUpWithError() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_INTEGRATION_FIXTURE"] == "1","Run the local integration fixtures")
  }
  private let base="http://127.0.0.1:49045/"
  private func request(_ path:String) throws -> [String:Any] {
    try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:URL(string:base+path)!)) as? [String:Any])
  }
  private func capture(_ name:String,_ app:XCUIApplication) {
    let screenshot=XCUIScreen.main.screenshot().image
    let image=UIGraphicsImageRenderer(size:screenshot.size).image { context in
      screenshot.draw(at:.zero)
      if name.hasPrefix("R1") {
        let frame=app.buttons["connection-status"].frame
        UIColor.black.setFill();context.fill(frame)
        ("J1 · WAITING FOR APPROVAL\nMATCH CODE [REDACTED]" as NSString).draw(in:frame.insetBy(dx:8,dy:8),withAttributes:[.font:UIFont.monospacedSystemFont(ofSize:12,weight:.bold),.foregroundColor:UIColor.white])
      }
    }
    let shot=XCTAttachment(image:image);shot.name=name;shot.lifetime = .keepAlways;add(shot)

  }
  @MainActor private func launch(_ mode:String,scenario:String="normal",tls:Bool=false) throws -> XCUIApplication {
    continueAfterFailure=false
    _=try request("reset?mode="+mode+"&scenario="+scenario)
    XCUIDevice.shared.orientation = .landscapeLeft
    let app=XCUIApplication()
    let join=tls ? try XCTUnwrap(request("config")["join"] as? String) : base+"#v=1&room=REVIEW&token=local-integration-review-token"
    app.launchArguments=["--capture","--initial-mode","gamepad","--join",join,"-controller-mode","gamepad","-orientation","device","-player-name","Ada","-press.sound","off","-feedback.sound","NO","-analytics.enabled","NO"]
    app.launch();addTeardownBlock {app.terminate()}
    XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout:10))
    return app
  }
  @MainActor func testPinnedLegacyApprovalKeepsJ1AndTheMatchingCode() throws {
    let app=try launch("gamepad",scenario:"legacy-approval",tls:true)
    XCTAssertTrue(app.buttons["face.south"].waitForExistence(timeout:10))
    let state=try request("state")
    XCTAssertGreaterThan(state["joins"] as? Int ?? 0,0)
    // Wait until the branch has consumed both welcome and its desktop placeholder.
    Thread.sleep(forTimeInterval:1)
    capture("R1-pinned-legacy-approval-code-retained",app)
    let issue=app.buttons.matching(NSPredicate(format:"identifier == 'connection-status' AND label CONTAINS 'J1' AND label CONTAINS '482913'")).firstMatch
    XCTAssertTrue(issue.exists,"J1 and the code must remain while this actual legacy desktop view says it is waiting for approval")
    _ = try request("action?name=admit")
    XCTAssertTrue(issue.waitForNonExistence(timeout:5),"This phone's explicit approved state admits it")
  }
  @MainActor func testPrivateScreenRequiresAFreshViewAfterHostReturnAndReconnect() throws {
    let app=try launch("surface",scenario:"private")
    let point=app.buttons["surface.key.swing"]
    XCTAssertTrue(point.waitForExistence(timeout:10));XCTAssertTrue(point.isEnabled)
    capture("R2-private-before-game-loss",app)
    _=try request("action?name=host-off")
    let gone=app.buttons.matching(NSPredicate(format:"identifier == 'connection-status' AND label CONTAINS 'G2'")).firstMatch
    XCTAssertTrue(gone.waitForExistence(timeout:5));XCTAssertFalse(point.isEnabled)
    capture("R2-private-suspended-G2",app)
    _=try request("action?name=host-on")
    XCTAssertTrue(gone.waitForNonExistence(timeout:5))
    XCTAssertFalse(point.isEnabled,"Host presence cannot restore a stale private view")
    _=try request("fresh-private")
    let restored=XCTNSPredicateExpectation(predicate:NSPredicate {_,_ in point.isEnabled},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[restored],timeout:5),.completed)
    capture("private-host-return-restored",app)
    _=try request("action?name=drop")
    let reconnecting=app.buttons.matching(NSPredicate(format:"identifier == 'connection-status' AND label CONTAINS 'N3'")).firstMatch
    XCTAssertTrue(reconnecting.waitForExistence(timeout:7));XCTAssertFalse(point.isEnabled)
    capture("private-real-socket-loss-N3",app)
    _=try request("recover-without-view")
    XCTAssertTrue(reconnecting.waitForNonExistence(timeout:7))
    XCTAssertFalse(point.isEnabled,"A welcome cannot restore a departed incarnation's private actions")
    capture("private-rejoined-still-waiting-for-a-view",app)
    _=try request("fresh-private")
    let enabled=XCTNSPredicateExpectation(predicate:NSPredicate {_,_ in point.isEnabled},object:nil)
    XCTAssertEqual(XCTWaiter.wait(for:[enabled],timeout:5),.completed)
    point.tap()
    let events=(try request("state")["frames"] as? [[String:Any]] ?? []).filter {$0["event"] as? String == "point"}
    XCTAssertEqual(events.count,1);capture("private-fresh-view-enabled",app)

  }
}

import UIKit
import XCTest

/// Real local TLS and authenticated remembered-computer relay; no recording transports.
final class DirectIntegrationFixesUITests: XCTestCase {
  override func setUpWithError() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["IOS_INTEGRATION_FIXTURE"] == "1","Run the local integration fixtures")
  }
  private let base="http://127.0.0.1:49049/"
  private func request(_ path:String) throws -> [String:Any] {
    try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:URL(string:base+path)!)) as? [String:Any])
  }
  private func until(_ description:String,timeout:Double=20,_ predicate:() throws -> Bool) throws {
    let end=Date().addingTimeInterval(timeout)
    while Date()<end {if try predicate(){return};Thread.sleep(forTimeInterval:0.1)}
    XCTFail(description)
  }
  private func clients(_ state:[String:Any]) -> [[String:Any]] {state["clients"] as? [[String:Any]] ?? []}
  private func capture(_ name:String,_ app:XCUIApplication) throws {
    let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot());shot.name=name;shot.lifetime = .keepAlways;add(shot)
    let json=try JSONSerialization.data(withJSONObject:request("state"),options:[.prettyPrinted,.sortedKeys])
    let data=XCTAttachment(data:json,uniformTypeIdentifier:"public.json");data.name=name+"-wire-state";data.lifetime = .keepAlways;add(data)
  }
  @MainActor private func relayThenProbe(_ mode:String="gamepad") throws -> XCUIApplication {
    continueAfterFailure=false
    _=try request("reset?mode="+mode)
    XCUIDevice.shared.orientation = mode == "remote" ? .portrait : .landscapeLeft
    let app=XCUIApplication();let join=try XCTUnwrap(request("state")["join"] as? String)
    app.launchArguments=["--capture","--initial-mode",mode,"--join",join,"-controller-mode",mode,"-orientation","device","-player-name","Ada","-press.sound","off","-feedback.sound","NO","-analytics.enabled","NO"]
    app.launch();addTeardownBlock {app.terminate()}
    try until("Initial pinned pairing never reached a live direct socket") {self.clients(try self.request("state")).contains {$0["relay"] as? Bool == false && $0["welcomed"] as? Bool == true}}
    _=try request("block")
    try until("Remembered computer did not authenticate over the local relay") {self.clients(try self.request("state")).contains {$0["relay"] as? Bool == true && $0["welcomed"] as? Bool == true}}
    _=try request("stage?name=independent-native-upgrade");_=try request("unblock")
    try until("No authenticated candidate within the existing backoff",timeout:22) {try self.request("state")["pending"] as? Bool == true}
    return app
  }
  @MainActor func testHeldButtonCrossesPinnedPromotionAndReleasesOnce() throws {
    let app=try relayThenProbe()
    let action=app.buttons["face.south"];XCTAssertTrue(action.waitForExistence(timeout:6))
    try capture("real-relay-candidate-pending",app)
    _=try request("promote?delay=0.7")
    action.press(forDuration:2.0)
    _=try request("ack")
    try until("Retained relay did not close after handoff acknowledgement") {let c=self.clients(try self.request("state"));return c.count==1 && c[0]["relay"] as? Bool == false}
    let state=try request("state"),events=state["events"] as? [[String:Any]] ?? []
    let stage=events.lastIndex {$0["kind"] as? String == "stage"} ?? 0
    let input=events.dropFirst(stage).filter {$0["kind"] as? String == "input"}
    var down=false,presses=0,releases=0
    for packet in input {let next=(packet["buttons"] as? Int ?? 0)&1 != 0;if next && !down {presses+=1};if !next && down {releases+=1};down=next}
    XCTAssertEqual(presses,1);XCTAssertEqual(releases,1)
    for route in ["relay","direct"] {XCTAssertTrue(input.contains {$0["route"] as? String == route && ($0["buttons"] as? Int ?? 0)&1 != 0})}
    XCTAssertTrue(events.contains {$0["kind"] as? String == "event" && $0["event"] as? String == "handoff-end"})
    try capture("real-direct-held-handoff-complete",app)
  }
  @MainActor func testDisconnectClosesBothSocketsWhileProbingAndDraining() throws {
    for drain in [false,true] {
      let app=try relayThenProbe(drain ? "remote" : "gamepad")
      _=try request("host-off")
      let issue=app.buttons.matching(NSPredicate(format:"identifier == 'connection-status' AND label CONTAINS 'G2'")).firstMatch
      XCTAssertTrue(issue.waitForExistence(timeout:5))
      if drain {
        _=try request("promote");try until("Candidate did not promote") {try self.request("state")["promoted"] as? Bool == true}
        _=try request("direct-host-off")
        XCTAssertTrue(issue.waitForExistence(timeout:5))
      }
      try capture(drain ? "real-G2-draining-before-disconnect" : "real-G2-probing-before-disconnect",app)
      let exit=app.buttons.matching(NSPredicate(format:"label == 'Disconnect'")).firstMatch
      XCTAssertTrue(exit.waitForExistence(timeout:5));exit.tap()
      try until("Disconnect retained an owned transport",timeout:6) {self.clients(try self.request("state")).isEmpty}
      _=try request("promote");Thread.sleep(forTimeInterval:0.5)
      XCTAssertTrue(clients(try request("state")).isEmpty)
      try capture(drain ? "real-draining-disconnected-home" : "real-probing-disconnected-home",app)
      app.terminate()
    }
  }
  @MainActor func testLiveDirectDesktopDoesNotKeepTheDepartedRelayGameGoneNotice() throws {
    let app=try relayThenProbe()
    _=try request("host-off")
    let issue=app.buttons.matching(NSPredicate(format:"identifier == 'connection-status' AND label CONTAINS 'G2'")).firstMatch
    XCTAssertTrue(issue.waitForExistence(timeout:5))
    _=try request("promote");_=try request("ack")
    try until("Direct route did not replace relay") {let c=self.clients(try self.request("state"));return c.count==1 && c[0]["relay"] as? Bool == false && c[0]["welcomed"] as? Bool == true}
    Thread.sleep(forTimeInterval:0.6)
    try capture("R2-live-direct-desktop-recovered",app)
    XCTAssertFalse(issue.exists,"The current native desktop is serving a fresh controller on pinned direct TLS, but the departed relay must not leave G2 on the new owner")
  }

  @MainActor func testPendingPinnedCandidatesUseTerminalCloseReasonsAndExitEveryRoute() throws {
    for (code,reason,expected) in [(4003,"Removed","J2"),(4004,"closed","J4"),(4005,"moved","J6")] {
      let app = try relayThenProbe()
      _ = try request("candidate-close?code=\(code)&reason="+reason)
      let issue = app.buttons.matching(NSPredicate(format:"identifier == 'connection-status' AND label CONTAINS %@",expected)).firstMatch
      XCTAssertTrue(issue.waitForExistence(timeout:8))
      try until("Terminal candidate close retained an owned socket",timeout:6) { self.clients(try self.request("state")).isEmpty }
      try capture("candidate-terminal-"+expected,app)
      app.terminate()
    }
  }
}
