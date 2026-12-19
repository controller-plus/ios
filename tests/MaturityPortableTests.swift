import XCTest
@testable import ControllerPlus

final class MaturityPortableTests: XCTestCase {
  @MainActor func testWireUsesAppElapsedTimeAndKeepsItsOriginAcrossReconnects() {
    let pacer = InputPacer(); defer { pacer.stop() }
    pacer.timing = true; pacer.eventTimebase = AppEventTimebase(origin:10_000)
    pacer.schedule = { _,_ in }
    var frames: [Data] = []; pacer.send = { data,_,_ in frames.append(data) }
    var controls = Controls(); controls.buttons[0] = 1
    pacer.update(controls,at:10_125)
    XCTAssertEqual(pacer.snapshotAt,10_125)
    XCTAssertEqual(pacer.snapshotWireAt,125)
    XCTAssertEqual(Array(frames[0].suffix(4)),[125,0,0,0])
    pacer.reset(); pacer.update(controls,at:10_200)
    XCTAssertEqual(pacer.snapshotWireAt,200)
    XCTAssertEqual(pacer.eventTimebase.elapsed(10_250),250)
    XCTAssertEqual(pacer.eventTimebase.elapsed(Double.nan),0)
  }
  func testOnlyAnExplicitBooleanDisablesAnInteractivePart() throws {
    for kind in ["canvas", "trackpad", "keyboard"] {
      for value: Any in [NSNull(), "false", 0, 1, [], [:]] {
        let d = try XCTUnwrap(SurfaceModel.normalize(["v":1,"root":["type":kind,"enabled":value]]))
        XCTAssertTrue(d.root.enabled, "\(kind) \(value)")
      }
      for value in [true, false] {
        let d = try XCTUnwrap(SurfaceModel.normalize(["v":1,"root":["type":kind,"enabled":value]]))
        XCTAssertEqual(d.root.enabled, value)
      }
    }
  }
  func testMalformedVersionsAndNumbersAreRejectedWithoutIntegerTraps() {
    for value: Any in [true, "1", NSNull(), 1.5, Double.infinity, Double.nan, Double.greatestFiniteMagnitude] {
      XCTAssertNil(SurfaceModel.integer(value))
    }
    XCTAssertEqual(SurfaceModel.integer(1), 1)
    XCTAssertNil(SurfaceModel.normalize(["v":true,"root":["type":"lcd"]]))
  }
  func testMalformedPeerFramesNeverReachNativeRTC() {
    for frame: [String:Any] in [[:], ["description":false], ["candidate":7], ["bye":1],
      ["candidate":["candidate":"x","sdpMLineIndex":true]],
      ["candidate":["candidate":"x","sdpMLineIndex":1e100]],
      ["description":["type":"offer","sdp":NSNull()]],
      ["description":["type":"offer","sdp":"x"],"extensions":false]] {
      XCTAssertFalse(PeerSignal.valid(frame))
    }
    XCTAssertTrue(PeerSignal.valid(["description":["type":"offer","sdp":"local fixture"]]))
  }
}
