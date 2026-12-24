import UIKit
import XCTest
@testable import ControllerPlus

final class SurfaceTests: XCTestCase {
  func testSecretCoverDefaultTakesTheLanguagesCapitalsAndAGamesOwnCoverIsKept() {
    let turkish = L10n.Catalog(tag: "tr", table: ["Hold to see": "Görmek için basılı tut", "Out of ink": "Mürekkep bitti"])
    XCTAssertEqual(SurfaceModel.cover(nil, words: turkish), "GÖRMEK İÇİN BASILI TUT")
    XCTAssertEqual(SurfaceModel.cover("", words: turkish), "GÖRMEK İÇİN BASILI TUT")
    XCTAssertEqual(SurfaceModel.cover("Tap to view", words: turkish), "Tap to view")
    XCTAssertEqual(SurfaceModel.cover(nil, words: L10n.Catalog(tag: "en", table: [:])), "HOLD TO SEE")
    XCTAssertEqual(turkish.capitals("Out of ink"), "MÜREKKEP BİTTİ")
  }
  private func demos() throws -> [String: [String: Any]] {
    let url = try XCTUnwrap(Bundle.main.url(forResource:"surface-demos",withExtension:"json"))
    return try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:[String:Any]])
  }
  private func raw(_ name: String) throws -> [String: Any] { let d = try demos(); return try XCTUnwrap((d[name]?["view"] as? [String:Any])?["surface"] as? [String:Any]) }
  func testEveryDemoFitsReferenceScreenList() throws {
    let screens: [[CGFloat]] = [[874,402,62,21],[956,440,62,21],[844,390,47,21],[667,375,0,0],[915,412,0,0],[1180,820,0,20],[740,360,24,0]]
    for (name,demo) in try demos() {
      let desc = try XCTUnwrap(SurfaceModel.normalize((demo["view"] as? [String:Any])?["surface"]))
      for s in screens {
        let fit = SurfaceModel.fit(width:s[0],height:s[1],side:s[2],bottom:s[3]), layout = SurfaceModel.layout(desc,fit)
        XCTAssertGreaterThan(layout.content.width,0); XCTAssertGreaterThan(layout.content.height,0)
        for (i,part) in layout.parts.enumerated() {
          XCTAssertTrue(layout.content.insetBy(dx:-0.01,dy:-0.01).contains(part.rect),"\(name) \(s) \(part.node.type)")
          XCTAssertGreaterThanOrEqual(min(part.rect.width,part.rect.height),40)
          for other in layout.parts.dropFirst(i + 1) { XCTAssertFalse(part.rect.insetBy(dx:0.01,dy:0.01).intersects(other.rect)) }
          if part.node.type == "canvas" { XCTAssertEqual(part.rect.width / part.rect.height,part.node.aspect,accuracy:0.01) }
          if part.node.type == "keys" {
            let grid = SurfaceModel.keyGrid(part.node,part.rect), tray = SurfaceModel.keyTray(part.node,part.rect)
            XCTAssertTrue(part.rect.insetBy(dx:-0.01,dy:-0.01).contains(tray))
            for (i,key) in grid.enumerated() {
              XCTAssertTrue(tray.insetBy(dx:-0.01,dy:-0.01).contains(key.rect)); XCTAssertGreaterThanOrEqual(min(key.rect.width,key.rect.height),part.node.shape == "paddle" ? 24 : 30)
              for other in grid.dropFirst(i + 1) { XCTAssertFalse(key.rect.insetBy(dx:0.01,dy:0.01).intersects(other.rect)) }
            }
          }
        }
      }
    }
  }
  func testNormalizationAndLimits() throws {
    XCTAssertNil(SurfaceModel.normalize(nil)); XCTAssertNil(SurfaceModel.normalize(["v":2,"root":["type":"lcd"]])); XCTAssertNil(SurfaceModel.normalize(["v":true,"root":["type":"lcd"]]))
    XCTAssertNil(SurfaceModel.normalize(["v":1,"root":["type":"iframe"]]))
    let raw: [String: Any] = ["v":1,"id":"x","accent":"red","root":["type":"column","children":[["type":"lcd","title":String(repeating:"T",count:500),"size":99999,"timer":["left":-4,"total":0]],["type":"keys","keys":[["id":"a","color":"red","event":"go","button":99]]],["type":"script"],["type":"keyboard","charset":"emoji","slots":99]]]]
    let clean = try XCTUnwrap(SurfaceModel.normalize(raw)); XCTAssertEqual(clean.root.children.count,3); XCTAssertNil(clean.accent)
    XCTAssertEqual(clean.root.children[0].title.count,80); XCTAssertEqual(clean.root.children[0].size,2000); XCTAssertEqual(clean.root.children[0].timer?.left,0); XCTAssertEqual(clean.root.children[0].timer?.total,1)
    XCTAssertNil(clean.root.children[1].keys[0].color); XCTAssertNil(clean.root.children[1].keys[0].button)
    XCTAssertEqual(clean.root.children[2].slots,24); XCTAssertEqual(clean.root.children[2].charset,"letters")
    var deep: [String:Any] = ["type":"lcd"]
    for _ in 0..<7 { deep = ["type":"row","children":[deep]] }
    XCTAssertNil(SurfaceModel.normalize(["v":1,"root":deep]))
    let keys = (0..<100).map { ["id":"k\($0)"] }
    let many = try XCTUnwrap(SurfaceModel.normalize(["v":1,"root":["type":"keys","keys":keys]])); XCTAssertEqual(many.root.keys.count,32)
    let rows = (0..<50).map { _ in ["type":"keys","keys":keys] as [String:Any] }
    let limited = try XCTUnwrap(SurfaceModel.normalize(["v":1,"root":["type":"column","children":rows]]))
    func cost(_ n: SurfaceNode) -> Int { 1 + n.keys.count + n.children.reduce(0) { $0 + cost($1) } }
    XCTAssertLessThanOrEqual(cost(limited.root),160)
    XCTAssertEqual(SurfaceModel.number(true,0,50,7),7); XCTAssertEqual(SurfaceModel.number(Double.nan,0,50,7),7)
    XCTAssertNotNil(SurfaceModel.color("#112233aa")); XCTAssertNil(SurfaceModel.color("#112233zz"))
    // A filled (vivid) screen key needs a colour to fill with.
    let filled = try XCTUnwrap(SurfaceModel.normalize(["v":1,"root":["type":"keys","shape":"screen","keys":[["id":"a","fill":true,"color":"#22b46b"],["id":"b","fill":true]]]]))
    XCTAssertTrue(filled.root.keys[0].fill); XCTAssertFalse(filled.root.keys[1].fill)
    // Badges are short and toned; gestures are only hold and double.
    let live = try XCTUnwrap(SurfaceModel.normalize(["v":1,"root":["type":"keys","shape":"screen","keys":[
      ["id":"a","badge":"  LIVE 1:02:11  ","badgeTone":"alert","gestures":["hold","double","triple"]],
      ["id":"b","badge":"a much longer badge than fits","badgeTone":"neon","gestures":"hold"],
      ["id":"c","badge":"   "]]]]))
    XCTAssertEqual(live.root.keys[0].badge,"LIVE 1:02:11"); XCTAssertEqual(live.root.keys[0].badgeTone,"alert"); XCTAssertEqual(live.root.keys[0].gestures,["hold","double"])
    XCTAssertEqual(live.root.keys[1].badge?.count,12); XCTAssertNil(live.root.keys[1].badgeTone); XCTAssertEqual(live.root.keys[1].gestures,[])
    XCTAssertNil(live.root.keys[2].badge)
  }
  func testTimerIsLocalAndClamped() {
    let timer = SurfaceTimer(left:42,total:50)
    XCTAssertEqual(SurfaceModel.timerLeft(timer,receivedAt:10,now:11.25),40.75)
    XCTAssertEqual(SurfaceModel.timerLeft(timer,receivedAt:10,now:100),0)
    XCTAssertEqual(SurfaceModel.timerLeft(timer,receivedAt:10,now:0),42)
  }
  @MainActor func testTypingUpdateIdentityAndSubmission() throws {
    let surface = GameSurfaceView(frame:CGRect(x:0,y:0,width:874,height:402)); surface.playerLanguage = "en"
    var events: [(String,[String:Any])] = []; surface.onEvent = { events.append(($0,$1)) }
    var description = try raw("guess"); XCTAssertTrue(surface.show(description))
    func tap(_ id: String) throws {
      let part = try XCTUnwrap(surface.layout?.parts.first { $0.node.type == "keyboard" })
      let key = try XCTUnwrap(surface.boardKeys(part).first { $0.key.id == id })
      surface.activate(try XCTUnwrap(surface.target(CGPoint(x:key.rect.midX,y:key.rect.midY))))
    }
    try tap("char:c"); try tap("char:a"); try tap("char:t")
    XCTAssertEqual(surface.text.value,"cat")
    XCTAssertTrue(surface.show(description)); XCTAssertEqual(surface.text.value,"cat")
    try tap("enter:"); XCTAssertEqual(events.last?.0,"guess"); XCTAssertEqual(events.last?.1["text"] as? String,"cat"); XCTAssertEqual(surface.text.value,"")
    try tap("enter:"); XCTAssertEqual(events.count,1)
    try tap("char:d"); description["id"] = "new"; XCTAssertTrue(surface.show(description)); XCTAssertEqual(surface.text.value,"")
    surface.stop()
  }
  /// Two quick letters after Shift: the first one ends Shift under the second finger. A page
  /// change under a finger is another set of keys, and types nothing.
  @MainActor func testTheSecondOfTwoQuickLettersAfterShiftArrives() throws {
    let surface = GameSurfaceView(frame:CGRect(x:0,y:0,width:874,height:402)); surface.playerLanguage = "en"
    XCTAssertTrue(surface.show(["v":1,"id":"chat","root":["type":"keyboard","charset":"text","language":"en","submit":["event":"say","label":"Send"]]]))
    func at(_ id: String) throws -> CGPoint {
      let part = try XCTUnwrap(surface.layout?.parts.first { $0.node.type == "keyboard" })
      let rect = try XCTUnwrap(surface.boardKeys(part).first { $0.key.id == id }?.rect)
      return CGPoint(x:rect.midX,y:rect.midY)
    }
    func tap(_ id: String) throws { let p = try at(id); surface.beginTouch("tap",at:p); surface.endTouch("tap",at:p) }
    try tap("shift:")
    let h = try at("char:H"), i = try at("char:I")
    let board = try XCTUnwrap(surface.layout?.parts.first { $0.node.type == "keyboard" })
    func down() -> [String] { surface.boardKeysDown(board).map { String($0.split(separator:"/").last ?? "") }.sorted() }
    surface.beginTouch(1,at:h); surface.beginTouch(2,at:i)
    XCTAssertEqual(down(),["char:H","char:I"])
    surface.endTouch(1,at:h)
    XCTAssertEqual(down(),["char:i"],"The held key has a small letter now and still looks pressed")
    surface.endTouch(2,at:i)
    XCTAssertEqual(down(),[])
    XCTAssertEqual(surface.text.value,"Hi")
    let k = try at("char:k")
    surface.beginTouch(1,at:k); try tap("page:"); surface.endTouch(1,at:k)
    XCTAssertEqual(surface.text.value,"Hi")
    surface.stop()
  }
  @MainActor func testStrokeChunksToolsUndoSharedCanvas() throws {
    let surface = GameSurfaceView(frame:CGRect(x:0,y:0,width:874,height:402))
    var events: [(String,[String:Any])] = []; surface.onEvent = { events.append(($0,$1)) }
    XCTAssertTrue(surface.show(try raw("artist")))
    let paper = try XCTUnwrap(surface.layout?.parts.first { $0.node.type == "canvas" }), r = paper.rect
    let target = try XCTUnwrap(surface.target(CGPoint(x:r.midX,y:r.midY)))
    surface.beginDrawing(CGPoint(x:r.minX,y:r.minY),target)
    surface.moveDrawing((1...55).map { CGPoint(x:r.minX + CGFloat($0) / 60 * r.width,y:r.midY) },target)
    surface.finishDrawing(target.node)
    XCTAssertEqual(surface.strokes.count,1); XCTAssertGreaterThan(events.count,2)
    let packets = events.filter { $0.0 == "stroke" }.compactMap { $0.1["points"] as? [[Double]] }
    XCTAssertTrue(packets.allSatisfy { !$0.isEmpty && $0.count <= 20 })
    for pair in zip(packets,packets.dropFirst()) { XCTAssertEqual(pair.0.last,pair.1.first) }
    let undo = try XCTUnwrap(surface.layout?.parts.flatMap { part in SurfaceModel.keyGrid(part.node,part.rect) }.first { $0.key.id == "undo" })
    surface.activate(try XCTUnwrap(surface.target(CGPoint(x:undo.rect.midX,y:undo.rect.midY))))
    XCTAssertEqual(events.last?.0,"undo"); XCTAssertEqual(events.last?.1["stroke"] as? Int,1); XCTAssertTrue(surface.strokes.isEmpty)
    let adopted: [String:Any] = ["canvas":[["points":[[0.1,0.2],[0.2,0.3]],"color":"#292d37","width":4,"stroke":8]]]
    surface.shared(adopted); XCTAssertEqual(surface.strokes.count,1)
    surface.beginDrawing(CGPoint(x:r.midX,y:r.midY),target); surface.finishDrawing(target.node)
    XCTAssertEqual(surface.strokes.last?.stroke,9)
    surface.shared(["canvas":[]]); XCTAssertTrue(surface.strokes.isEmpty)
    surface.stop()
  }
  @MainActor func testDeckKeyGesturesTapHoldAndDouble() throws {
    let surface = GameSurfaceView(frame:CGRect(x:0,y:0,width:874,height:402))
    var events: [[String:Any]] = []; surface.onEvent = { if $0 == "deck-key" { events.append($1) } }
    XCTAssertTrue(surface.show(["v":1,"id":"deck/test","root":["type":"keys","shape":"screen","keys":[["id":"k","label":"Deaths","event":"deck-key","payload":["page":"p","key":"k"],"gestures":["hold","double"]]]]]))
    let parts = try XCTUnwrap(surface.layout?.parts)
    let key = try XCTUnwrap(parts.flatMap { SurfaceModel.keyGrid($0.node,$0.rect) }.first { $0.key.id == "k" })
    let at = CGPoint(x:key.rect.midX,y:key.rect.midY)
    func wait(_ s: Double) { RunLoop.main.run(until:Date().addingTimeInterval(s)) }
    // A tap waits for a possible second tap, then goes out without a gesture.
    surface.beginTouch(1,at:at); surface.endTouch(1,at:at)
    XCTAssertTrue(events.isEmpty); wait(0.4)
    XCTAssertEqual(events.count,1); XCTAssertNil(events.first?["gesture"]); XCTAssertEqual(events.first?["key"] as? String,"k")
    // Two quick taps: one double tap.
    events = []; surface.beginTouch(2,at:at); surface.endTouch(2,at:at); surface.beginTouch(3,at:at); surface.endTouch(3,at:at); wait(0.4)
    XCTAssertEqual(events.count,1); XCTAssertEqual(events.first?["gesture"] as? String,"double")
    // Held past 450 ms: a hold, and the release sends nothing more.
    events = []; surface.beginTouch(4,at:at); wait(0.6); surface.endTouch(4,at:at); wait(0.4)
    XCTAssertEqual(events.count,1); XCTAssertEqual(events.first?["gesture"] as? String,"hold")
    // A tap, then a hold before the double-tap window ends: both arrive, the tap first.
    events = []; surface.beginTouch(5,at:at); surface.endTouch(5,at:at); wait(0.1); surface.beginTouch(6,at:at); wait(0.6); surface.endTouch(6,at:at); wait(0.4)
    XCTAssertEqual(events.count,2); XCTAssertNil(events.first?["gesture"]); XCTAssertEqual(events.last?["gesture"] as? String,"hold")
    surface.stop()
  }
  @MainActor func testSecretMenuAndConfirmSelection() throws {
    let surface = GameSurfaceView(frame:CGRect(x:0,y:0,width:874,height:402))
    var events: [(String,[String:Any])] = []; surface.onEvent = { events.append(($0,$1)) }
    XCTAssertTrue(surface.show(try raw("vampire")))
    XCTAssertEqual(surface.layout?.parts.filter(\.menu).count,1)
    XCTAssertEqual(surface.layout?.parts.first(where: \.menu)?.path,"1.0")
    let elements = try XCTUnwrap(surface.accessibilityElements as? [UIAccessibilityElement])
    let secret = try XCTUnwrap(elements.first { $0.accessibilityIdentifier == "surface.secret" })
    XCTAssertEqual(secret.accessibilityLabel,"Hold to see your role"); XCTAssertEqual(secret.accessibilityValue,"")
    let parts = try XCTUnwrap(surface.layout?.parts)
    let commit = try XCTUnwrap(parts.flatMap { SurfaceModel.keyGrid($0.node,$0.rect) }.first { $0.key.id == "commit" })
    let center = CGPoint(x:commit.rect.midX,y:commit.rect.midY)
    XCTAssertNil(surface.target(center))
    let pick = try XCTUnwrap(parts.flatMap { SurfaceModel.keyGrid($0.node,$0.rect) }.first { $0.key.id == "p-b" })
    surface.activate(try XCTUnwrap(surface.target(CGPoint(x:pick.rect.midX,y:pick.rect.midY))))
    surface.activate(try XCTUnwrap(surface.target(center)))
    XCTAssertEqual(events.last?.0,"accuse"); XCTAssertEqual(events.last?.1["target"] as? String,"b")
    surface.stop()
  }
  @MainActor func testTrackpadGesturesAndCancellation() {
    let pad = SurfaceTrackpad()
    var time: Double = 0, events: [(String,[String:Any])] = []
    pad.clock = { time }; pad.onEvent = { events.append(($0,$1)) }
    var node = SurfaceNode(type:"trackpad"); node.event = "pointer"
    pad.begin(1,node:node,point:CGPoint(x:20,y:20)); time = 0.1; pad.end(1,cancelled:false)
    XCTAssertEqual(events.map(\.0),["click","click"]); XCTAssertEqual(events[0].1["down"] as? Bool,true); XCTAssertEqual(events[1].1["down"] as? Bool,false)
    events = []; time = 1; pad.begin(1,node:node,point:.zero); pad.begin(2,node:node,point:CGPoint(x:20,y:20)); time = 1.1; pad.end(1,cancelled:false); pad.end(2,cancelled:false)
    XCTAssertEqual(events.count,2); XCTAssertTrue(events.allSatisfy { $0.1["button"] as? Int == 2 })
    events = []; time = 2; pad.begin(1,node:node,point:.zero); pad.begin(2,node:node,point:CGPoint(x:20,y:20)); pad.move(1,point:CGPoint(x:0,y:40)); pad.move(2,point:CGPoint(x:20,y:60)); pad.flush(); time = 2.3; pad.end(1,cancelled:false); pad.end(2,cancelled:false)
    XCTAssertEqual(events.map(\.0),["scroll"]); XCTAssertGreaterThan(events[0].1["dy"] as? CGFloat ?? 0,0)
    events = []; time = 3; pad.begin(1,node:node,point:.zero); time = 3.45; pad.recognizeHold(); pad.move(1,point:CGPoint(x:400,y:20)); pad.flush(); pad.cancel()
    XCTAssertEqual(events.first?.1["down"] as? Bool,true); XCTAssertEqual(events.last?.1["down"] as? Bool,false); XCTAssertEqual(events[1].0,"pointer"); XCTAssertEqual(events[1].1["dx"] as? CGFloat,200)
    XCTAssertFalse(pad.dragging); XCTAssertTrue(pad.fingers.isEmpty)
  }

}

