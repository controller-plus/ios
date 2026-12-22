import XCTest
#if canImport(UIKit)
import UIKit
#endif
#if canImport(UIKit)
@testable import ControllerPlus
#endif

final class ReadoutTests: XCTestCase {
  private func read(_ data: [String: Any]) -> GamepadInstruments {
    GamepadInstruments(["kind": "gamepad", "instruments": data])
  }
  func testLCDValidation() {
    for lines in [[String](), [""], ["Mixed case 123!?", "LAP 2/3", String(repeating: "W", count: 20)] ] {
      XCTAssertEqual(read(["lcd": lines]).lcd, lines)
    }
    let invalid: [Any] = [NSNull(), true, 1, "text", [1], ["a", "b", "c", "d"], [String(repeating: "x", count: 21)], ["é"], ["a\nb"], ["\u{7f}"], ["\t"]]
    for value in invalid { XCTAssertNil(read(["lcd": value]).lcd, "\(value)") }
    XCTAssertNil(read([:]).lcd)
    XCTAssertNil(GamepadInstruments(["kind": "surface", "instruments": ["lcd": ["ignore"]]]).lcd)
  }
  func testAttitudeDegreesAndFallback() {
    for roll in [-180.0, 0, 180] { for pitch in [-90.0, 0, 90] {
      let data = read(["attitude": ["roll": roll, "pitch": pitch]])
      XCTAssertEqual(data.attitude, GamepadInstruments.Attitude(roll: roll, pitch: pitch))
      XCTAssertEqual(data.displayAttitude(roll: -0.5, pitch: 0.5), data.attitude)
    } }
    let invalid: [Any] = [NSNull(), [], [String: Any](), ["roll": 0], ["roll": true, "pitch": 0], ["roll": 0, "pitch": false],
      ["roll": 180.01, "pitch": 0], ["roll": 0, "pitch": -90.01], ["roll": Double.nan, "pitch": 0],
      ["roll": 0, "pitch": Double.infinity], ["roll": 0, "pitch": 0, "yaw": 0]]
    for value in invalid { XCTAssertNil(read(["attitude": value]).attitude, "\(value)") }
    XCTAssertEqual(read([:]).displayAttitude(roll: -0.5, pitch: 0.5), .init(roll: -22.5, pitch: -15))
    XCTAssertEqual(read(["attitude": NSNull()]).displayAttitude(roll: 1, pitch: -1), .init(roll: 45, pitch: 30))
  }
  func testInvalidReadoutKeepsValidLamps() {
    let data = read(["rpm": 0.8, "shift": true, "stall": true, "lcd": ["bad\ntext"], "attitude": ["roll": 181, "pitch": 0]])
    XCTAssertEqual(data.rpm, 0.8); XCTAssertTrue(data.shift); XCTAssertTrue(data.stall)
    XCTAssertNil(data.lcd); XCTAssertNil(data.attitude)
    XCTAssertEqual(data.wheelLights(gas: 0, attract: false, chase: 0, blink: true).filter { $0 }.count, 10)
  }
}

final class LinkStatusTests: XCTestCase {
  func testRoundTripBoundaries() {
    let samples: [(Double?, Int, ControllerLinkStatus.State)] = [
      (nil, 2, .connected), (0, 3, .connected), (40, 3, .connected),
      (40.01, 2, .connected), (70, 2, .connected), (100, 2, .connected),
      (100.01, 1, .connected), (119.99, 1, .connected), (120, 1, .slow), (137, 1, .slow), (200, 1, .slow), (900, 1, .slow)
    ]
    for (ms, dots, light) in samples {
      let status = ControllerLinkStatus(state: .connected, roundTrip: ms)
      XCTAssertEqual(status.quality, dots, "RTT \(String(describing: ms))")
      XCTAssertEqual(status.light, light)
    }
    for invalid in [Double.nan, .infinity, -1] {
      XCTAssertEqual(ControllerLinkStatus(state: .connected, roundTrip: invalid).quality, 2)
    }
  }
  func testStateOverridesAndMeanings() {
    let samples: [(ControllerLinkStatus.State, String, String, Int)] = [
      (.off, "#5a1d1d", "Not connected", 0),
      (.connecting, "#fbbf24", "Connecting", 0),
      (.connected, "#4ade80", "Connected", 3),
      (.slow, "#fbbf24", "Connection slow", 1),
      (.lost, "#ef4444", "Connection lost", 0)
    ]
    for (state, color, meaning, dots) in samples {
      for cellular in [true, false] {
        let status = ControllerLinkStatus(state: state, roundTrip: 6, cellular: cellular)
        XCTAssertEqual(status.colorHex, color)
        XCTAssertEqual(status.meaning, meaning)
        XCTAssertEqual(status.quality, dots)
        XCTAssertEqual(status.accessibleStatus, meaning + (cellular ? ", Mobile data" : ""))
      }
    }
    XCTAssertEqual(ControllerLinkStatus(state: .slow).quality, 1)
  }
  @MainActor func testJoinAndManualCloseUpdateStatus() throws {
    let session = ControllerSession()
    defer { session.close() }
    var statuses: [ControllerLinkStatus] = []
    session.onLinkStatus = { statuses.append($0) }
    XCTAssertEqual(session.linkStatus.light, .off)
    session.suspend()
    XCTAssertEqual(session.linkStatus.light, .off)
    // No host is needed: join enters connecting synchronously, and close cancels the socket.
    try session.join("http://127.0.0.1:49628/join#v=1&room=LIGHTS&token=" + String(repeating: "t", count: 24), name: "Player")
    XCTAssertEqual(session.linkStatus.light, .connecting)
    XCTAssertEqual(session.linkStatus.quality, 0)
    session.close()
    XCTAssertEqual(statuses.last?.light, .off)
    XCTAssertEqual(session.linkStatus.quality, 0)
  }
  @MainActor func testStatusMirrorsAcrossModesAndReadouts() {
    let pad = ControllerPad(), wheel = WheelView(), flight = FlightView()
    for surface in [wheel as DrawnSurface, flight] {
      pad.mirror = surface as? any ControlSurface
      let status = ControllerLinkStatus(state: .lost, roundTrip: 30, cellular: true)
      pad.linkStatus = status
      XCTAssertEqual(surface.linkStatus, status)
      XCTAssertEqual(surface.screen.linkStatus.accessibleStatus, "Connection lost, Mobile data")
      surface.screen.gameLines = ["SPEED 100"]
      surface.screen.frame = CGRect(x: 0, y: 0, width: 300, height: 100)
      surface.screen.setNeedsDisplay()
      _ = UIGraphicsImageRenderer(size: surface.screen.bounds.size).image { surface.screen.layer.render(in: $0.cgContext) }
      XCTAssertEqual(surface.screen.accessibilityValue, "Connection lost, Mobile data")
      pad.linkStatus = ControllerLinkStatus()
      XCTAssertEqual(surface.linkStatus.quality, 0)
      XCTAssertEqual(surface.linkStatus.light, .off)
    }
    pad.mirror = nil
  }
}
