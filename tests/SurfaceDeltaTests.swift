import XCTest
@testable import ControllerPlus

final class SurfaceDeltaTests: XCTestCase {
  private func raw(_ name: String) throws -> [String: Any] {
    let url = try XCTUnwrap(Bundle.main.url(forResource:"surface-demos",withExtension:"json"))
    let demos = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:[String:Any]])
    return try XCTUnwrap((demos[name]?["view"] as? [String:Any])?["surface"] as? [String:Any])
  }
  @MainActor func testSecretHoldCaptureAndReleaseUseTheSameCoverForPixelsAndAccessibility() async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene:scene), host = UIViewController()
    window.rootViewController = host
    window.isHidden = false
    let surface = GameSurfaceView(frame:CGRect(x:0,y:0,width:874,height:402))
    host.view.addSubview(surface)
    window.layoutIfNeeded()
    defer { surface.stop(); window.isHidden = true; surface.removeFromSuperview() }
    // UIKit delivers the scene's safe area on the next turn, especially on SE.
    // Settle it before recording pixels that must stay identical through capture.
    try await Task.sleep(for:.milliseconds(30))
    window.layoutIfNeeded(); host.view.layoutIfNeeded(); surface.layoutIfNeeded()
    surface.captureTime = 1.15
    XCTAssertTrue(surface.show(try raw("vampire")))
    let secret = try XCTUnwrap(surface.layout?.parts.first(where:{ $0.node.secret }))
    let glass = SurfacePaint.lcdGeometry(secret.rect,withMenu:secret.menu).glass
    let point = CGPoint(x:glass.midX,y:glass.midY)
    var events = 0; surface.onEvent = { _,_ in events += 1 }
    func a11y() -> UIAccessibilityElement? {
      (surface.accessibilityElements as? [UIAccessibilityElement])?.first(where:{ $0.accessibilityIdentifier == "surface.secret" })
    }
    func pixels() -> Data? {
      surface.layoutIfNeeded()
      surface.layer.sublayers?.forEach { $0.displayIfNeeded() }
      let format = UIGraphicsImageRendererFormat(); format.scale = 1
      return UIGraphicsImageRenderer(size:surface.bounds.size,format:format).image { surface.layer.render(in:$0.cgContext) }.pngData()
    }
    XCTAssertTrue(surface.secretCovered(secret)); XCTAssertEqual(a11y()?.accessibilityValue,"")
    let covered = try XCTUnwrap(pixels())
    surface.beginTouch(1,at:point)
    XCTAssertFalse(surface.secretCovered(secret)); XCTAssertEqual(a11y()?.accessibilityValue,secret.node.text)
    XCTAssertNotEqual(pixels(),covered)
    // The actual scene trait used by recording/mirroring, while the finger is still down.
    surface.traitOverrides.sceneCaptureState = .active
    try await Task.sleep(for:.milliseconds(30))
    XCTAssertEqual(surface.traitCollection.sceneCaptureState,.active)
    XCTAssertTrue(surface.secretCovered(secret))
    XCTAssertEqual(a11y()?.accessibilityValue,"")
    XCTAssertEqual(pixels(),covered)
    surface.endTouch(1,at:point)
    surface.beginTouch(2,at:point)
    XCTAssertTrue(surface.secretCovered(secret)); XCTAssertEqual(pixels(),covered)
    surface.traitOverrides.sceneCaptureState = .inactive
    try await Task.sleep(for:.milliseconds(30))
    XCTAssertFalse(surface.secretCovered(secret)); XCTAssertEqual(a11y()?.accessibilityValue,secret.node.text)
    surface.endTouch(2,at:CGPoint(x:-100,y:-100))
    XCTAssertTrue(surface.secretCovered(secret)); XCTAssertEqual(a11y()?.accessibilityValue,"")
    XCTAssertEqual(pixels(),covered); XCTAssertEqual(events,0)
  }
  @MainActor func testHeldButtonReleasesOutsideOnNewSurfaceAndRemoval() throws {
    let surface = GameSurfaceView(frame:CGRect(x:0,y:0,width:874,height:402))
    defer { surface.stop() }
    var frames: [(Int,Bool)] = []
    surface.onButton = { frames.append(($0,$1)) }
    var desc = try raw("vault-sync")
    XCTAssertTrue(surface.show(desc))
    let part = try XCTUnwrap(surface.layout?.parts.first(where:{ $0.node.type == "keys" }))
    let key = try XCTUnwrap(SurfaceModel.keyGrid(part.node,part.rect).first(where:{ $0.key.id == "hold" }))
    let center = CGPoint(x:key.rect.midX,y:key.rect.midY)
    surface.beginTouch(1,at:center)
    XCTAssertEqual(frames.last?.0,0); XCTAssertEqual(frames.last?.1,true)
    surface.endTouch(1,at:CGPoint(x:-100,y:-100))
    XCTAssertEqual(frames.map(\.1),[true,false])
    surface.beginTouch(1,at:center); surface.beginTouch(2,at:center)
    surface.endTouch(1,at:center)
    XCTAssertEqual(frames.last?.1,true)
    surface.endTouch(2,at:center)
    XCTAssertEqual(frames.map(\.1),[true,false,true,false])
    surface.beginTouch(3,at:center)
    desc["id"] = "next"
    XCTAssertTrue(surface.show(desc)); XCTAssertEqual(frames.last?.1,false)
    surface.beginTouch(4,at:center)
    // A host can also replace the key grid without changing the surface id.
    desc["root"] = ["type":"lcd","text":"Done"]
    XCTAssertTrue(surface.show(desc)); XCTAssertEqual(frames.last?.1,false)
    XCTAssertTrue(surface.show(try raw("vault-sync")))
    surface.beginTouch(5,at:center); surface.isHidden = true
    XCTAssertEqual(frames.last?.1,false)
    surface.isHidden = false; surface.beginTouch(6,at:center); surface.stop()
    XCTAssertEqual(frames.last?.1,false)
  }
  func testBuzzerScreenSquaresPaddlesAndPageDots() throws {
    let fit = SurfaceModel.fit(width:874,height:402,side:62,bottom:21)
    let hold = try XCTUnwrap(SurfaceModel.normalize(try raw("vault-sync")))
    let keys = SurfaceModel.layout(hold,fit).parts.flatMap { SurfaceModel.keyGrid($0.node,$0.rect) }
    let buzzer = try XCTUnwrap(keys.first(where:{ $0.key.id == "hold" }))
    XCTAssertEqual(buzzer.rect.width,190); XCTAssertEqual(buzzer.rect.height,190)
    let deck = try XCTUnwrap(SurfaceModel.normalize(try raw("deck")))
    let parts = SurfaceModel.layout(deck,fit).parts
    XCTAssertEqual(parts.filter(\.menu).count,1)
    for part in parts where part.node.shape == "screen" && part.node.type == "keys" {
      for key in SurfaceModel.keyGrid(part.node,part.rect) {
        XCTAssertLessThanOrEqual(key.rect.width,key.rect.height*1.751); XCTAssertLessThanOrEqual(key.rect.height,key.rect.width*1.101)
      }
    }
    let paddles = parts.filter { $0.node.type == "keys" && $0.node.shape == "paddle" }
    XCTAssertEqual(paddles.count,2)
    for paddle in paddles { XCTAssertGreaterThan(paddle.rect.height,paddle.rect.width * 2) }
    let lcd = try XCTUnwrap(parts.first(where:{ $0.node.pageCount != nil }))
    let dots = SurfacePaint.pageDots(lcd.node,lcd.rect,menu:lcd.menu)
    XCTAssertEqual(dots.count,lcd.node.pageCount)
    XCTAssertEqual(dots.filter(\.selected).count,1)
    XCTAssertTrue(dots[lcd.node.pageIndex].selected)
    let glass = SurfacePaint.lcdGeometry(lcd.rect,withMenu:lcd.menu).glass
    for dot in dots { XCTAssertTrue(glass.contains(dot.rect)); XCTAssertEqual(dot.rect.width,6); XCTAssertEqual(dot.rect.height,6) }
    for pair in zip(dots,dots.dropFirst()) { XCTAssertEqual(pair.1.rect.minX - pair.0.rect.maxX,4,accuracy:0.001) }
  }
  @MainActor func testTrackpadExactPayloadsTimingAndCoalescing() {
    let pad = SurfaceTrackpad()
    defer { pad.cancel() }
    var time = 0.0, events: [(String,[String:Any])] = []
    pad.clock = { time }; pad.onEvent = { events.append(($0,$1)) }
    var node = SurfaceNode(type:"trackpad")
    node.event = "move-custom"; node.clickEvent = "click-custom"; node.scrollEvent = "scroll-custom"
    func assertPayload(_ index: Int, _ event: String, _ payload: [String:Any], file: StaticString = #filePath, line: UInt = #line) {
      guard events.indices.contains(index) else { return XCTFail("Missing event \(index)",file:file,line:line) }
      XCTAssertEqual(events[index].0,event,file:file,line:line)
      XCTAssertEqual(events[index].1 as NSDictionary,payload as NSDictionary,file:file,line:line)
    }
    pad.begin(1,node:node,point:.zero); time = 0.1; pad.end(1,cancelled:false)
    XCTAssertEqual(events.count,2); assertPayload(0,"click-custom",["button":0,"down":true]); assertPayload(1,"click-custom",["button":0,"down":false])
    events = []; time = 1
    pad.begin(1,node:node,point:.zero); pad.begin(2,node:node,point:CGPoint(x:20,y:20))
    time = 1.1; pad.end(1,cancelled:false); pad.end(2,cancelled:false)
    XCTAssertEqual(events.count,2); assertPayload(0,"click-custom",["button":2,"down":true]); assertPayload(1,"click-custom",["button":2,"down":false])
    events = []; time = 2; pad.begin(1,node:node,point:.zero)
    pad.move(1,point:CGPoint(x:10,y:10)); pad.move(1,point:CGPoint(x:400,y:-400))
    XCTAssertTrue(events.isEmpty)
    pad.flush()
    XCTAssertEqual(events.count,4)
    XCTAssertEqual(events.reduce(0.0) { $0 + ($1.1["dx"] as! NSNumber).doubleValue },680,accuracy:1e-7)
    XCTAssertEqual(events.reduce(0.0) { $0 + ($1.1["dy"] as! NSNumber).doubleValue },-680,accuracy:1e-7)
    time = 2.6; pad.recognizeHold(); XCTAssertFalse(pad.dragging)
    pad.end(1,cancelled:false); XCTAssertEqual(events.count,4)
    events = []; time = 3
    pad.begin(1,node:node,point:.zero); pad.begin(2,node:node,point:CGPoint(x:20,y:20))
    pad.move(1,point:CGPoint(x:600,y:-600)); pad.move(2,point:CGPoint(x:620,y:-580)); pad.flush()
    XCTAssertEqual(events.count,7)
    XCTAssertEqual(events.reduce(0.0) { $0 + ($1.1["dx"] as! NSNumber).doubleValue },340,accuracy:1e-7)
    time = 3.2; pad.end(1,cancelled:false); pad.end(2,cancelled:false); XCTAssertEqual(events.count,7)
    events = []; time = 4; pad.begin(1,node:node,point:.zero)
    time = 4.44; pad.recognizeHold(); XCTAssertTrue(events.isEmpty)
    time = 4.46; pad.recognizeHold(); XCTAssertTrue(pad.dragging)
    assertPayload(0,"click-custom",["button":0,"down":true])
    pad.move(1,point:CGPoint(x:10,y:20)); pad.flush(); assertPayload(1,"move-custom",["dx":17,"dy":34])
    pad.end(1,cancelled:false); assertPayload(2,"click-custom",["button":0,"down":false]); XCTAssertEqual(events.count,3)
    events = []; time = 5; pad.begin(1,node:node,point:.zero)
    pad.move(1,point:CGPoint(x:10,y:0)); pad.move(1,point:.zero)
    time = 5.5; pad.recognizeHold(); XCTAssertFalse(pad.dragging)
    pad.cancel(); XCTAssertTrue(events.isEmpty)
  }
}
