import UIKit
import XCTest
@testable import ControllerPlus

/// Render the production painter. Only the body effect pass is hidden in the reference;
/// button lighting, LCD backlight, held state, palette and animation phase stay unchanged.
final class LooksTests: XCTestCase {
  @MainActor private func layers(_ layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(layers) }
  /// Also works with the original painter for the before/failing-regression run.
  @MainActor private func effectLayers(_ view: UIView) -> [CALayer] {
    var mirror: Mirror? = Mirror(reflecting:view), found = [String:CALayer]()
    while let m = mirror {
      for child in m.children { if let name = child.label, let layer = child.value as? CALayer { found[name] = layer } }
      mirror = m.superclassMirror
    }
    if let group = found["bodyEffectLayer"] { return [group] }
    return ["bodyFX","shellFX","fx","rimFX"].compactMap { found[$0] }
  }
  @MainActor private func image(_ view: UIView) -> UIImage {
    view.layoutIfNeeded()
    for l in layers(view.layer) { l.contentsScale = 1; l.displayIfNeeded() }
    let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
    return UIGraphicsImageRenderer(size: view.bounds.size, format: f).image { c in
      UIColor.black.setFill(); c.fill(view.bounds); view.layer.render(in: c.cgContext)
    }
  }
  /// Put real animation properties at a reproducible frame. CALayer.render uses model values.
  @MainActor private func phase(_ root: CALayer, _ fraction: Double) {
    for l in layers(root) {
      for key in l.animationKeys() ?? [] {
        if let a = l.animation(forKey: key) as? CABasicAnimation {
          if a.keyPath == "locations", let from = a.fromValue as? [Double], let to = a.toValue as? [Double] {
            l.setValue(zip(from,to).map { $0 + ($1-$0)*fraction }, forKey: "locations")
          } else if a.keyPath == "position", let to = a.toValue as? NSValue {
            let p = l.position, q = to.cgPointValue
            l.position = CGPoint(x:p.x+(q.x-p.x)*fraction,y:p.y+(q.y-p.y)*fraction)
          }
        }
      }
    }
  }
  private func rgba(_ image: UIImage) -> [UInt8] {
    let cg = image.cgImage!, w = cg.width, h = cg.height
    var bytes = [UInt8](repeating:0,count:w*h*4)
    bytes.withUnsafeMutableBytes { b in
      let c = CGContext(data:b.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
      c.draw(cg,in:CGRect(x:0,y:0,width:w,height:h))
    }
    return bytes
  }
  @MainActor private func samples(_ pad: ControllerPad) -> [(String, CGPoint)] {
    let l = pad.layout, k = pad.drawnRect.width/l.size.width
    var points: [(String,CGPoint)] = [("LCD",CGPoint(x:l.lcd.midX,y:l.lcd.midY)),("bezel",CGPoint(x:l.lcd.minX+6,y:l.lcd.midY)),("dish",l.face),("menu",l.menu)]
    if l.leftStick == nil || l.kind == .complete {
      points += [("D-pad",l.dpad),("D-pad well",CGPoint(x:l.dpad.x+l.dpadRecess*0.85,y:l.dpad.y))]
    }
    for (i,p) in l.facePositions.enumerated() { if let p { points.append(("face \(i)",CGPoint(x:p.x-l.faceButtonRadius*0.28,y:p.y-l.faceButtonRadius*0.2))) } }
    for (i,p) in [l.leftStick,l.rightStick].enumerated() { if let p {
      points += [("stick \(i)",p),("stick well \(i)",CGPoint(x:p.x+l.stickWell*0.88,y:p.y))]
    } }
    if l.kind != .compact || l.compact?.start == true { points.append(("start",l.start)) }
    if l.kind != .compact { points.append(("select",l.select)) }
    if ![.console,.compact].contains(l.kind) {
      for left in [true,false] {
        points.append(("shoulder \(left)",l.shoulderLabel(left:left,trigger:false)))
        if l.triggers { points.append(("trigger \(left)",l.shoulderLabel(left:left,trigger:true))) }
      }
    }
    return points.map { ($0.0,CGPoint(x:$0.1.x*k,y:$0.1.y*k)) }
  }
  private func changed(_ on: UIImage, _ off: UIImage, _ samples: [(String,CGPoint)]) -> [String] {
    let a = rgba(on), b = rgba(off), w = on.cgImage!.width, h = on.cgImage!.height
    return samples.compactMap { name,p in
      let x = Int(p.x), y = Int(p.y)
      guard x > 1, y > 1, x < w-2, y < h-2 else { return nil }
      for dy in -1...1 { for dx in -1...1 {
        let at = ((y+dy)*w+x+dx)*4
        if (0..<3).contains(where: { a[at+$0] != b[at+$0] }) { return name }
      } }
      return nil
    }
  }
  @MainActor private func pad(_ layout: String, finish: String) -> ControllerPad {
    let p = ControllerPad(frame:CGRect(x:0,y:0,width:1000,height:450)); p.skinName = finish
    p.completeControls = layout.hasPrefix("full")
    if layout == "full-top" { PadLayout.Triggers.saved = .stacked }
    else if layout == "full-off" { PadLayout.Triggers.saved = .off }
    else { PadLayout.Triggers.saved = .inner }
    p.refreshLayout(); p.twoButtons = layout == "two-buttons"; p.analog = layout == "stick"
    p.console = layout == "console"
    if layout.hasPrefix("compact") {
      let parts = layout.split(separator:"-"); let count = Int(parts[2])!
      p.compact = CompactPad(move:String(parts[1]),labels:Dictionary(uniqueKeysWithValues:Array(CompactPad.faceIDs.prefix(count)).map { ($0,"GO") }),start:true)
    }
    p.layoutIfNeeded(); return p
  }
  @MainActor func testEveryFinishHasOneShelfAndFreeColoursStayFree() {
    XCTAssertEqual(PadTheme.shelves.map(\.name),["Free","Camo","Metal","Mixes","Throwback","Pop","Pastel","Materials","See-through","Alive"])
    XCTAssertEqual(PadTheme.all.count,69); XCTAssertEqual(Set(PadTheme.all.map(\.id)).count,69)
    // The v2 looks (20 Dec 2026): eight camos with the old Camo, the polished metals, the mixes.
    XCTAssertEqual(PadTheme.shelves[1].finishes.map(\.id),["camo","blue-camo","desert-camo","snow-camo","urban-camo","pixel-camo","pixel-blue","night-camo","pink-camo"])
    XCTAssertEqual(PadTheme.shelves[2].finishes.map(\.id),["gold","chrome","solid-gold","rose-gold","black-gold","gunmetal"])
    XCTAssertEqual(PadTheme.shelves[3].finishes.map(\.id),["cube-camo","gold-camo","pixel-cube","royal","pop-camo"])
    XCTAssertEqual(Array(PadTheme.shelves[5].finishes.suffix(4)).map(\.id),["teal-pop","plum-mustard","forest","coral"])
    XCTAssertEqual(PadTheme.all.filter { $0.texture == .metal }.map(\.id),["gold","chrome","solid-gold","rose-gold","black-gold","gunmetal"])
    XCTAssertEqual(PadTheme.all.filter { $0.keyMetal != nil }.map(\.id),["solid-gold","black-gold","gold-camo","royal"])
    XCTAssertEqual(PadTheme.named("black-gold").name,"Black & Gold"); XCTAssertEqual(PadTheme.named("plum-mustard").name,"Plum")
    XCTAssertEqual(PadTheme.named("pixel-blue").texture,.digital); XCTAssertEqual(PadTheme.named("blue-camo").pattern?.count,4)
    XCTAssertEqual(PadTheme.all.filter { !$0.pro }.map(\.id),["classic","brick","graphite","snow","sand","slate","olive"])
    for shelf in PadTheme.shelves { XCTAssertTrue(shelf.finishes.allSatisfy { $0.pro == shelf.pro }) }
    var picked = "classic", returned = false
    let menu = PadTheme.finishMenu(selected:{picked},choose:{picked=$0},back:{returned=true})
    XCTAssertEqual(menu.navigationHint,"▲︎▼︎ MOVE   ◀︎▶︎ SHELF   ✓ CHOOSE   ↩ BACK"); XCTAssertEqual(menu.rows.count,69); XCTAssertEqual(menu.rows[7].section,"Camo · PRO")
    XCTAssertTrue(menu.rows.allSatisfy { !$0.adjustable && $0.help?.isEmpty == false })
    menu.rows[6].action(1); XCTAssertEqual(picked,"olive"); menu.back?(); XCTAssertTrue(returned)
    let labels = GameViewController().controllerSettings().first { $0.id == "labels" }!
    XCTAssertEqual(labels.title,"Button letters")
    XCTAssertEqual(labels.options.map { $0[0] },["auto","standard","classic","playstation"])
    XCTAssertEqual(labels.options[1][1],"A at the bottom (Xbox style)")
  }
  @MainActor func testBodyEffectsPreserveEveryPadControl() throws {
    let saved = PadLayout.Triggers.saved; defer { PadLayout.Triggers.saved = saved }
    let layouts = ["classic","two-buttons","stick","full-inner","full-top","full-off","console"] + ["dpad","stick"].flatMap { move in (1...4).map { "compact-\(move)-\($0)" } }
    var frames = 0, points = 0, seen = Set<String>()
    // Every layout, idle and held, in two effect finishes; every effect finish on a layout
    // (FULL_MATRIX=1 paints every finish on every layout).
    let effects = PadTheme.all.filter { $0.fx != .none }
    for ((layout, held), finish) in TestMatrix.pairs(layouts.flatMap { l in [false,true].map { (l,$0) } }, effects, each: 2) {
      seen.insert(finish.id)
      try autoreleasepool {
        let p = pad(layout,finish:finish.id)
        p.pixelFX = held ? .pixels : .off
        if held { p.showPressed([0,1,4,6,8,9,12]) }
        for time in [0.3,0.6] {
          effectLayers(p).forEach { phase($0,time) }
          effectLayers(p).forEach { $0.isHidden = false }; let on = image(p)
          effectLayers(p).forEach { $0.isHidden = true }; let off = image(p)
          let probes = samples(p); points += probes.count*9; frames += 1
          let differences = changed(on,off,probes)
          XCTAssertTrue(differences.isEmpty,"\(finish.id)/\(layout)/held=\(held)/\(time): \(differences)")
          if !differences.isEmpty { throw NSError(domain:"Control pixels changed",code:1) }
        }
      }
    }
    XCTAssertEqual(seen, Set(effects.map(\.id)), "every effect finish")
    print("LOOKS pad: \(frames) image pairs, \(points) control pixel samples")
  }
  @MainActor func testWheelFlightAndRemoteControlsKeepTheirColours() throws {
    var frames = 0, probes = 0, seen = Set<String>()
    // Every surface, idle and held, in five effect finishes; every effect finish on one of them
    // (FULL_MATRIX=1 paints every finish on every surface).
    let effects = PadTheme.all.filter { $0.fx != .none }
    for ((mode, held), finish) in TestMatrix.pairs(["wheel","flight","remote-right","remote-left"].flatMap { m in [false,true].map { (m,$0) } }, effects, each: 5) {
      seen.insert(finish.id)
      try autoreleasepool {
        let view: UIView
        if mode == "wheel" {
          let p = WheelView(frame:CGRect(x:0,y:0,width:1000,height:460)); p.theme = finish; p.layoutIfNeeded()
          p.demoPress(0,held); p.demoPress(4,held); view = p
        } else if mode == "flight" {
          let p = FlightView(frame:CGRect(x:0,y:0,width:1000,height:460)); p.theme = finish; p.layoutIfNeeded(); p.demoFire(held); view = p
        } else {
          let p = RemoteView(frame:CGRect(x:0,y:0,width:450,height:900)); p.theme = finish; p.effects = true
          p.configure(view:["hand":mode == "remote-left" ? "left" : "right","stick":true]); p.layoutIfNeeded()
          if held { _ = p.subviews.compactMap { $0 as? RemoteKey }.first?.accessibilityActivate() }; view = p
        }
        var points = [(String,CGPoint)]()
        if let p = view as? DrawnSurface {
          for element in (p.accessibilityElements ?? []).compactMap({ $0 as? UIAccessibilityElement }) {
            let r = element.accessibilityFrameInContainerSpace
            points.append((element.accessibilityIdentifier ?? "control",CGPoint(x:r.midX,y:r.midY)))
          }
          points.append(("LCD",p.screen.center))
        } else if let p = view as? RemoteView {
          for part in p.subviews where part is UIControl || part is LCDScreen || part is RemoteMotionGlass {
            points.append((part.accessibilityIdentifier ?? "remote control",part.center))
          }
        }
        XCTAssertGreaterThan(points.count,5)
        for t in [0.3,0.6] {
          effectLayers(view).forEach { phase($0,t); $0.isHidden = false }; let on = image(view)
          effectLayers(view).forEach { $0.isHidden = true }; let off = image(view)
          let differences = changed(on,off,points); frames += 1; probes += points.count*9
          XCTAssertTrue(differences.isEmpty,"\(finish.id)/\(mode)/held=\(held): \(differences)")
          if !differences.isEmpty { throw NSError(domain:"Surface control pixels changed",code:2) }
        }
      }
    }
    XCTAssertEqual(seen, Set(effects.map(\.id)), "every effect finish")
    print("LOOKS surfaces: \(frames) image pairs, \(probes) control pixel samples")
  }
  @MainActor func testChangingOnlyMixEffectNeverChangesControls() throws {
    var pairs=0,seen=Set<String>()
    // Every effect on every surface, the three bodies taking turns (FULL_MATRIX=1: every effect
    // on every body too).
    let bodies=["snow","crystal","carbon"],effects=Array(ControllerLook.effectIDs.dropFirst())
    for (m,mode) in ["pad","wheel","flight","remote-right","remote-left"].enumerated() { for (b,body) in bodies.enumerated() {
      let mine=effects.enumerated().filter { e,_ in TestMatrix.full || (m+e)%bodies.count==b }.map(\.element)
      if mine.isEmpty { continue }
      func view(_ effect:String)->(UIView,[(String,CGPoint)]) {
        let look=ControllerLook(body:body,buttons:"snow",screen:"paper",effect:effect)
        if mode=="pad" {let p=pad("full-inner",finish:"classic");p.look=look;p.layoutIfNeeded();p.showPressed([0,4,12]);return(p,samples(p))}
        if mode=="wheel" || mode=="flight" {
          let v:DrawnSurface=mode=="wheel" ? WheelView(frame:CGRect(x:0,y:0,width:1000,height:460)) : FlightView(frame:CGRect(x:0,y:0,width:1000,height:460))
          v.theme=look.theme;v.layoutIfNeeded()
          let points=(v.accessibilityElements ?? []).compactMap{$0 as? UIAccessibilityElement}.map {e in (e.accessibilityIdentifier ?? "key",CGPoint(x:e.accessibilityFrameInContainerSpace.midX,y:e.accessibilityFrameInContainerSpace.midY))}
          return(v,points+[("LCD",v.screen.center)])
        }
        let r=RemoteView(frame:CGRect(x:0,y:0,width:450,height:900));r.testSafeAreaInsets = .zero;r.theme=look.theme;r.configure(view:["hand":mode=="remote-left" ? "left" : "right","stick":true]);r.layoutIfNeeded()
        return(r,r.subviews.filter{$0 is UIControl || $0 is LCDScreen || $0 is RemoteMotionGlass}.map{($0.accessibilityIdentifier ?? "remote",$0.center)})
      }
      let (plain,points)=view("none"),reference=image(plain)
      for effect in mine {
        let (v,_)=view(effect);effectLayers(v).forEach{phase($0,0.6)}
        let differences=changed(image(v),reference,points)
        XCTAssertTrue(differences.isEmpty,"\(body)/\(mode)/\(effect): \(differences)");pairs+=1;seen.insert(mode+"/"+effect)
      }
    }}
    XCTAssertEqual(seen.count,5*effects.count,"every effect on every surface")
    print("MIX_EFFECTS \(pairs) selected-effect image pairs; controls retain their own paint")
  }
  @MainActor func testEverySettingHasPlainHelpAndKeepsItsStoredID() {
    let saved = ControllerMode.saved; defer { ControllerMode.saved = saved }
    for mode in ControllerMode.allCases {
      ControllerMode.saved = mode
      for row in GameViewController().controllerSettings(proAvailable:true) {
        XCTAssertFalse(row.help.isEmpty,row.id); XCTAssertLessThanOrEqual(row.help.utf16.count,160,row.id)
        XCTAssertNil(row.help.range(of:"\\b(preset|surface|seat|wire|HID)\\b",options:[.regularExpression,.caseInsensitive]),row.id)
        XCTAssertNotNil(row.report,row.id)
      }
    }
  }
  @MainActor func testEveryPixelStyleStaysBelowTheControls() throws {
    for style in PixelFX.allCases where style != .off {
      for finish in ["classic","crystal"] { for layout in ["classic","full-inner","console","compact-stick-4"] {
        let p = pad(layout,finish:finish); p.pixelFX = style; p.showPressed([0,1,4,6,8,9,12])
        // The emitted pixels are real layers; move them along their real animation paths.
        for host in effectLayers(p) { for layer in layers(host) {
          if let group = layer.animation(forKey:"burst") as? CAAnimationGroup,
             let motion = group.animations?.first as? CAKeyframeAnimation,
             let positions = motion.values as? [NSValue], positions.count > 3 { layer.position = positions[3].cgPointValue }
        } }
        let on = image(p); effectLayers(p).forEach { $0.isHidden = true }; let off = image(p)
        XCTAssertTrue(changed(on,off,samples(p)).isEmpty,"\(style)/\(finish)/\(layout)")
      } }
    }
  }
  @MainActor func testCaptureLooksEvidence() throws {
    try TestPictures.required()
    let dir = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent(ProcessInfo.processInfo.environment["LOOKS_BASELINE"] == "1" ? "LooksBefore" : "LooksEvidence")
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    for finish in ["lava","galaxy","afterglow","sand","slate","olive"] {
      let p = pad("full-inner",finish:finish); if ["lava","galaxy","afterglow"].contains(finish) { p.showPressed([0,4,12]) }; effectLayers(p).forEach { phase($0,0.5) }
      try image(p).pngData()!.write(to:dir.appendingPathComponent(finish+".png"))
    }
    let p = pad("console",finish:"classic")
    p.screen.menu = PadTheme.finishMenu(selected:{"classic"},choose:{_ in},back:{})
    for (name,cursor) in [("free",0),("pop",7),("pastel",15),("throwback",19),("see-through",29),("materials",33),("alive",38)] {
      p.screen.menu?.cursor = cursor; p.screen.setNeedsDisplay()
      try image(p).pngData()!.write(to:dir.appendingPathComponent("chooser-"+name+".png"))
    }
    print("LOOKS evidence: \(dir.path)")
  }
}