/// The bounded controller (Kaan, 5 Nov 2026): the gray hardware stays inside the screen, shaped
/// by its curves rather than by shrinking controls; every recess keeps a plastic border.
final class BoundedShellTests: XCTestCase {
  /// ScreenFit.fitting's arithmetic for a landscape screen in points (side: the island's
  /// reservation or the safe area). A gamepad passes the 16:9 floor: on a tablet its canvas is
  /// 16:9 and centred.
  private func fit(_ w: CGFloat, _ h: CGFloat, side: CGFloat = 0, bottom: CGFloat = 0, height: CGFloat = 450, minAspect: CGFloat = 0) -> ScreenFit {
    let centred = w / h < minAspect, aspect = max(w / h, minAspect), width = max(940, height * aspect)
    var f = ScreenFit(size: CGSize(width: width, height: centred ? width / aspect : width * h / w))
    f.scale = centred ? w / f.size.width : h / f.size.height
    f.offset = centred ? (h - f.size.height * f.scale) / 2 : 0
    f.side = max(12, side / f.scale); f.bottom = max(8, max(0, bottom - f.offset) / f.scale)
    return f
  }
  private static let sizes: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [(874, 402, 58, 21), (956, 440, 58, 21), (844, 390, 47, 21), (915, 412, 0, 0), (667, 375, 0, 0), (1180, 820, 0, 20)]
  private var screens: [(pad: ScreenFit, console: ScreenFit)] {
    Self.sizes.map { (fit($0.0, $0.1, side: $0.2, bottom: $0.3, minAspect: ScreenFit.padMinAspect), fit($0.0, $0.1, side: $0.2, bottom: $0.3)) }
  }
  private var layouts: [(String, PadLayout)] {
    screens.flatMap { fits -> [(String, PadLayout)] in
      let s = fits.pad, name = "\(Int(s.size.width))x\(Int(s.size.height)) side \(Int(s.side))"
      return [("classic " + name, PadLayout.make(complete: false, twoButtons: false, analog: false, triggers: .inner, screen: s)),
              ("two " + name, PadLayout.make(complete: false, twoButtons: true, analog: false, triggers: .inner, screen: s)),
              ("stick " + name, PadLayout.make(complete: false, twoButtons: false, analog: true, triggers: .inner, screen: s)),
              ("full inner " + name, PadLayout.make(complete: true, twoButtons: false, analog: false, triggers: .inner, screen: s)),
              ("full top " + name, PadLayout.make(complete: true, twoButtons: false, analog: false, triggers: .stacked, screen: s)),
              ("console " + name, PadLayout.console(screen: fits.console))]
    }
  }
  /// Where the outline crosses the vertical line at `x`, searching from `inside` (a point on the
  /// body) toward `edge` (a height off it).
  private func edgeY(_ body: CGPath, x: CGFloat, inside: CGFloat, edge: CGFloat) -> CGFloat {
    var lo = inside, hi = edge
    for _ in 0..<40 { let m = (lo + hi) / 2; if body.contains(CGPoint(x: x, y: m)) { lo = m } else { hi = m } }
    return (lo + hi) / 2
  }
  /// Kaan, 11 November 2026: the body curves inward only a little between the grips, like a real
  /// pad's: a shallow dip along the top (at most a third of the old 14 units), a shallow arch along
  /// the bottom (at most a quarter of the old 62), no steep notch walls, on every layout and screen.
  func testTheEdgesBetweenTheGripsCurveGently() {
    for (name, l) in layouts where l.kind != .console {
      let left = l.grips[0], right = l.grips[1], b = l.bounds, body = l.bodyPath(), middle = (left.side.y + b.maxY) / 2
      XCTAssertGreaterThanOrEqual(l.topDip, left.peak.y, name)
      XCTAssertLessThanOrEqual(l.topDip - left.peak.y, 14 / 3 + 0.001, "\(name): the top dips \(l.topDip - left.peak.y)")
      XCTAssertLessThanOrEqual(b.maxY - l.waist, 62 / 4 + 0.001, "\(name): the waist rises \(b.maxY - l.waist)")
      XCTAssertGreaterThan(b.maxY - l.waist, 2, "\(name): the arch is still there")
      for (from, to, top) in [(left.peak.x, right.peak.x, true), (left.base.x, right.base.x, false)] {
        var last: CGPoint?
        for x in stride(from: from + 1, to: to - 1, by: 4) {
          let y = top ? edgeY(body, x: x, inside: middle, edge: 0) : edgeY(body, x: x, inside: middle, edge: l.size.height)
          if top { XCTAssertTrue(y >= left.peak.y - 0.6 && y <= l.topDip + 0.6, "\(name): top edge at \(y) by x \(x)") }
          else { XCTAssertTrue(y <= b.maxY + 0.6 && y >= l.waist - 0.6, "\(name): bottom edge at \(y) by x \(x)") }
          if let last { XCTAssertLessThan(abs(y - last.y) / (x - last.x), 0.12, "\(name): a steep edge by x \(x)") }
          last = CGPoint(x: x, y: y)
        }
      }
    }
  }
  /// On a tablet the gamepad keeps a real pad's proportions: a 16:9 canvas across the width,
  /// centred, the body (shoulders included) 1.55 to 2.1 times as wide as it is tall, and the same
  /// pad as a 16:9 phone's. Phones (16:9 and wider) keep exactly the fit they had.
  @MainActor func testTabletsKeepARealPadsProportionsAndPhonesKeepTheirFit() {
    for (w, h) in [(1376.0, 1032.0), (1210, 834), (1180, 820), (1133, 744), (1024, 768), (1280, 800), (951, 669)] as [(CGFloat, CGFloat)] {
      let view = UIView(frame: CGRect(x: 0, y: 0, width: w, height: h)), f = ScreenFit.fitting(view, height: 450, minAspect: ScreenFit.padMinAspect)
      XCTAssertEqual(f.size.width / f.size.height, 16 / 9, accuracy: 1e-9, "\(w)x\(h)")
      XCTAssertEqual(f.size.width * f.scale, w, accuracy: 1e-9, "\(w)x\(h): fills the width")
      XCTAssertEqual(f.offset * 2 + f.size.height * f.scale, h, accuracy: 1e-9, "\(w)x\(h): centred")
      XCTAssertGreaterThan(f.offset, 0)
      let phone = ScreenFit.fitting(UIView(frame: CGRect(x: 0, y: 0, width: 800, height: 450)), height: 450, minAspect: ScreenFit.padMinAspect)
      for (complete, two, analog, triggers) in [(false, false, false, PadLayout.Triggers.inner), (false, true, false, .inner), (false, false, true, .inner), (true, false, false, .inner), (true, false, false, .stacked), (true, false, false, .off)] {
        let l = PadLayout.make(complete: complete, twoButtons: two, analog: analog, triggers: triggers, screen: f)
        let box = l.bodyPath().boundingBoxOfPath, flaps = [true, false].map { l.shoulderFlap(left: $0, trigger: triggers == .stacked).top }
        let aspect = box.width / (box.maxY - min(box.minY, flaps.min()!))
        XCTAssertTrue(aspect >= 1.55 && aspect <= 2.1, "\(w)x\(h) \(complete) \(triggers): body \(aspect)")
        let same = PadLayout.make(complete: complete, twoButtons: two, analog: analog, triggers: triggers, screen: phone)
        XCTAssertEqual(l.lcd, same.lcd); XCTAssertEqual(l.grips, same.grips); XCTAssertEqual(l.select, same.select); XCTAssertEqual(l.waist, same.waist)
      }
    }
    for (w, h) in [(874.0, 402.0), (956, 440), (844, 390), (915, 412), (667, 375), (932, 430)] as [(CGFloat, CGFloat)] {
      let view = UIView(frame: CGRect(x: 0, y: 0, width: w, height: h))
      XCTAssertEqual(ScreenFit.fitting(view, height: 450, minAspect: ScreenFit.padMinAspect), ScreenFit.fitting(view, height: 450), "\(w)x\(h)")
    }
  }
  /// The pad view draws, lights and names its centred canvas on a tablet: every part, the glow,
  /// the LCD and the accessibility frames move with it.
  @MainActor func testThePadDrawsItsCentredCanvasOnATablet() throws {
    let p = ControllerPad(frame: CGRect(x: 0, y: 0, width: 1376, height: 1032)); p.animation = false; p.completeControls = true; p.refreshLayout(); p.layoutIfNeeded()
    XCTAssertEqual(p.drawnRect.minX, 0, accuracy: 1e-6); XCTAssertEqual(p.drawnRect.width, 1376, accuracy: 1e-6)
    XCTAssertEqual(p.drawnRect.minY, (1032 - 1376 * 9 / 16) / 2, accuracy: 1e-6)
    let k = p.drawnRect.width / p.layout.size.width, dy = p.drawnRect.minY
    let named = try XCTUnwrap(p.accessibilityElements).compactMap { $0 as? UIAccessibilityElement }
    let south = try XCTUnwrap(named.first { $0.accessibilityIdentifier == "face.south" }), c = try XCTUnwrap(p.layout.facePositions[2])
    XCTAssertEqual(south.accessibilityFrameInContainerSpace.midX, c.x * k, accuracy: 0.5)
    XCTAssertEqual(south.accessibilityFrameInContainerSpace.midY, c.y * k + dy, accuracy: 0.5)
    XCTAssertTrue(p.drawnRect.insetBy(dx: -1, dy: -1).contains(p.screen.frame), "the LCD sits in the drawn pad")
    let glow = p.glow.silhouette.reduce(CGRect.null) { $0.union($1.boundingBoxOfPath) }
    XCTAssertGreaterThan(glow.minY, dy, "the glow follows the centred body"); XCTAssertLessThan(glow.maxY, p.drawnRect.maxY)
  }
  /// Points around a closed shape, pushed out by `by` along each point's outward direction.
  private func ring(_ path: CGPath, by: CGFloat) -> [CGPoint] {
    let b = path.boundingBoxOfPath, c = CGPoint(x: b.midX, y: b.midY)
    var pts: [CGPoint] = []
    // Sample the outline by rays from the centre (the recesses are convex).
    for k in 0..<240 {
      let a = CGFloat(k) * .pi / 120, d = CGPoint(x: cos(a), y: sin(a))
      var lo: CGFloat = 0, hi = max(b.width, b.height)
      for _ in 0..<30 { let m = (lo + hi) / 2; if path.contains(CGPoint(x: c.x + d.x * m, y: c.y + d.y * m)) { lo = m } else { hi = m } }
      pts.append(CGPoint(x: c.x + d.x * (lo + by), y: c.y + d.y * (lo + by)))
    }
    return pts
  }
  private func circle(_ c: CGPoint, _ r: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2), transform: nil) }

  func testTheOutlineStaysInsideTheScreen() {
    for (name, l) in layouts {
      let box = l.bodyPath().boundingBoxOfPath, b = l.bounds.insetBy(dx: -0.5, dy: -0.5)
      XCTAssertTrue(b.contains(box), "\(name): body \(box) outside \(l.bounds)")
      XCTAssertGreaterThanOrEqual(l.bounds.minX, l.screen.side - 0.01, "\(name): the island's side is black")
      guard l.kind != .console else { continue }
      for left in [true, false] {
        let s = l.bumperPath(left: left).boundingBoxOfPath
        XCTAssertTrue(b.contains(s), "\(name): shoulder \(s)")
        if l.triggers && l.triggerStyle == .stacked { XCTAssertTrue(b.contains(l.topTriggerPath(left: left).boundingBoxOfPath), "\(name): top trigger") }
      }
    }
  }
  func testEveryRecessKeepsItsPlastic() {
    for (name, l) in layouts {
      let body = l.bodyPath()
      var recesses: [(String, CGPath)] = [("face dish", circle(l.face, l.faceDish))]
      if l.hasDpad { recesses.append(("D-pad", circle(l.dpad, l.dpadRecess))) }
      for c in [l.leftStick, l.rightStick].compactMap({ $0 }) { recesses.append(("stick", circle(c, l.stickWell))) }
      let f = l.facePositions, r = l.faceButtonRadius
      for (a, b) in l.twoButtons ? [(f[2]!, f[1]!)] : [(f[3]!, f[0]!), (f[2]!, f[1]!)] {
        let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        recesses.append(("face pair", l.pill(mid, length: hypot(b.x - a.x, b.y - a.y) + r * 2.5, thickness: r * 2.5, angle: atan2(b.y - a.y, b.x - a.x) * 180 / .pi)))
      }
      if l.kind == .complete && l.triggerStyle == .inner {
        for left in [true, false] { let t = l.innerTrigger(left: left); recesses.append(("trigger", l.pill(t.center, length: 92, thickness: 44, angle: t.angle))) }
      }
      if let c = l.proKey {
        let s = l.proSize, well = CGRect(x: c.x - s.width / 2 - 7, y: c.y - s.height / 2 - 6, width: s.width + 14, height: s.height + 12)
        recesses.append(("PRO well", CGPath(roundedRect: well, cornerWidth: well.height / 2, cornerHeight: well.height / 2, transform: nil)))
      }
      for (what, path) in recesses {
        let outside = ring(path, by: PadLayout.plasticClearance - 0.1).filter { !body.contains($0) }
        XCTAssertTrue(outside.isEmpty, "\(name): \(what) reaches the edge at \(outside.first.map { "\($0)" } ?? "")")
      }
    }
  }
  func testStartAndSelectNamesClearTheirNeighbours() {
    let a = -22 * CGFloat.pi / 180
    for (name, l) in layouts where l.kind == .complete {
      for (word, key, well, radius) in [("SELECT", l.select, l.dpad, l.dpadRecess), ("START", l.start, l.rightStick!, l.stickWell)] {
        let at = l.labelCenter(below: key, gap: l.nameGap)
        var closest = CGFloat.greatestFiniteMagnitude
        for i in stride(from: CGFloat(-16), through: 16, by: 0.5) { for j: CGFloat in [-3.75, 3.75] {
          let p = CGPoint(x: at.x + i * cos(a) - j * sin(a), y: at.y + i * sin(a) + j * cos(a))
          closest = min(closest, hypot(p.x - well.x, p.y - well.y))
        } }
        XCTAssertGreaterThanOrEqual(closest - radius, 4, "\(name): \(word)'s name runs into its neighbour")
      }
    }
  }
  /// SCAN QR's light never touches its printed name (Kaan, 18 Dec 2026), on every built-in layout
  /// and on every build-your-own layout whose names had to come closer to their keys: the glow
  /// (from the pipe's outer edge, 4 units past the key) ends at least 0.4 units above the capitals.
  func testScanQRsGlowStopsAboveItsName() {
    var closed = 0
    func check(_ l: PadLayout, _ name: String) {
      let capitals = Paint.rounded(l.keyNameSize, .bold).capHeight
      if l.nameGap < PadLayout.centreNameGap(l.kind) { closed += 1 }
      XCTAssertGreaterThanOrEqual(l.nameGap - capitals / 2 - (4 + l.scanGlow), 0.4, "\(name): gap \(l.nameGap), glow \(l.scanGlow)")
    }
    for (name, l) in layouts where l.kind != .console { check(l, name) }
    let notched = fit(874, 402, side: 62, bottom: 21, minAspect: ScreenFit.padMinAspect)
    for left in PartsChoice.partIDs.prefix(9) { for right in PartsChoice.partIDs.prefix(9) where left != "none" || right != "none" {
      if let l = PadLayout.parts(PartsChoice(left: left, right: right, shoulders: "lr-triggers"), compactBody: false, start: false, screen: notched) { check(l, "\(left)+\(right) on 874x402") }
    } }
    XCTAssertGreaterThan(closed, 0, "some layouts close the names' gap, so the glow is checked short")
  }
}

