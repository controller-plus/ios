import XCTest
import CoreFoundation
@testable import ControllerPlus

final class TrackpadGestureTests: XCTestCase {
  func testTouchEventIsOptionalAndTyped() throws {
    func clean(_ field: Any?) throws -> SurfaceNode {
      var raw: [String:Any] = ["type":"trackpad"]
      if let field { raw["touchEvent"] = field }
      return try XCTUnwrap(SurfaceModel.normalize(["v":1,"id":"pad","root":raw])).root
    }
    XCTAssertNil(try clean(nil).touchEvent)
    for bad: Any in ["",NSNull(),42,false,[String:Any]()] { XCTAssertNil(try clean(bad).touchEvent) }
    XCTAssertEqual(try clean("trackpad-touch").touchEvent,"trackpad-touch")
    XCTAssertEqual(try clean(String(repeating:"x",count:40)).touchEvent,String(repeating:"x",count:32))
  }
  @MainActor func testRecordedTrackpadSequences() throws {
    let url = ProcessInfo.processInfo.environment["TRACKPAD_VECTORS"].map { URL(fileURLWithPath:$0) }
      ?? Bundle(for:Self.self).url(forResource:"trackpad-vectors",withExtension:"json")!
    let data = try JSONSerialization.jsonObject(with:Data(contentsOf:url)) as! [String:Any]
    for fixture in data["cases"] as! [[String:Any]] {
      let name = fixture["id"] as! String
      let pad = SurfaceTrackpad(); var time = 0.0, events: [[Any]] = []
      pad.clock = { time/1000 }; pad.onEvent = { events.append([time,$0,$1]) }
      var node = SurfaceNode(type:"trackpad")
      node.event = "pointer"; node.clickEvent = "click"; node.scrollEvent = "scroll"
      node.touchEvent = fixture["legacy"] as? Bool == true ? nil : "touch"
      for step in fixture["steps"] as! [[Any]] {
        time = (step[0] as! NSNumber).doubleValue
        switch step[1] as! String {
        case "down": pad.begin((step[2] as! NSNumber).intValue,node:node,point:CGPoint(x:(step[3] as! NSNumber).doubleValue,y:(step[4] as! NSNumber).doubleValue))
        case "move": pad.move((step[2] as! NSNumber).intValue,point:CGPoint(x:(step[3] as! NSNumber).doubleValue,y:(step[4] as! NSNumber).doubleValue))
        case "up": pad.end((step[2] as! NSNumber).intValue,cancelled:false)
        case "tick": pad.recognizeHold()
        case "flush": pad.flush()
        default: pad.cancel()
        }
      }
      let expected = fixture["events"] as! [[Any]]
      XCTAssertEqual(events.count,expected.count,"\(name): \(events)")
      if events.count == expected.count {
        for (x,y) in zip(events,expected) {
          XCTAssertEqual(x[0] as! Double,(y[0] as! NSNumber).doubleValue,name)
          XCTAssertEqual(x[1] as! String,y[1] as! String,name)
          let p=x[2] as! [String:Any], q=y[2] as! [String:Any]
          XCTAssertEqual(Set(p.keys),Set(q.keys),name)
          for (k,v) in q {
            if let n=v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
              XCTAssertEqual((p[k] as? NSNumber)?.doubleValue ?? .nan,n.doubleValue,accuracy:1e-7,"\(name) \(k)")
            } else { XCTAssertEqual(p[k] as? NSObject,v as? NSObject,name) }
          }
        }
      }
      pad.cancel()
    }
  }
}
