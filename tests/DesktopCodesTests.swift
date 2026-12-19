import UIKit
import XCTest
@testable import ControllerPlus

/// The 1.13 desktop names why a phone's input cannot reach it (Connection details, its card).
/// The phone shows the same reason on its LCD, with the code, like its own notices.
final class DesktopCodesTests: XCTestCase {

  // MARK: The computer's codes on the phone's LCD

  func testTheComputersInputProblemsBecomeItsCodesInPlainWords() throws {
    let codes = ["helper": "D3", "accessibility": "D1", "system": "D1", "direct": "D6",
      "layout-approval": "D5", "system-approval": "D5", "gamepad": "D2", "old-app": "V1"]
    for (kind, code) in codes {
      let issue = try XCTUnwrap(ConnectionIssue.desktopProblem(["code": kind, "text": "ignored", "hint": "ignored"], computer: "Studio Mac", os: "macOS"), kind)
      XCTAssertEqual(issue.code, code, kind)
      XCTAssertFalse(issue.fromHost, "the phone words it, with its own steps")
      XCTAssertFalse(issue.lcdText.contains("ignored"), "the computer's raw words never reach the LCD")
      XCTAssertTrue(issue.lcdText.contains("\n"), "\(code): what happened, then the one thing to do")
    }
    for raw: Any? in [nil, NSNull(), [:] as [String: Any], ["code": "disconnected"], ["code": "later-thing"], ["code": 3]] {
      XCTAssertNil(ConnectionIssue.desktopProblem(raw), "\(String(describing: raw))")
    }
    let mac = try XCTUnwrap(ConnectionIssue.desktopProblem(["code": "accessibility"], computer: "Studio Mac", os: "macOS"))
    XCTAssertEqual(mac.text, "Studio Mac cannot press keys yet.")
    XCTAssertEqual(mac.action, "On the computer, allow Controller+ in System Settings › Privacy & Security › Accessibility.")
    let pc = try XCTUnwrap(ConnectionIssue.desktopProblem(["code": "system"], computer: "Gaming PC", os: "Windows"))
    XCTAssertEqual(pc.text, "Gaming PC cannot press keys yet.")
    XCTAssertEqual(pc.action, "On the computer, allow Controller+ to press keys, then reopen it.")
    let unknown = try XCTUnwrap(ConnectionIssue.desktopProblem(["code": "system"], computer: "Your computer"))
    XCTAssertFalse(unknown.action.contains("System Settings"), "a computer that did not say it is a Mac gets no Mac steps")
    let mac2 = try XCTUnwrap(ConnectionIssue.desktopProblem(["code": "accessibility"], computer: "Your computer"))
    XCTAssertTrue(mac2.action.contains("Accessibility"), "only a Mac reports accessibility")
    XCTAssertEqual(ConnectionIssue.desktopProblem(["code": "gamepad"], computer: "Studio Mac")?.lcdText,
      "Studio Mac cannot make a gamepad, so gamepad buttons do nothing.\nChoose keys for them in Controller+ on the computer.")
    XCTAssertEqual(ConnectionIssue.desktopProblem(["code": "helper"], computer: "Studio Mac")?.lcdText,
      "Studio Mac cannot press keys right now.\nQuit and reopen Controller+ on the computer.")
    XCTAssertEqual(ConnectionIssue.desktopProblem(["code": "layout-approval"], computer: "Studio Mac")?.lcdText,
      "Waiting for Studio Mac to allow the mouse and keyboard.\nClick Allow next to this phone on the computer.")
    XCTAssertEqual(ConnectionIssue.desktopProblem(["code": "direct"], computer: "Studio Mac")?.code, "D6")
    XCTAssertEqual(ConnectionIssue.desktopProblem(["code": "old-app"], computer: "Studio Mac")?.lcdText,
      "Update Controller+ to play this.\nInstall the latest Controller+ app on this phone.")
  }

  private struct Joined { let session: ControllerSession; let computer: RememberedComputer }
  /// A phone let in by a paired computer called Studio Mac, as player p1.
  @MainActor private func joined(_ given: ControllerSession? = nil) throws -> Joined {
    let session = given ?? ControllerSession(observeNetwork: false, automaticHeartbeat: false)
    let computer = RememberedComputer(id: "followups-" + UUID().uuidString, name: "Studio Mac", os: "macOS",
      host: "127.0.0.1", port: 49639, path: "/ws", fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:49631",
      lastUsed: Date(), relayOrigin: "https://controller.plus", relayID: String(repeating: "r", count: 22))
    ComputerStore.save(computer, secret: String(repeating: "s", count: 43))
    let s = session
    s.pairing = try Pairing(remembered: computer, secret: String(repeating: "s", count: 43)).relayFallback()
    s.computerID = computer.id; s.clock = { 10_000 }
    s.closed = false; s.ready = true
    s.receiveDesktopView(["kind": "gamepad", "desktop": true, "playerId": "p1"])
    addTeardownBlock { @MainActor in s.close(); ComputerStore.remove(computer.id) }
    return Joined(session: s, computer: computer)
  }
  private func room(_ problem: Any?, player: String = "p1", others: [[String: Any]] = []) -> [String: Any] {
    var own: [String: Any] = ["id": player, "name": "QA", "connected": true, "approved": true]
    own["inputProblem"] = problem ?? NSNull()
    return ["type": "state", "room": ["id": "LOCAL", "name": "Your computer", "players": others + [own]], "game": NSNull(), "tier": "local"]
  }

