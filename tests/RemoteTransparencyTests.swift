import CoreMotion
import UIKit
import XCTest
@testable import ControllerPlus

final class RemoteMotionTests: XCTestCase {
  private func compare(_ actual: Any, _ expected: Any, path: String) {
    if let a = actual as? [String: Any], let b = expected as? [String: Any] {
      XCTAssertEqual(Set(a.keys), Set(b.keys), path)
      for key in b.keys { if let v = a[key] { compare(v, b[key]!, path: path+"."+key) } }
    } else if let a = actual as? [Any], let b = expected as? [Any] {
      XCTAssertEqual(a.count, b.count, path)
      for i in 0..<min(a.count, b.count) { compare(a[i], b[i], path: path+"[\(i)]") }
    } else if let a = actual as? Double, let b = expected as? Double { XCTAssertEqual(a, b, accuracy: 0.000001, path) }
    else { XCTAssertEqual(String(describing: actual), String(describing: expected), path) }
  }
  func testSDKAlgorithmOneSharedVectors() throws {
    let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "remote-motion-vectors", withExtension: "json"))
    let fixture = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    XCTAssertEqual(fixture["algorithm"] as? Int, 1)
    for test in try XCTUnwrap(fixture["cases"] as? [[String: Any]]) {
      let name = try XCTUnwrap(test["id"] as? String)
      var detector = RemoteMotion(hand: test["hand"] as? String ?? "right"), events: [[String: Any]] = []
      for (index, sample) in (test["samples"] as! [[String: Any]]).enumerated() {
        var output: RemoteMotion.Output?
        if let center = sample["center"] as? Double {
          let e = detector.center(center); events.append(["event": e.name, "payload": e.payload])
        } else {
          output = detector.sample(t: sample["t"] as! Double, orientation: sample["orientation"] as! [Double], gyro: sample["gyro"] as! [Double], accel: sample["accel"] as! [Double])
          for e in output?.events ?? [] { events.append(["event": e.name, "payload": e.payload]) }
        }
        for check in test["pointerChecks"] as? [[String: Any]] ?? [] where check["index"] as? Int == index {
          compare(try XCTUnwrap(output, name).pointer, check["pointer"]!, path: name+".pointer.\(index)")
        }
      }
      compare(events, test["expectedEvents"]!, path: name+".events")
    }
  }
  func testLatestSnapshotDoesNotLoseGesturesBetweenNetworkFrames() {
    let stream = RemoteMotionStream()
    var events: [RemoteMotion.Event] = []
    for (t, speed) in [(0.0,0.0),(10,5),(40,9),(70,6),(80,0),(120,0)] {
      // Games can refresh the same view between any two samples. This must not cancel a swing.
      stream.setHand("right")
      events += stream.update(t: t, orientation: [0,0,0,1], gyro: [0,0,speed], accel: [0,0,0])
    }
    XCTAssertEqual(events.count, 1)
    XCTAssertEqual(events.first?.name, "swing")
    XCTAssertEqual(events.first?.payload["speed"] as? Double, 9)
    XCTAssertEqual(stream.latest?.t, 120)
    XCTAssertTrue(stream.latest?.events.isEmpty == false)
    let first = stream.latest?.pointer
    XCTAssertTrue(stream.update(t: 100, orientation: [0,0,0,1], gyro: [0,0,0], accel: [0,0,0]).isEmpty)
    XCTAssertEqual(stream.latest?.pointer, first)
  }
  func testWorldZIsPreservedByCenter() throws {
    var motion = RemoteMotion()
    let a = Double.pi/6, q = [sin(a/2),0,0,cos(a/2)]
    _ = motion.sample(t: 0, orientation: q, gyro: [0,0,0], accel: [0,0,0])
    _ = motion.center(10)
    let next = try XCTUnwrap(motion.sample(t: 20, orientation: q, gyro: [0,0,0], accel: [0,0,0]))
    XCTAssertEqual(next.motion["orientation"]!, q)
    XCTAssertEqual(next.pointer, [0,0])
    XCTAssertNil(motion.sample(t: 21, orientation: [.nan,0,0,1], gyro: [0,0,0], accel: [0,0,0]))
  }
  func testCoreMotionAdapterKeepsDeviceAxesRadiansAndG() throws {
    let stream = RemoteMotionStream(), angle = Double.pi/6
    let q = CMQuaternion(x: sin(angle/2), y: 0, z: 0, w: cos(angle/2))
    _ = stream.update(timestamp: 1.25, quaternion: q, rotationRate: CMRotationRate(x: 0.1, y: 0.2, z: 0.3), userAcceleration: CMAcceleration(x: 0.2, y: 0.3, z: 0.4))
    let sample = try XCTUnwrap(stream.latest)
    XCTAssertEqual(sample.t, 1250)
    XCTAssertEqual(sample.motion["orientation"], [q.x,q.y,q.z,q.w])
    XCTAssertEqual(sample.motion["gyro"], [0.1,0.2,0.3])
    XCTAssertEqual(sample.motion["accel"], [0.2,0.3,0.4])
  }
  func testFocusLossCannotFinishAPartialSwing() {
    let stream = RemoteMotionStream()
    _ = stream.update(t: 0, orientation: [0,0,0,1], gyro: [0,0,0], accel: [0,0,0])
    _ = stream.update(t: 10, orientation: [0,0,0,1], gyro: [0,0,7], accel: [0,0,0])
    stream.setPaused(true)
    XCTAssertTrue(stream.update(t: 40, orientation: [0,0,0,1], gyro: [0,0,12], accel: [0,0,0]).isEmpty)
    XCTAssertNil(stream.latest)
    stream.setPaused(false)
    for (t, speed) in [(50.0,9.0),(70,5),(80,0),(120,0)] {
      XCTAssertTrue(stream.update(t: t, orientation: [0,0,0,1], gyro: [0,0,speed], accel: [0,0,0]).isEmpty)
    }
  }
}