extension SurfaceTests {
  func testSettingsHitRegionsNeverShareArea() {
    for (w,h) in [(667.0,375.0),(740,360),(844,390),(932,430),(1024,768),(1366,1024)] { for complete in [false,true] {
      let width = max(940,450 * w / h), height = width * h / w
      let l = PadLayout.make(complete:complete,twoButtons:false,analog:false,screen:ScreenFit(size:CGSize(width:width,height:height),scale:h/height))
      let directions = l.dpadHits
      for (i,r) in directions.enumerated() {
        XCTAssertGreaterThanOrEqual(r.width * l.screen.scale,44-0.0001)
        for other in directions.dropFirst(i+1) { XCTAssertFalse(r.insetBy(dx:0.0001,dy:0.0001).intersects(other)) }
      }
      let hits = [8,9,16].map { l.menuHit($0) }
      for (i,r) in hits.enumerated() {
        XCTAssertGreaterThanOrEqual(r.height * l.screen.scale,44-0.0001)
        for other in hits.dropFirst(i+1) { XCTAssertFalse(r.insetBy(dx:0.0001,dy:0.0001).intersects(other)) }
      }
    } }
  }
}

extension SurfaceTests {
  @MainActor func testImmediateKeyboardAndQuickControl() throws {
    let raw: [String:Any] = ["v":1,"id":"live","root":["type":"column","children":[
      ["type":"lcd","entry":true,"size":120,"quick":["id":"swap","label":"Use trackpad","icon":"trackpad","event":"swap","payload":["to":"trackpad"]]],
      ["type":"keyboard","charset":"text","input":["event":"typing"]]
    ]]]
    let view = GameSurfaceView(frame:CGRect(x:0,y:0,width:844,height:390));view.playerLanguage = "en"
    var events: [(String,[String:Any])] = [];view.onEvent = { events.append(($0,$1)) }
    XCTAssertTrue(view.show(raw))
    let layout = try XCTUnwrap(view.layout), board = try XCTUnwrap(layout.parts.first { $0.node.type == "keyboard" })
    let letter = try XCTUnwrap(view.boardKeys(board).first { $0.key.id == "char:a" })
    let point = CGPoint(x:letter.rect.midX,y:letter.rect.midY)
    view.beginTouch(1,at:point)
    XCTAssertEqual(events.count,0,"An accent-capable letter waits for release or alternate selection")
    view.endTouch(1,at:point);XCTAssertEqual(events.count,1)
    XCTAssertEqual(events.first?.0,"typing");XCTAssertEqual(events.first?.1["text"] as? String,"a")
    let lcd = try XCTUnwrap(layout.parts.first { $0.node.type == "lcd" }), quick = try XCTUnwrap(lcd.node.quick)
    let g = SurfacePaint.lcdGeometry(lcd.rect,quick:quick,minimum:lcd.node.keyMinimum), center = try XCTUnwrap(g.quick)
    let target = try XCTUnwrap(view.target(center));XCTAssertEqual(target.kind,.quick)
    XCTAssertGreaterThanOrEqual(target.rect.width*844/940,43.9)
    view.activate(target);XCTAssertEqual(events.last?.0,"swap")
    view.cancelTouches()
  }
  func testLiveCompositionHistoryAndNavigation() {
    let board = SurfaceKeyboard.shared
    var state = KeyboardState()
    for _ in 0..<500 { let result=board.live(state,BoardKey(kind:"char",text:"a"));state=result.0;XCTAssertEqual(result.1?["text"] as? String,"a") }
    XCTAssertEqual(state.displayValue.count,64)
    state = board.live(KeyboardState(),BoardKey(kind:"char",text:"ㄱ")).0
    let composed = board.live(state,BoardKey(kind:"char",text:"ㅏ"))
    XCTAssertEqual(composed.1?["deleteBefore"] as? Int,1);XCTAssertEqual(composed.1?["text"] as? String,"가")
    state = board.live(state,BoardKey(kind:"ArrowLeft")).0
    let moved = board.live(state,BoardKey(kind:"char",text:"ㅏ"))
    XCTAssertEqual(moved.1?["deleteBefore"] as? Int,0)
    XCTAssertEqual(board.live(KeyboardState(),BoardKey(kind:"delete")).1?["key"] as? String,"Backspace")
  }
}

extension SurfaceTests {
  @MainActor func testLiveDeleteRepeatsAndCancellationStopsIt() throws {
    let v=GameSurfaceView(frame:CGRect(x:0,y:0,width:844,height:390));v.playerLanguage="en"
    XCTAssertTrue(v.show(["v":1,"id":"repeat","root":["type":"keyboard","charset":"text","input":["event":"typing"]]]))
    var count=0;v.onEvent={ _,payload in if payload["key"] as? String == "Backspace" { count += 1 } }
    let p=try XCTUnwrap(v.layout?.parts.first { $0.node.type == "keyboard" }), k=try XCTUnwrap(v.boardKeys(p).first { $0.key.kind == "delete" })
    v.beginTouch(1,at:CGPoint(x:k.rect.midX,y:k.rect.midY))
    XCTAssertEqual(count,1)
    RunLoop.current.run(until:Date().addingTimeInterval(0.58));XCTAssertGreaterThanOrEqual(count,3)
    v.cancelTouches();let stopped=count
    RunLoop.current.run(until:Date().addingTimeInterval(0.16));XCTAssertEqual(count,stopped)
  }
}