  @MainActor func testTheComputersReasonShowsWithItsCodeUntilTheComputerClearsIt() throws {
    let s = try joined().session
    XCTAssertNil(s.issue)
    s.receiveRoomState(room(["code": "accessibility", "text": "macOS has not allowed Controller+.", "hint": "Allow Controller+ in Accessibility on your Mac."]))
    XCTAssertEqual(s.issue?.code, "D1")
    XCTAssertEqual(s.issue?.text, "Studio Mac cannot press keys yet.")
    XCTAssertTrue(s.journal.text.contains("D1"), "Connection details and reports name it")
    // Another phone's problem is not this phone's.
    s.receiveRoomState(room(nil, others: [["id": "p2", "approved": true, "inputProblem": ["code": "helper"]]]))
    XCTAssertNil(s.issue, "cleared the moment the computer stops reporting it")
    // It names the right step as the reason changes.
    s.receiveRoomState(room(["code": "layout-approval"]))
    XCTAssertEqual(s.issue?.code, "D5")
    s.receiveRoomState(room(["code": "gamepad"]))
    XCTAssertEqual(s.issue?.code, "D2")
    // Repeated states leave one line in the journal, not one per frame.
    let lines = s.journal.text.components(separatedBy: "D2").count
    for _ in 0..<5 { s.receiveRoomState(room(["code": "gamepad"])) }
    XCTAssertEqual(s.journal.text.components(separatedBy: "D2").count, lines)
  }

  @MainActor func testTheComputersOwnNoticeWinsAndNetworkAdviceWaitsBehind() throws {
    let s = try joined().session
    s.receiveRoomState(room(["code": "direct"]))
    XCTAssertEqual(s.issue?.code, "D6")
    XCTAssertFalse(s.issue?.fromHost ?? true)
    // The 1.13 desktop also sends its own D6 words on the view: those win, they are more exact.
    let words = "Using Gamepad. The button deck needs a direct connection to this computer on the same Wi-Fi."
    s.receiveDesktopView(["kind": "gamepad", "desktop": true, "notice": ["code": "D6", "level": "info", "text": words]])
    XCTAssertEqual(s.issue?.text, words)
    s.receiveDesktopView(["kind": "gamepad", "desktop": true])
    XCTAssertEqual(s.issue?.code, "D6"); XCTAssertFalse(s.issue?.fromHost ?? true)
    // Slow-connection advice is quieter than a computer that cannot press keys.
    s.receiveRoomState(room(["code": "accessibility"]))
    s.showIssue(.make("N4", ping: 180))
    XCTAssertEqual(s.issue?.code, "D1")
    s.receiveRoomState(room(nil))
    XCTAssertEqual(s.issue?.code, "N4", "and comes back once the computer is fixed")
  }

  @MainActor func testAGameNeverGetsTheComputersCodes() throws {
    let s = ControllerSession(observeNetwork: false, automaticHeartbeat: false)
    s.pairing = try Pairing("http://127.0.0.1:49581/#v=1&room=GAME&token=" + String(repeating: "t", count: 24))
    s.closed = false; s.ready = true
    s.receiveDesktopView(["kind": "gamepad", "playerId": "p1"])
    s.receiveRoomState(room(["code": "accessibility"]))
    XCTAssertNotEqual(s.issue?.code, "D1")
    s.close()
  }

  @MainActor func testTheGamepadLCDShowsTheCodeLikeThePhonesOwnNotices() throws {
    let controller = GameViewController(); controller.loadViewIfNeeded()
    controller.view.frame = CGRect(x: 0, y: 0, width: 874, height: 402)
    let s = try joined(controller.session).session
    s.receiveRoomState(room(["code": "accessibility"]))
    XCTAssertEqual(controller.pad.screen.notice?.code, "D1")
    XCTAssertEqual(controller.pad.screen.notice?.text, "Studio Mac cannot press keys yet.\nOn the computer, allow Controller+ in System Settings › Privacy & Security › Accessibility.")
    s.receiveRoomState(room(nil))
    XCTAssertNotEqual(controller.pad.screen.notice?.code, "D1")
  }
}