final class ConnectionDiagnosticsTests: XCTestCase {
  @MainActor func testRemoteGeometryKeepsItsLCDsAndControlsApart() {
    let layout = RemoteLayout(size:CGSize(width:390,height:844),safe:.zero,left:false,hasStick:true)
    XCTAssertEqual(layout.center.height,44)
    XCTAssertEqual(layout.center.minY,layout.menu.minY)
    XCTAssertFalse(layout.lcd.intersects(layout.aim))
    XCTAssertGreaterThan(layout.deck.minY,layout.aim.maxY)
    XCTAssertFalse(layout.a.intersects(layout.stick))
    XCTAssertFalse(layout.b.intersects(layout.a))
    XCTAssertTrue(layout.shell.contains(layout.deck))
  }
  func testInvalidJoinPortsAreRejectedBeforeNetworkProbing() {
    for port in [0, 65536, 70000] {
      XCTAssertThrowsError(try Pairing("http://127.0.0.1:\(port)/#v=1&room=LOCALQA&token=local-qa-placeholder-00000"))
    }
  }
  func testStatusMappingAndUnknownNotices() {
    let mappings = ["unauthorized":"S3", "invalid_resume":"S3", "room_expired":"J4", "kicked":"J2", "pairing_revoked":"J3", "moved":"J6", "room_full":"J5", "app_update_required":"V1", "secure_phone_required":"D6", "computer_offline":"N5", "pending":"J1"]
    for (server, code) in mappings {
      let issue = ConnectionIssue.server(server)
      XCTAssertEqual(issue.code, code); XCTAssertFalse(issue.action.isEmpty)
    }
    let notice: [String: Any] = ["code":"X42", "text":"The game needs a second controller.", "level":"info", "newField":true]
    XCTAssertEqual(ConnectionIssue.notice(notice)?.summary, "X42 · The game needs a second controller.")
    for code in ["bad", "D123", "D1\n", "<D1>"] { var v = notice; v["code"] = code; XCTAssertNil(ConnectionIssue.notice(v)) }
    var tooLong = notice; tooLong["text"] = String(repeating: "a", count: 161); XCTAssertNil(ConnectionIssue.notice(tooLong))
    for text in ["Message\nnew line", "\u{202e}Hidden direction"] { var v = notice; v["text"] = text; XCTAssertNil(ConnectionIssue.notice(v)) }
    let retry = ConnectionIssue.make("N3", attempt: 3, step: "trying the direct connection")
    XCTAssertTrue(retry.text.contains("attempt 3")); XCTAssertTrue(retry.text.contains("direct connection"))
  }
  func testBoundedTimestampedLogAndReportExcludeSecretsAndPublicAddresses() {
    var journal = ConnectionJournal()
    for i in 0..<125 { journal.append("Connection step \(i)", code: i == 124 ? "L2" : nil, at: Date(timeIntervalSince1970: Double(i))) }
    XCTAssertEqual(journal.steps.count, 100); XCTAssertTrue(journal.steps.first!.text.hasSuffix("25"))
    journal.append("https://example.invalid/join#token=fixture-secret-value-12345 token=hidden-secret proof=hidden-proof installID=hidden-install 203.0.113.20 192.168.1.20 2001:db8::1")
    let report = ProblemReport(app: "Controller+", version: "1.0.0", build: "1", os: "26", device: "iPhone", network: "Wi-Fi", target: "Computer", hostVersion: "1.0", route: "Same Wi-Fi", player: "PLAYER 1", mode: "Remote", issue: .make("L3"), journal: journal)
    for secret in ["fixture-secret-value-12345", "hidden-secret", "hidden-proof", "hidden-install", "203.0.113.20", "2001:db8", "https://"] { XCTAssertFalse(report.body.contains(secret), secret) }
    XCTAssertTrue(report.body.contains("192.168.1.20")); XCTAssertTrue(report.body.contains("What happened?"))
    XCTAssertTrue(report.body.contains("screenshots or a screen recording")); XCTAssertTrue(report.body.contains("local time"))
    XCTAssertEqual(report.subject, "Controller+ iOS problem · L3")
    XCTAssertEqual(ProblemReport.recipient, "hello@controller.plus")
    XCTAssertNotNil(report.body.range(of: "[0-9]{2}:[0-9]{2}:[0-9]{2}\\.[0-9]{3}", options: .regularExpression))
    XCTAssertNil(DiagnosticPrivacy.localAddress("8.8.8.8")); XCTAssertNil(DiagnosticPrivacy.localAddress("203.0.113.1"))
  }
  @MainActor func testSessionNoticesDoNotBreakSeatHintsAndLogOnlyChanges() {
    let session = ControllerSession(); defer { session.close() }
    let notice: [String: Any] = ["code":"D1", "text":"Allow keys on the computer.", "level":"warning"]
    session.receiveDesktopView(["kind":"remote", "notice":notice])
    XCTAssertEqual(session.issue?.code, "D1")
    let count = session.journal.steps.count
    session.receiveDesktopView(["kind":"remote", "notice":notice])
    XCTAssertEqual(session.journal.steps.count, count)
    let privateNotice: [String: Any] = ["code":"X42", "text":"Another Player has a hidden card: cat.", "level":"info"]
    session.receiveDesktopView(["kind":"remote", "notice":privateNotice])
    let report = ProblemReport(app:"Controller+",version:"1",build:"1",os:"26",device:"iPhone",network:"Wi-Fi",target:"Game",hostVersion:"1",route:"Same Wi-Fi",player:"P1",mode:"Remote",issue:session.issue,journal:session.journal)
    XCTAssertTrue(session.journal.text.contains("Another Player"))
    XCTAssertFalse(report.body.contains("Another Player")); XCTAssertFalse(report.body.contains("hidden card"))
    XCTAssertTrue(report.body.contains("X42"))
    session.receiveDesktopView(["kind":"remote"])
    XCTAssertNil(session.issue)
  }
  @MainActor func testJoinedSessionsKeepReconnectingAndAttempt() throws {
    let session = ControllerSession(); defer { session.close() }
    session.pairing = try Pairing("http://127.0.0.1:49629/#v=1&room=LOCALQA&token=local-qa-placeholder-00000")
    session.closed = false
    session.ready = true
    session.receiveDesktopView(["notice": ["code": "D1", "text": "Allow keys on the computer.", "level": "warning"]])
    let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotConnectToHost)
    session.receiveFailed(error, closeCode: 0, current: session.generation)
    XCTAssertEqual(session.issue?.code, "N3")
    session.receiveFailed(error, closeCode: 0, current: session.generation)
    XCTAssertEqual(session.issue?.code, "N3")
    var step = ""
    session.onConnection = { step = $0 }
    session.open()
    XCTAssertEqual(session.issue?.code, "N3", "A joined phone keeps its reconnect state on later attempts")
    XCTAssertTrue(step.contains("attempt 3")); XCTAssertTrue(step.contains("direct connection"))
  }
  @MainActor func testLeavingRemoteClearsItsWarningUnderAHostNotice() {
    let session = ControllerSession(); defer { session.close() }
    session.showIssue(.make("M3"))
    session.receiveDesktopView(["notice": ["code": "D1", "text": "Allow keys on the computer.", "level": "warning"]])
    XCTAssertEqual(session.issue?.code, "D1")
    session.clearMotionIssue()
    XCTAssertEqual(session.issue?.code, "D1")
    session.receiveDesktopView([:])
    XCTAssertNil(session.issue, "A Remote-only warning must not return in another mode")
    session.showIssue(.make("L1")); session.clearMotionIssue()
    XCTAssertEqual(session.issue?.code, "L1")
  }
  @MainActor func testTwoButtonPreferenceDoesNotDuplicateASingleGameLabel() {
    let old = UserDefaults.standard.object(forKey: "remote.buttons")
    defer { UserDefaults.standard.set(old, forKey: "remote.buttons") }
    RemoteSettings.buttons = 2
    let remote = RemoteView()
    remote.configure(view: ["buttons": [["id": "face.south", "label": "Swing"]]])
    let a = remote.subviews.first { $0.accessibilityIdentifier == "face.south" }
    let b = remote.subviews.first { $0.accessibilityIdentifier == "face.east" }
    XCTAssertEqual(a?.accessibilityLabel, "Swing")
    XCTAssertEqual(b?.accessibilityLabel, "B"); XCTAssertEqual(b?.isHidden, false)
    remote.configure(view: ["buttons": [["id": "face.south", "label": "\n"]]])
    XCTAssertEqual(a?.accessibilityLabel, "A")
  }
  @MainActor func testRemoteLCDKeepsPlayerAndRouteWithGameReadouts() {
    let remote = RemoteView()
    remote.screen.frame = CGRect(x: 0, y: 0, width: 230, height: 112)
    remote.linkStatus = ControllerLinkStatus(state:.connected)
    remote.screen.player = "Player 1"; remote.screen.connection = "Same Wi-Fi · D1"
    remote.instruments = GamepadInstruments(["kind": "remote", "instruments": ["lcd": ["SCORE 2", "ROUND 1", "READY"]]])
    XCTAssertEqual(remote.screen.gameLines, ["SCORE 2", "ROUND 1", "READY"])
    _ = UIGraphicsImageRenderer(size: remote.screen.bounds.size).image { _ in remote.screen.draw(remote.screen.bounds) }
    XCTAssertTrue(remote.screen.accessibilityLabel?.contains("Player 1") == true)
    XCTAssertTrue(remote.screen.accessibilityLabel?.contains("Same Wi-Fi · D1") == true)
    XCTAssertTrue(remote.screen.accessibilityLabel?.contains("SCORE 2") == true)
  }
  @MainActor func testRemoteSettingsHandMirroringAndTouchRelease() {
    let keys = ["controller-mode", "remote.hand", "remote.buttons", "remote.stick"]
    let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
    defer { for (key, value) in zip(keys, saved) { UserDefaults.standard.set(value, forKey: key) } }
    for key in keys { UserDefaults.standard.removeObject(forKey: key) }
    ControllerMode.saved = .remote
    let controller = GameViewController(); defer { controller.session.close() }
    XCTAssertEqual(Dictionary(uniqueKeysWithValues: controller.controllerSettings().filter { ["hand","buttons","stick"].contains($0.id) }.map { ($0.id,$0.read()) }), ["hand":"right", "buttons":"two", "stick":"off"])
    controller.applyControllerSettings(["hand":"left", "buttons":"one", "stick":"on"])
    let view = RemoteView()
    view.configure(view: ["hand":"right"])
    XCTAssertEqual(view.hand, "left"); XCTAssertEqual(view.buttonCount, 1); XCTAssertTrue(view.hasStick)
    var states: [Controls] = []; view.onInput = { states.append($0) }
    view.reset(); XCTAssertEqual(states.last?.buttons, Controls().buttons)
    for size in [CGSize(width:375,height:667), CGSize(width:375,height:812), CGSize(width:390,height:844), CGSize(width:440,height:956)] {
      let safe = UIEdgeInsets(top:59,left:0,bottom:34,right:0)
      for stick in [false,true] {
        let right = RemoteLayout(size: size, safe: safe, left: false, hasStick: stick), left = RemoteLayout(size: size, safe: safe, left: true, hasStick: stick)
        for (a,b) in [(right.a,left.a),(right.b,left.b),(right.stick,left.stick),(right.lcd,left.lcd),(right.center,left.center),(right.menu,left.menu)] {
          XCTAssertEqual(a.minX, size.width-b.maxX, accuracy:0.000001)
          XCTAssertGreaterThanOrEqual(a.width,44); XCTAssertTrue(CGRect(origin:.zero,size:size).contains(a))
        }
        XCTAssertGreaterThan(hypot(right.a.midX-right.b.midX,right.a.midY-right.b.midY), (right.a.width+right.b.width)/2)
        if stick { XCTAssertFalse(right.a.intersects(right.stick)); XCTAssertFalse(right.b.intersects(right.stick)) }
      }
    }
  }
}
