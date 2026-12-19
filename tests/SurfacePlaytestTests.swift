import UIKit
import XCTest
@testable import ControllerPlus

final class SurfacePlaytestTests: XCTestCase {
  private let sizes = [CGSize(width:390,height:844),CGSize(width:844,height:390),
    CGSize(width:320,height:568),CGSize(width:932,height:430)]
  private func demos() throws -> [String: [String: Any]] {
    let url = try XCTUnwrap(Bundle.main.url(forResource:"surface-demos",withExtension:"json"))
    return try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:[String:Any]])
  }
  func testEveryGameSurfaceUsesTheSameLandscapeGeometryWhenPortraitLocked() throws {
    for (name,demo) in try demos() {
      let desc = try XCTUnwrap(SurfaceModel.normalize((demo["view"] as? [String:Any])?["surface"]))
      for size in sizes {
        let fit = SurfaceModel.fit(width:size.width,height:size.height,side:0,bottom:0)
        let landscape = SurfaceModel.fit(width:max(size.width,size.height),height:min(size.width,size.height),side:0,bottom:0)
        XCTAssertGreaterThan(fit.size.width,fit.size.height,"\(name) \(size)")
        XCTAssertEqual(SurfaceModel.layout(desc,fit).parts.map(\.rect),SurfaceModel.layout(desc,landscape).parts.map(\.rect),name)
      }
    }
  }
  func testGameKeysAreAtLeast44PointsAndPrimaryChoicesAreFullSize() throws {
    var packets = try demos().map { ($0.key,($0.value["view"] as? [String:Any])?["surface"]) }
    packets += LegacyPrivateTests.views.map { ("legacy-"+$0.0,LegacyPrivateSurface.make($0.1) as Any?) }
    for (name,raw) in packets {
      let desc = try XCTUnwrap(SurfaceModel.normalize(raw))
      for size in sizes {
        let fit = SurfaceModel.fit(width:size.width,height:size.height,side:0,bottom:0)
        let layout = SurfaceModel.layout(desc,fit)
        for part in layout.parts where part.node.type == "keys" {
          for key in SurfaceModel.keyGrid(part.node,part.rect) {
            XCTAssertGreaterThanOrEqual(min(key.rect.width,key.rect.height)*fit.scale,44-0.01,"\(name) \(size) \(key.key.id)")
            XCTAssertTrue(layout.content.insetBy(dx:-0.01,dy:-0.01).contains(key.rect))
            if key.key.id == "commit" { XCTAssertGreaterThanOrEqual(key.rect.height*fit.scale,64-0.01,"The primary action must be a real key") }
          }
        }
        if ["artist","legacy-artist"].contains(name), let canvas = layout.parts.first(where:{ $0.node.type == "canvas" }) {
          XCTAssertGreaterThanOrEqual(canvas.rect.width*fit.scale,220)
          XCTAssertGreaterThanOrEqual(canvas.rect.height*fit.scale,146)
        }
      }
    }
  }
  @MainActor func testPortraitPaperAndAccessibilityRotateTogether() throws {
    let raw = try XCTUnwrap((demos()["artist"]?["view"] as? [String:Any])?["surface"])
    let surface = GameSurfaceView(frame:CGRect(x:0,y:0,width:390,height:844))
    XCTAssertTrue(surface.show(raw)); surface.layoutIfNeeded()
    let paper = try XCTUnwrap((surface.accessibilityElements as? [UIAccessibilityElement])?.first { $0.accessibilityIdentifier == "surface.paper" })
    let rect = paper.accessibilityFrameInContainerSpace
    XCTAssertEqual(rect.height/rect.width,1.5,accuracy:0.001,"Landscape paper must turn with the controller")
    XCTAssertTrue(surface.bounds.contains(rect))
  }
  @MainActor func testEveryKeyboardKeeps44PointKeysAtThePlaytestSizes() throws {
    for (name,demo) in try demos() {
      let raw = (demo["view"] as? [String:Any])?["surface"]
      for size in sizes {
        let surface = GameSurfaceView(frame:CGRect(origin:.zero,size:size)); surface.playerLanguage = "en"
        XCTAssertTrue(surface.show(raw)); surface.layoutIfNeeded()
        let fit = SurfaceModel.fit(width:size.width,height:size.height,side:0,bottom:0)
        for part in surface.layout?.parts ?? [] where part.node.type == "keyboard" {
          for key in surface.boardKeys(part) where key.key.kind != "gap" {
            XCTAssertGreaterThanOrEqual(min(key.rect.width,key.rect.height)*fit.scale,44-0.01,"\(name) \(size) \(key.key.id)")
          }
        }
      }
    }
  }
  @MainActor func testAccentSlideTapPlainReleaseAndSwitchCleanup() throws {
    let view=GameSurfaceView(frame:CGRect(x:0,y:0,width:844,height:390))
    var events: [(String,[String:Any])] = [];view.onEvent = { events.append(($0,$1)) }
    let quick: [String:Any] = ["id":"swap","label":"Use trackpad","icon":"trackpad","event":"swap"]
    let input: [String:Any] = ["v":1,"id":"keyboard","root":["type":"column","children":[["type":"lcd","entry":true,"quick":quick],["type":"keyboard","charset":"text","language":"fr","input":["event":"typing"]]]]]
    XCTAssertTrue(view.show(input));view.layoutIfNeeded()
    let part=try XCTUnwrap(view.layout?.parts.first { $0.node.type == "keyboard" })
    let key=try XCTUnwrap(view.boardKeys(part).first { $0.key.text == "e" })
    let origin=CGPoint(x:key.rect.midX,y:key.rect.midY), source=try XCTUnwrap(view.target(origin))
    view.beginTouch(1,at:origin);view.openAlternates(source,pointer:1)
    let alternate=try XCTUnwrap((view.accessibilityElements as? [UIAccessibilityElement])?.first { $0.accessibilityLabel == "é" })
    XCTAssertTrue(alternate.accessibilityActivate())
    view.endTouch(1,at:origin)
    XCTAssertEqual(events.count,1);XCTAssertEqual(events.first?.1["text"] as? String,"é")
    events=[];view.beginTouch(2,at:origin);view.openAlternates(source,pointer:2);view.endTouch(2,at:origin)
    XCTAssertEqual(events.first?.1["text"] as? String,"e")
    let pad: [String:Any] = ["v":1,"id":"trackpad","root":["type":"column","children":[["type":"lcd","quick":quick],["type":"trackpad","touchEvent":"touch"]]]]
    XCTAssertTrue(view.show(pad));view.layoutIfNeeded();events=[]
    let rect=try XCTUnwrap(view.layout?.parts.first { $0.node.type == "trackpad" }?.rect)
    view.beginTouch(3,at:CGPoint(x:rect.midX,y:rect.midY))
    let swap=try XCTUnwrap((view.accessibilityElements as? [UIAccessibilityElement])?.first { $0.accessibilityIdentifier == "surface.quick.swap" })
    XCTAssertTrue(swap.accessibilityActivate());view.endTouch(3,at:CGPoint(x:rect.midX,y:rect.midY))
    let names=events.map { $0.0 };XCTAssertEqual(names,["touch","touch","swap"])
    XCTAssertEqual(events[1].1["cancelled"] as? Bool,true)
  }
  // Second review (10 November): the chooser lay over the quick key, so its ordinary tap chose an
  // accent; and an accent chosen through the spoken "Alternates for e" control typed nothing.
  @MainActor func testAccentChooserNeverCoversTheRoundKeysWhichKeepWorkingWhileItIsOpen() throws {
    let quick: [String:Any] = ["id":"swap","label":"Use trackpad","icon":"trackpad","event":"swap"]
    let board: [String:Any] = ["type":"keyboard","charset":"text","language":"fr","input":["event":"typing"]]
    let tray: [String:Any] = ["type":"keys","shape":"tile","columns":4,"weight":2,"keys":["backspace","tab","esc","enter","left","down","up","right"].map { ["id":$0,"label":$0,"event":"typing","payload":["key":$0]] as [String:Any] }]
    // The computer keyboard as the desktop lays it out (the round keys mid-screen, beside a tray of
    // utility keys), and an LCD strip with the round keys at its end.
    let surfaces: [String:[String:Any]] = [
      "computer":["type":"column","children":[["type":"row","size":128,"children":[["type":"lcd","entry":true,"title":"Keyboard","sub":"Typing on your computer","weight":3,"quick":quick],tray]],board]],
      "strip":["type":"column","children":[["type":"lcd","entry":true,"quick":quick],board]]]
    var covered: [String] = [], outside: [String] = [], unswitched: [String] = [], checked = 0
    for (name,root) in surfaces { for size in sizes {
      let view=GameSurfaceView(frame:CGRect(origin:.zero,size:size))
      var events: [(String,[String:Any])] = [];view.onEvent = { events.append(($0,$1)) }
      XCTAssertTrue(view.show(["v":1,"id":name,"root":root]));view.layoutIfNeeded()
      func frames(_ prefix: String) -> [CGRect] { (view.accessibilityElements as? [UIAccessibilityElement] ?? []).filter { $0.accessibilityIdentifier?.hasPrefix(prefix) == true }.map(\.accessibilityFrameInContainerSpace) }
      let round=frames("surface.menu")+frames("surface.quick.")
      XCTAssertEqual(round.count,2,"MENU and the quick key")
      // Their spoken frames are their touch targets.
      let scale=SurfaceModel.fit(width:size.width,height:size.height,side:0,bottom:0).scale
      for key in round {
        let centre=view.design(CGPoint(x:key.midX,y:key.midY)), target=try XCTUnwrap(view.target(centre))
        XCTAssertTrue(target.kind == .menu || target.kind == .quick)
        XCTAssertEqual(target.rect.midX,centre.x,accuracy:0.01);XCTAssertEqual(target.rect.midY,centre.y,accuracy:0.01)
        XCTAssertEqual(target.rect.width*scale,key.width,accuracy:0.01);XCTAssertEqual(target.rect.height*scale,key.height,accuracy:0.01)
      }
      let part=try XCTUnwrap(view.layout?.parts.first { $0.node.type == "keyboard" })
      let letters=view.boardKeys(part).filter { !$0.key.alt.isEmpty }
      XCTAssertTrue(letters.contains { $0.key.text == "e" } && letters.contains { $0.key.text == "o" },"French letters with accents")
      for letter in letters {
        let place="\(letter.key.text) on \(name) at \(Int(size.width))x\(Int(size.height))"
        let origin=CGPoint(x:letter.rect.midX,y:letter.rect.midY), source=try XCTUnwrap(view.target(origin))
        // What the hold timer does after 450 ms on the key.
        events=[];view.beginTouch(1,at:origin);view.openAlternates(source,pointer:1)
        let choices=frames("surface.alternate.")
        XCTAssertFalse(choices.isEmpty,place);checked += 1
        if choices.contains(where: { !view.bounds.contains($0) }) { outside.append(place) }
        if choices.contains(where: { choice in round.contains { choice.intersects($0) } }) { covered.append(place) }
        // A second finger on the quick key switches; it does not pick an accent.
        let centre=view.design(CGPoint(x:round[1].midX,y:round[1].midY))
        view.beginTouch(2,at:centre);view.endTouch(2,at:centre);view.endTouch(1,at:origin)
        if events.map({ $0.0 }) != ["swap"] { unswitched.append(place+" sent "+events.map { $0.0+" "+($0.1["text"] as? String ?? "") }.joined(separator:", ")) }
      }
    } }
    XCTAssertGreaterThan(checked,60)
    XCTAssertEqual(outside,[],"accent keys outside the screen")
    XCTAssertEqual(covered,[],"an accent key lies on a round key")
    XCTAssertEqual(unswitched,[],"the quick key must switch and type nothing")
  }
  @MainActor func testLandscapeHoldEThenQuickSwitchTypesNoAccent() async throws {
    let view=GameSurfaceView(frame:CGRect(x:0,y:0,width:844,height:390))
    defer { view.stop() }
    let quick: [String:Any] = ["id":"swap","label":"Use trackpad","icon":"trackpad","event":"swap"]
    let surface: [String:Any] = ["v":1,"id":"keyboard","root":["type":"column","children":[["type":"row","size":128,"children":[["type":"lcd","entry":true,"title":"Keyboard","weight":3,"quick":quick],["type":"keys","columns":4,"weight":2,"keys":["tab","esc","enter","left"].map { ["id":$0,"label":$0,"event":"utility"] }]]],["type":"keyboard","charset":"text","language":"fr","input":["event":"typing"]]]]]
    var events=[String]()
    view.onEvent={ event,_ in events.append(event) }
    for skin in ["classic","indigo"] {
      view.theme=PadTheme.named(skin)
      XCTAssertTrue(view.show(surface));view.layoutIfNeeded();events=[]
      let part=try XCTUnwrap(view.layout?.parts.first { $0.node.type == "keyboard" })
      let key=try XCTUnwrap(view.boardKeys(part).first { $0.key.text == "e" })
      let origin=CGPoint(x:key.rect.midX,y:key.rect.midY)
      view.beginTouch(1,at:origin)
      // Let the production hold timer open the chooser on the simulator.
      try await Task.sleep(for:.milliseconds(550))
      let elements=view.accessibilityElements as? [UIAccessibilityElement] ?? []
      XCTAssertTrue(elements.contains { $0.accessibilityIdentifier == "surface.alternate.é" })
      view.layer.displayIfNeeded()
      let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=true
      let image=UIGraphicsImageRenderer(size:view.bounds.size,format:format).image { view.layer.render(in:$0.cgContext) }
      let shot=XCTAttachment(image:image);shot.name="landscape-e-chooser-"+skin;shot.lifetime = .keepAlways;add(shot)
      let quickFrame=try XCTUnwrap(elements.first { $0.accessibilityIdentifier == "surface.quick.swap" }).accessibilityFrameInContainerSpace
      let point=view.design(CGPoint(x:quickFrame.midX,y:quickFrame.midY))
      view.beginTouch(2,at:point);view.endTouch(2,at:point);view.endTouch(1,at:origin)
      XCTAssertEqual(events,["swap"],"The quick key switches without typing an accent")
    }
  }
  @MainActor func testAnAccentChosenThroughTheSpokenAlternatesControlTypesThatLetterOnce() throws {
    let view=GameSurfaceView(frame:CGRect(x:0,y:0,width:844,height:390))
    var events: [(String,[String:Any])] = [];view.onEvent = { events.append(($0,$1)) }
    func spoken(_ id: String) -> UIAccessibilityElement? { (view.accessibilityElements as? [UIAccessibilityElement])?.first { $0.accessibilityIdentifier == id } }
    func choose(_ letter: String) throws {
      XCTAssertTrue(try XCTUnwrap(spoken("surface.alternates.char:e"),"Alternates for e").accessibilityActivate())
      XCTAssertTrue(try XCTUnwrap(spoken("surface.alternate."+letter),letter).accessibilityActivate())
      XCTAssertFalse((view.accessibilityElements as? [UIAccessibilityElement] ?? []).contains { $0.accessibilityIdentifier?.hasPrefix("surface.alternate.") == true },"the chooser closed")
    }
    XCTAssertTrue(view.show(["v":1,"id":"spoken","root":["type":"column","children":[["type":"lcd","entry":true],["type":"keyboard","charset":"text","language":"fr","input":["event":"typing"]]]]]));view.layoutIfNeeded()
    // And again, to be sure the first choice left nothing behind.
    for letter in ["é","è"] {
      events=[];try choose(letter)
      XCTAssertEqual(events.count,1,"Choosing a spoken alternate must type it once")
      XCTAssertEqual(events.first?.0,"typing");XCTAssertEqual(events.first?.1["text"] as? String,letter);XCTAssertEqual(events.first?.1["deleteBefore"] as? Int,0)
    }
    // A keyboard that fills the LCD itself (a name or a code) takes the spoken choice too.
    XCTAssertTrue(view.show(["v":1,"id":"entry","root":["type":"column","children":[["type":"lcd","entry":true],["type":"keyboard","charset":"text","language":"fr"]]]]));view.layoutIfNeeded()
    events=[];try choose("é")
    XCTAssertEqual(view.text.value,"é");XCTAssertEqual(events.count,0)
  }
  @MainActor func testExportPlaytestScreensAndGeometry() throws {
    guard let path = ProcessInfo.processInfo.environment["IOS_PLAYTEST_CAPTURE_DIR"] else { throw XCTSkip("Capture directory not requested") }
    let directory = URL(fileURLWithPath:path,isDirectory:true)
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    func paint(_ view: UIView, name: String) throws {
      func layout(_ v: UIView) { v.setNeedsLayout(); v.layoutIfNeeded(); v.setNeedsDisplay(); v.layer.displayIfNeeded(); v.subviews.forEach(layout) }
      layout(view)
      let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
      let image = UIGraphicsImageRenderer(size:view.bounds.size,format:format).image { view.layer.render(in:$0.cgContext) }
      try image.pngData()?.write(to:directory.appendingPathComponent(name+".png"))
    }
    var manifest: [[String:Any]] = []
    func rect(_ r: CGRect) -> [String:CGFloat] { ["x":r.minX,"y":r.minY,"width":r.width,"height":r.height] }
    let demos = try demos()
    for size in sizes {
      let dimensions = "\(Int(size.width))x\(Int(size.height))"
      for name in ["artist","guess","vampire","vault","vault-sync","quiz"] {
        let surface = GameSurfaceView(frame:CGRect(origin:.zero,size:size)); surface.playerLanguage = "en"; surface.captureTime = 1.15
        XCTAssertTrue(surface.show((demos[name]?["view"] as? [String:Any])?["surface"]))
        let filename = dimensions+"-"+name
        try paint(surface,name:filename)
        let fit = SurfaceModel.fit(width:size.width,height:size.height,side:0,bottom:0)
        manifest.append(["file":filename+".png","parts":(surface.layout?.parts ?? []).map { part in
          ["type":part.node.type,"rect":rect(part.rect),"keys":SurfaceModel.keyGrid(part.node,part.rect).map { ["id":$0.key.id,"rect":rect($0.rect),"points":min($0.rect.width,$0.rect.height)*fit.scale] }] as [String:Any]
        }])
      }
      for (name,packet) in LegacyPrivateTests.views {
        let surface = GameSurfaceView(frame:CGRect(origin:.zero,size:size)); surface.playerLanguage = "en"
        XCTAssertTrue(surface.show(LegacyPrivateSurface.make(packet)))
        try paint(surface,name:dimensions+"-legacy-"+name)
      }
    }
    try JSONSerialization.data(withJSONObject:manifest,options:[.prettyPrinted,.sortedKeys]).write(to:directory.appendingPathComponent("surfaces.json"))
  }
}
