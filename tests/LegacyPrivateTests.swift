import UIKit
import XCTest
@testable import ControllerPlus

final class LegacyPrivateTests: XCTestCase {
  static let longName = "MMMMWWWWMMMMWWWWMMMMWWWW"
  static let views: [(String, [String: Any])] = [
    ("role", ["kind":"secret-role","title":"Midnight Table","phase":"vote","role":"Vampire",
      "clue":"Ben is your ally.","text":"Choose a player.","choices":[
        ["id":"p2","label":longName],["id":"p3","label":"Ben"],["id":"p4","label":"Cy"]]]),
    ("answers", ["kind":"choices","title":"Question 3","text":"Which planet is the largest?","choices":[
        ["id":"m","label":"Mars","event":""],["id":"j","label":"Jupiter"],["id":"v","label":longName]]]),
    ("artist", ["kind":"drawing","title":"Ink Heist","phase":"play","artist":true,"prompt":"Paper plane"]),
    ("guess", ["kind":"drawing","title":"Ink Heist","phase":"play","artist":false,"text":"Guess the sketch."]),
    ("keypad", ["kind":"keypad","title":"Signal Vault","phase":"play","text":"Open the vault.",
      "fragment":["pairs":[["glyph":"STAR","digit":3],["glyph":"MOON","digit":7]]]]),
    ("sync", ["kind":"keypad","title":"Signal Vault","phase":"sync","text":"Hold the pulse together."])
  ]
  private func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0]+descendants($0) } }
  private func visible(_ view: UIView) -> [UIView] {
    guard !view.isHidden else { return [] }; return [view]+view.subviews.flatMap(visible)
  }
  @MainActor private func capture(_ name: String, _ view: UIView) {
    view.layoutIfNeeded()
    let image = UIGraphicsImageRenderer(size:view.bounds.size).image { view.layer.render(in:$0.cgContext) }
    let attachment = XCTAttachment(image:image); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
  }
  @MainActor func testLegacyViewsUseControllerHardware() throws {
    for (name, packet) in Self.views { for portrait in [true,false] {
      let controller = GameViewController(); controller.loadViewIfNeeded()
      controller.view.frame = CGRect(x:0,y:0,width:portrait ? 402 : 874,height:portrait ? 874 : 402)
      controller.render(packet); controller.view.layoutIfNeeded()
      capture("legacy-"+name+(portrait ? "-portrait" : "-landscape"),controller.view)
      let views = visible(controller.view)
      XCTAssertFalse(views.contains { $0 is UIScrollView || $0 is UITextField || $0 is UISegmentedControl },name)
      XCTAssertNotNil(descendants(controller.view).compactMap { $0 as? GameSurfaceView }.first,name)
      controller.session.close()
    } }
  }

  /// A quiz or a vote from any engine: the answer goes back as `choice`, a role's as `choose`, unless
  /// the game names its own event. Engines write every field, so an empty event is none.
  @MainActor func testAnswersAreDrawnAndSendTheirEvent() throws {
    func events(_ view: [String: Any]) throws -> [String] {
      let root = try XCTUnwrap(SurfaceModel.normalize(LegacyPrivateSurface.make(view))).root
      var all = [String](); func visit(_ n: SurfaceNode) { all += n.keys.compactMap(\.event); n.children.forEach(visit) }
      visit(root); return all
    }
    let long = "answer-the-question-of-this-round-with-your-hand"
    XCTAssertEqual(long.count, 48)
    let choices: [[String: Any]] = [["id":"a","label":"A"],["id":"b","label":"B","event":""],["id":"c","label":"C","event":long]]
    XCTAssertEqual(try events(["kind":"choices","choices":choices]), ["choice","choice",long])
    XCTAssertEqual(try events(["kind":"secret-role","choices":choices]), ["choose","choose",long])
    let controller = GameViewController(); controller.loadViewIfNeeded(); controller.view.frame = CGRect(x:0,y:0,width:874,height:402)
    controller.render(["kind":"choices","id":"q3","title":"Question 3","text":"Which planet is the largest?","choices":choices]); controller.view.layoutIfNeeded()
    let surface = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? GameSurfaceView }.first)
    XCTAssertFalse(surface.isHidden); XCTAssertEqual(surface.desc?.root.children.count, 2)
    controller.session.close()
  }
  /// The older drawing view: a phone that watches follows the game's picture, the artist's own stays.
  @MainActor func testAWatchingPhoneFollowsTheDrawing() throws {
    func stroke(_ id: Int) -> [String: Any] { ["points":[[0.1,0.1],[0.5,0.5]],"color":"#e7604e","width":4,"stroke":id] }
    let surface = GameSurfaceView(frame: CGRect(x:0,y:0,width:874,height:402))
    XCTAssertTrue(surface.show(try XCTUnwrap(LegacyPrivateSurface.make(["kind":"drawing","phase":"play","artist":false,"text":"Guess the sketch."]))))
    surface.shared(["canvas":[stroke(1)]], watching: true); XCTAssertEqual(surface.strokes.count, 1)
    surface.shared(["canvas":[stroke(1),stroke(2)]], watching: true); XCTAssertEqual(surface.strokes.count, 2)
    surface.shared(["canvas":[stroke(2)]], watching: true); XCTAssertEqual(surface.strokes.count, 1)
    surface.shared(["canvas":[stroke(1),stroke(2)]]); XCTAssertEqual(surface.strokes.count, 1, "A phone that draws keeps its own picture")
  }

  @MainActor func testEveryLegacyKeyStaysInsideTheControllerWithMaximumLengthNames() throws {
    for portrait in [CGSize(width:320,height:568),CGSize(width:375,height:667),CGSize(width:402,height:874),CGSize(width:440,height:956),CGSize(width:834,height:1210)] {
      for size in [portrait,CGSize(width:portrait.height,height:portrait.width)] { for (name, packet) in Self.views {
        let description = try XCTUnwrap(SurfaceModel.normalize(LegacyPrivateSurface.make(packet)))
        let fit = SurfaceModel.fit(width:size.width,height:size.height,side:0,bottom:34)
        let layout = SurfaceModel.layout(description,fit,top:20)
        for part in layout.parts {
          XCTAssertTrue(layout.content.insetBy(dx:-0.001,dy:-0.001).contains(part.rect),"\(name) \(size)")
          for key in SurfaceModel.keyGrid(part.node,part.rect) {
            XCTAssertTrue(part.rect.contains(key.rect),"\(name) \(key.key.id) \(size)")
            XCTAssertGreaterThan(key.rect.width,0); XCTAssertGreaterThan(key.rect.height,0)
          }
        }
        if name == "role" {
          let keys = layout.parts.flatMap { SurfaceModel.keyGrid($0.node,$0.rect) }
          XCTAssertEqual(keys.count,3); XCTAssertEqual(keys.first?.key.label,Self.longName)
          var short = packet; short["choices"] = [["id":"p2","label":"Ada"],["id":"p3","label":"Ben"],["id":"p4","label":"Cy"]]
          let shortDescription = try XCTUnwrap(SurfaceModel.normalize(LegacyPrivateSurface.make(short)))
          let shortKeys = SurfaceModel.layout(shortDescription,fit,top:20).parts.flatMap { SurfaceModel.keyGrid($0.node,$0.rect) }
          XCTAssertEqual(keys.map(\.rect),shortKeys.map(\.rect),"Names cannot move keys")
        }
      } }
    }
  }

  @MainActor func testOfflineAndGameGoneCoverSecretsReleaseHoldsAndRequireAFreshPlayableView() throws {
    for gone in [false,true] { for (name, packet) in Self.views {
      let controller = GameViewController(); controller.loadViewIfNeeded()
      defer { controller.session.close() }
      controller.view.frame = CGRect(x:0,y:0,width:402,height:874)
      let s = controller.session; s.closed = false; s.ready = true
      var events = [[String: Any]](), inputs = [[String: Any]]()
      s.captureEventSink = { events.append($0) }; s.captureInputSink = { inputs.append($0) }
      controller.render(packet); controller.view.layoutIfNeeded()
      let surface = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? GameSurfaceView }.first)
      XCTAssertFalse(surface.connectionSuspended)
      let secret = surface.layout?.parts.first { $0.node.secret }
      if let secret {
        surface.beginTouch(1,at:CGPoint(x:secret.rect.midX,y:secret.rect.midY))
        XCTAssertFalse(surface.secretCovered(secret))
      }
      if let hold = surface.layout?.parts.first(where: { $0.node.keys.contains { $0.button == 0 } }),
        let key = SurfaceModel.keyGrid(hold.node,hold.rect).first {
        surface.beginTouch(2,at:CGPoint(x:key.rect.midX,y:key.rect.midY))
        XCTAssertEqual(s.controls.buttons[0],1)
      }
      if gone { s.receiveRoomState(["room":["host":false]]) } else { s.networkPathChanged("unknown",available:false) }
      XCTAssertTrue(surface.connectionSuspended); XCTAssertTrue(s.controls.buttons.allSatisfy { $0 == 0 })
      if let secret { XCTAssertTrue(surface.secretCovered(secret)) }
      capture(name+(gone ? "-game-gone" : "-offline"),controller.view)
      let count = events.count
      for part in surface.layout?.parts ?? [] { for key in SurfaceModel.keyGrid(part.node,part.rect) {
        let at = CGPoint(x:key.rect.midX,y:key.rect.midY)
        surface.beginTouch(3,at:at); surface.endTouch(3,at:at)
      } }
      for element in surface.accessibilityElements as? [UIAccessibilityElement] ?? [] where element.accessibilityTraits.contains(.button) && element.accessibilityIdentifier != "surface.menu" { _ = element.accessibilityActivate() }
      XCTAssertEqual(events.count,count,"No private actions while suspended")
      if gone { s.receiveRoomState(["room":["host":true]]) } else { s.networkPathChanged("wifi",available:true) }
      XCTAssertTrue(surface.connectionSuspended,"Presence or a cleared notice cannot restore stale private information")
      controller.render(["kind":"surface","surface":["v":2]])
      XCTAssertTrue(surface.connectionSuspended,"An unsupported view cannot resume play")
      controller.render(packet); controller.view.layoutIfNeeded()
      XCTAssertFalse(surface.connectionSuspended,"A fresh playable view restores controls")
      if let secret { XCTAssertTrue(surface.secretCovered(secret),"A returning secret starts covered") }
      XCTAssertTrue(inputs.last?["buttons"] as? [Double] == Array(repeating:0,count:16))
    } }
  }

  @MainActor func testPortraitLCDWrapsLongNamesWithoutNarrowingLetters() throws {
    for size in [CGSize(width:320,height:568),CGSize(width:390,height:844),CGSize(width:430,height:932),CGSize(width:768,height:1024)] {
      let surface = GameSurfaceView(frame:CGRect(origin:.zero,size:size))
      XCTAssertTrue(surface.show(["v":1,"id":"portrait-name","root":["type":"lcd","title":"SIGNAL VAULT","text":"Waiting for\n"+Self.longName,"sub":"Keep this phone connected."]]))
      surface.layoutIfNeeded()
      let part = try XCTUnwrap(surface.layout?.parts.first)
      var textFit: ControllerGeometry.WrappedText?
      _ = UIGraphicsImageRenderer(size:part.rect.size).image {
        textFit = SurfacePaint.lcd($0.cgContext,part.rect,.classic,part.node,SurfacePaint.Live(menu:part.menu))
      }
      let fitted = try XCTUnwrap(textFit)
      XCTAssertGreaterThanOrEqual(fitted.scaleX,0.9,"\(size)")
      XCTAssertTrue(fitted.lines.joined().contains(Self.longName) || fitted.lines.joined().replacingOccurrences(of:" ",with:"").contains(Self.longName))
      capture("portrait-name-\(Int(size.width))",surface)
    }
  }

  @MainActor func testLegacyUpdatesPreserveTypingButNewScreensCancelOldTouches() throws {
    let packet = try XCTUnwrap(Self.views.first { $0.0 == "guess" }?.1)
    let surface = GameSurfaceView(frame:CGRect(x:0,y:0,width:874,height:402))
    XCTAssertTrue(surface.show(LegacyPrivateSurface.make(packet))); surface.layoutIfNeeded()
    let board = try XCTUnwrap(surface.layout?.parts.first { $0.node.type == "keyboard" })
    surface.activate(GameSurfaceView.Target(kind:.board,node:board.node,rect:board.rect,id:"q",board:BoardKey(kind:"char",text:"q")))
    var update = packet; update["feedback"] = "Try again."
    XCTAssertTrue(surface.show(LegacyPrivateSurface.make(update))); XCTAssertEqual(surface.text.value,"q")
    update["phase"] = "reveal"
    XCTAssertTrue(surface.show(LegacyPrivateSurface.make(update))); XCTAssertEqual(surface.text.value,"")
  }

  @MainActor func testOfflinePathSuspendsAnOpenSocketEvenWhenItsKindHasNotChanged() throws {
    let controller = GameViewController(); controller.loadViewIfNeeded()
    defer { controller.session.close() }
    controller.view.frame = CGRect(x:0,y:0,width:402,height:874)
    let s = controller.session; s.closed = false; s.ready = true
    let packet = try XCTUnwrap(Self.views.first { $0.0 == "sync" }?.1)
    controller.render(packet); controller.view.layoutIfNeeded()
    let surface = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? GameSurfaceView }.first)
    XCTAssertFalse(surface.connectionSuspended)
    s.networkPathChanged("unknown",available:false)
    XCTAssertTrue(s.ready,"This reproduces an offline path before the socket notices")
    XCTAssertEqual(s.issue?.code,"N1"); XCTAssertTrue(surface.connectionSuspended)
    s.showIssue(nil); controller.render(packet)
    XCTAssertTrue(surface.connectionSuspended,"A fresh view on an offline socket cannot authorize play")
    s.receiveRoomState(["room":["host":true]])
    XCTAssertTrue(surface.connectionSuspended)
    s.networkPathChanged("wifi",available:true)
    XCTAssertTrue(surface.connectionSuspended)
    controller.render(packet)
    XCTAssertFalse(surface.connectionSuspended)
  }
}
