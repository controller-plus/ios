import XCTest
@testable import ControllerPlus

final class ControllerModeReporterTests: XCTestCase {
  private let modes = ["gamepad", "wheel", "flight", "remote"]

  func testRemoteLeftAndRightPayloads() {
    for kind in ["gamepad", "remote"] { for hand in ["left", "right"] {
      var reporter = ControllerModeReporter()
      XCTAssertEqual(reporter.next(ready: true, kind: kind, supported: modes, mode: "remote", hand: hand),
        ["mode": "remote", "hand": hand])
    } }
  }

  func testRemoteHandChangesResendOnceWhileConnected() {
    var reporter = ControllerModeReporter()
    for hand in ["right", "left", "right"] {
      XCTAssertEqual(reporter.next(ready: true, kind: "remote", supported: modes, mode: "remote", hand: hand),
        ["mode": "remote", "hand": hand])
      XCTAssertNil(reporter.next(ready: true, kind: "remote", supported: modes, mode: "remote", hand: hand))
    }
    XCTAssertNil(reporter.next(ready: false, kind: "remote", supported: modes, mode: "remote", hand: "left"))
    reporter.joined()
    XCTAssertEqual(reporter.next(ready: true, kind: "remote", supported: modes, mode: "remote", hand: "left"),
      ["mode": "remote", "hand": "left"])
    XCTAssertEqual(reporter.next(ready: true, kind: "remote", supported: modes, mode: "remote", hand: "left", force: true),
      ["mode": "remote", "hand": "left"])
  }

  func testOtherModesKeepTheirPayloadAndIgnoreHandChanges() {
    for mode in ["gamepad", "wheel", "flight"] {
      var reporter = ControllerModeReporter()
      XCTAssertEqual(reporter.next(ready: true, kind: "gamepad", supported: modes, mode: mode, hand: "right"), ["mode": mode])
      XCTAssertNil(reporter.next(ready: true, kind: "gamepad", supported: modes, mode: mode, hand: "left"))
      reporter.joined()
      XCTAssertEqual(reporter.next(ready: true, kind: "gamepad", supported: modes, mode: mode, hand: "left"), ["mode": mode])
      XCTAssertEqual(reporter.next(ready: true, kind: "gamepad", supported: modes, mode: "remote", hand: "left"),
        ["mode": "remote", "hand": "left"])
    }
  }

  func testIneligibleViewsDoNotConsumeReports() {
    var reporter = ControllerModeReporter()
    XCTAssertNil(reporter.next(ready: false, kind: "remote", supported: modes, mode: "remote", hand: "left"))
    for kind in ["waiting", "surface", "desktop", ""] {
      XCTAssertNil(reporter.next(ready: true, kind: kind, supported: modes, mode: "remote", hand: "left"))
    }
    XCTAssertNil(reporter.next(ready: true, kind: "remote", supported: ["gamepad"], mode: "remote", hand: "left"))
    XCTAssertEqual(reporter.next(ready: true, kind: "remote", supported: modes, mode: "remote", hand: "left"),
      ["mode": "remote", "hand": "left"])
  }
}
