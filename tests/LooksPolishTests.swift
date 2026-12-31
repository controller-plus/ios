import UIKit
import XCTest
@testable import ControllerPlus

final class LooksPolishTests: XCTestCase {
  @MainActor private func layers(_ root: CALayer) -> [CALayer] { [root] + (root.sublayers ?? []).flatMap(layers) }
  @MainActor private func render(_ view: UIView, scale: CGFloat = 1) -> UIImage {
    view.layoutIfNeeded()
    // A big key's cap and lamps are finished pictures. Asked to draw again, such a layer would only be empty.
    for l in layers(view.layer) where !(l is StillLayer) { l.contentsScale = scale; l.setNeedsDisplay(); l.displayIfNeeded() }
    let f = UIGraphicsImageRendererFormat(); f.scale = scale; f.opaque = true
    return UIGraphicsImageRenderer(size:view.bounds.size,format:f).image { c in
      UIColor.black.setFill(); c.fill(view.bounds); view.layer.render(in:c.cgContext)
    }
  }
  private func bytes(_ image: UIImage) -> [UInt8] {
    let g=image.cgImage!,w=g.width,h=g.height
    var out=[UInt8](repeating:0,count:w*h*4)
    out.withUnsafeMutableBytes { b in
      CGContext(data:b.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(g,in:CGRect(x:0,y:0,width:w,height:h))
    };return out
  }
  /// The pixels whose centres lie inside `path` (in the picture's own pixels), as offsets into
  /// an RGBA picture `width` pixels wide.
  private func inside(_ path: CGPath,width: Int,height: Int) -> [Int] {
    let box=path.boundingBoxOfPath.integral.intersection(CGRect(x:0,y:0,width:width,height:height))
    guard !box.isNull else {return []}
    var out=[Int]()
    for y in Int(box.minY)..<Int(box.maxY) {for x in Int(box.minX)..<Int(box.maxX) where path.contains(CGPoint(x:Double(x)+0.5,y:Double(y)+0.5)) {out.append((y*width+x)*4)}}
    return out
  }
  /// The share of those pixels where a channel moved by 12 levels or more.
  private func fraction(_ a: [UInt8],_ b: [UInt8],pixels: [Int]) -> Double {
    var changed=0
    for i in pixels where abs(Int(a[i])-Int(b[i])) >= 12 || abs(Int(a[i+1])-Int(b[i+1])) >= 12 || abs(Int(a[i+2])-Int(b[i+2])) >= 12 {changed+=1}
    return Double(changed)/Double(max(1,pixels.count))
  }
  @MainActor private func makePad(_ name: String,_ finish: String, size: CGSize = CGSize(width:1000,height:450)) -> ControllerPad {
    let p=ControllerPad(frame:CGRect(origin:.zero,size:size));p.skinName=finish
    PadLayout.Triggers.saved = name == "full-top" ? .stacked : name == "full-off" ? .off : .inner
    p.completeControls=name.hasPrefix("full");p.console=name == "console";p.twoButtons=name == "two-buttons";p.analog=name == "stick"
    if name.hasPrefix("compact") {
      let bits=name.split(separator:"-");p.compact=CompactPad(move:String(bits[1]),labels:Dictionary(uniqueKeysWithValues:CompactPad.faceIDs.prefix(Int(bits[2])!).map {($0,"GO")}),start:true)
    }
    p.refreshLayout();p.layoutIfNeeded();return p
  }
  @MainActor private func outlines(_ p: ControllerPad) -> [(String,CGPath)] {
    let l=p.layout
    func circle(_ c:CGPoint,_ r:CGFloat)->CGPath {CGPath(ellipseIn:CGRect(x:c.x-r,y:c.y-r,width:r*2,height:r*2),transform:nil)}
    // The settings console has no MENU: Get Pro is in its place.
    var paths=l.kind == .console ? [] : [("menu",circle(l.menu,l.menuRadius))]
    for (i,c) in l.facePositions.enumerated() {if let c {paths.append(("face-\(i)",circle(c,l.faceButtonRadius)))}}
    if l.hasSelect {paths.append(("select",l.selectPath))};if l.hasStart {paths.append(("start",l.startPath))}
    for (i,c) in [l.leftStick,l.rightStick].enumerated() {if let c {paths.append(("stick-\(i)",circle(c,l.stickCap)))}}
    if l.leftStick == nil || l.kind == .complete {
      let c=l.dpad,a=l.dpadArm
      for (id,r) in [("up",CGRect(x:c.x-a,y:c.y-a,width:a*2,height:a*0.75)),("down",CGRect(x:c.x-a,y:c.y+a*0.25,width:a*2,height:a*0.75)),("left",CGRect(x:c.x-a,y:c.y-a,width:a*0.75,height:a*2)),("right",CGRect(x:c.x+a*0.25,y:c.y-a,width:a*0.75,height:a*2))] {
        paths.append((id,l.dpadPath().intersection(CGPath(rect:r,transform:nil))))
      }
    }
    if ![.console,.compact].contains(l.kind) {for left in [true,false] {
      paths.append(("shoulder-\(left)",l.shoulderPath(left:left,trigger:false).subtracting(l.bodyPath())))
      if l.triggers {let t=l.shoulderPath(left:left,trigger:true);paths.append(("trigger-\(left)",l.triggerStyle == .inner ? t : t.subtracting(l.bodyPath()).subtracting(l.shoulderPath(left:left,trigger:false))))}
    }}
    var m=CGAffineTransform(scaleX:p.drawnRect.width/l.size.width,y:p.drawnRect.width/l.size.width)
    return paths.map {($0.0,$0.1.copy(using:&m)!)}
  }
  /// Pictures for the report, idle and held: POLISH_OUT names a folder on the host.
  @MainActor func testCapturePolishPictures() throws {
    guard let out=ProcessInfo.processInfo.environment["POLISH_OUT"] else {throw XCTSkip("POLISH_OUT is not set")}
    let dir=URL(fileURLWithPath:out);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    let saved=PadLayout.Triggers.saved;defer {PadLayout.Triggers.saved=saved}
    let finishes=(ProcessInfo.processInfo.environment["POLISH_FINISHES"] ?? "classic,lava,crystal,flamingo,snow,arcade").split(separator:",").map(String.init)
    let layouts=(ProcessInfo.processInfo.environment["POLISH_LAYOUTS"] ?? "full-inner,full-top,classic,console").split(separator:",").map(String.init)
    for f in finishes {for l in layouts {try autoreleasepool {
      let p=makePad(l,f);p.animation=false
      try render(p,scale:2).pngData()!.write(to:dir.appendingPathComponent("\(f)-\(l)-idle.png"))
      let keys=(ProcessInfo.processInfo.environment["POLISH_KEYS"] ?? "").split(separator:",").compactMap {Int($0)}
      p.showPressed(keys.isEmpty ? Array(0...16) : keys)
      try render(p,scale:2).pngData()!.write(to:dir.appendingPathComponent("\(f)-\(l)-held.png"))
    }}}
    for f in finishes {for mode in ["wheel","flight","remote-right","remote-left"] {try autoreleasepool {
      let theme=PadTheme.named(f),v:UIView
      if mode == "wheel" {let p=WheelView(frame:CGRect(x:0,y:0,width:1000,height:460));p.theme=theme;p.effects=false;v=p}
      else if mode == "flight" {let p=FlightView(frame:CGRect(x:0,y:0,width:1000,height:460));p.theme=theme;p.effects=false;v=p}
      else {let p=RemoteView(frame:CGRect(x:0,y:0,width:450,height:900));p.testSafeAreaInsets = .zero;p.theme=theme;p.effects=false;p.configure(view:["hand":mode.hasSuffix("left") ? "left" : "right","stick":true]);v=p}
      try render(v,scale:2).pngData()!.write(to:dir.appendingPathComponent("\(f)-\(mode)-idle.png"))
      if let p=v as? WheelView {p.pose(gas:1,brake:0.6);for i in 0...16 {p.demoPress(i,true)}}
      if let p=v as? FlightView {for i in 0...16 {p.demoPress(i,true)}}
      if let r=v as? RemoteView {for key in r.subviews.compactMap({$0 as? UIControl}) where !(key is RemoteStick) {
        if let face=key as? RemoteKey {_=face.accessibilityActivate()}else {key.isHighlighted=true;key.setNeedsLayout()}
      }}
      try render(v,scale:2).pngData()!.write(to:dir.appendingPathComponent("\(f)-\(mode)-held.png"))
    }}}
  }
  @MainActor func testHeldControlsChangeAtLeastSixPercentInEveryFinishAndPadLayout() throws {
    let saved=PadLayout.Triggers.saved;defer {PadLayout.Triggers.saved=saved}
    let layouts=["classic","two-buttons","stick","full-inner","full-top","full-off","console"]+["dpad","stick"].flatMap {move in (1...4).map {"compact-\(move)-\($0)"}}
    var count=0,minimum=1.0,failures=[String](),seen=Set<String>()
    // Every layout in four finishes spread over the shelves, every finish on a layout; the controls'
    // outlines are the layout's, whatever the finish (FULL_MATRIX=1 paints every pair).
    var shapes:(paths:[CGPath],outlines:[(String,[Int])])?
    for (layout,finish) in TestMatrix.pairs(layouts,PadTheme.all,each:4) {autoreleasepool {
      seen.insert(finish.id)
      let p=makePad(layout,finish.id);p.animation=false
      // Reused only while the outlines are the same paths.
      let current=outlines(p).filter {!$0.1.isEmpty},paths=current.map {$0.1}
      if shapes?.paths != paths {shapes=(paths,current.map {($0.0,inside($0.1,width:1000,height:450))})}
      let idle=bytes(render(p));p.showPressed(Array(0...16));let held=bytes(render(p))
      for (id,pixels) in shapes!.outlines {
        let ratio=fraction(idle,held,pixels:pixels);count+=1;minimum=min(minimum,ratio)
        if ratio < 0.06 {failures.append("\(finish.id)/\(layout)/\(id): \(ratio)")}
      }
    }}
    XCTAssertEqual(seen.count,PadTheme.all.count,"every finish")
    print("POLISH_HELD pad \(count) control outlines, minimum \(minimum), failures \(failures.count)")
    XCTAssertTrue(failures.isEmpty,failures.prefix(60).joined(separator:"\n"))
  }
  @MainActor func testHeldWheelFlightAndRemoteControls() {
    var failures=[String](),count=0,minimum=1.0,seen=Set<String>()
    // Every surface in twelve finishes, every finish on one of them (FULL_MATRIX=1 paints every pair).
    for (mode,f) in TestMatrix.pairs(["wheel","flight","remote-right","remote-left"],PadTheme.all,each:12) {autoreleasepool {
      seen.insert(f.id)
      let v:UIView
      if mode == "wheel" {let p=WheelView(frame:CGRect(x:0,y:0,width:1000,height:460));p.theme=f;p.effects=false;v=p}
      else if mode == "flight" {let p=FlightView(frame:CGRect(x:0,y:0,width:1000,height:460));p.theme=f;p.effects=false;v=p}
      else {let p=RemoteView(frame:CGRect(x:0,y:0,width:450,height:900));p.theme=f;p.effects=false;p.configure(view:["hand":mode.hasSuffix("left") ? "left" : "right","stick":true]);v=p}
      let idle=bytes(render(v));var paths=[(String,CGPath)]()
      if let p=v as? DrawnSurface {
        for e in (p.accessibilityElements ?? []).compactMap({$0 as? UIAccessibilityElement}) {
          let id=e.accessibilityIdentifier ?? ""
          if id.contains("throttle") || id == "wheel.center" {continue}
          let r=e.accessibilityFrameInContainerSpace
          let inset=r.insetBy(dx:r.width*0.28,dy:r.height*0.28)
          paths.append((id,CGPath(ellipseIn:inset,transform:nil)))
        }
      } else if let r=v as? RemoteView {
        for key in r.subviews.compactMap({$0 as? UIControl}) {
          if key is RemoteStick {continue}
          paths.append((key.accessibilityIdentifier ?? "key",CGPath(ellipseIn:key.frame.insetBy(dx:3,dy:3),transform:nil)))
          if let face=key as? RemoteKey {_=face.accessibilityActivate()}else {key.isHighlighted=true;key.setNeedsLayout()}
        }
      }
      if let p=v as? WheelView {p.pose(gas:1,brake:1);for i in 0...16 {p.demoPress(i,true)}}
      if let p=v as? FlightView {for i in 0...16 {p.demoPress(i,true)}}
      let held=bytes(render(v))
      for (id,path) in paths {
        let value=fraction(idle,held,pixels:inside(path,width:Int(v.bounds.width),height:Int(v.bounds.height)));count+=1;minimum=min(minimum,value)
        if value < 0.06 {failures.append("\(f.id)/\(mode)/\(id): \(value)")}
      }
    }}
    XCTAssertEqual(seen.count,PadTheme.all.count,"every finish")
    print("POLISH_HELD surfaces \(count) control regions, minimum \(minimum), failures \(failures.count)")
    XCTAssertTrue(failures.isEmpty,failures.prefix(40).joined(separator:"\n"))
  }
  @MainActor func testPressRimsDoNotTravelUnderOtherFittings() {
    for finish in ["lava","galaxy","afterglow","crystal"] {
      let p=makePad("full-inner",finish);p.showPressed([0,4,6])
      let rings=layers(p.bodyEffectLayer).filter {$0 is CAShapeLayer && $0.animation(forKey:"burst") != nil}
      XCTAssertTrue(rings.isEmpty,"\(finish): a control ring is still in the body pass")
    }
  }
  @MainActor func testFittingEdgesUseNativeVectorsWithoutABitmapCutout() {
    for f in ["lava","galaxy","afterglow","crystal"] {
      let p=makePad("full-inner",f)
      XCTAssertTrue(p.bodyEffectLayer.mask is CAShapeLayer,"A fitting-alpha bitmap would turn smooth edges and printing into cut-outs")
      for part in p.layer.sublayers ?? [] where part is PartLayer {XCTAssertEqual(part.contentsScale,UIScreen.main.scale)}
    }
  }
  /// B3: moving the highlight repaints the controller within 150 ms. The simulator's display
  /// runs its vsync slowly when no window is shown on the Mac, so frames are not counted: the test
  /// measures the work itself, from the highlight landing on a row to every part of the pad
  /// painted again and handed to the render server, and allows one frame (16.7 ms) on top for
  /// the screen to show it. The work is timed as the main thread's own processor time: other
  /// programs sharing the Mac stretch the wall clock, not the work (both are printed).
  @MainActor func testHighlightRepaintsTheControllerWithin150Milliseconds() throws {
    let scene=try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let window=UIWindow(windowScene:scene),host=UIViewController()
    window.windowLevel = .alert+1;window.rootViewController=host;window.makeKeyAndVisible();defer{window.isHidden=true}
    let p=ControllerPad(frame:CGRect(x:0,y:0,width:874,height:402));p.console=true;host.view.addSubview(p);p.layoutIfNeeded()
    let menu=PadTheme.finishMenu(selected:{"classic"},highlight:{p.skinName=$0},choose:{_ in},back:{})
    p.screen.menu=menu
    func cpu()->Double {var t=timespec();clock_gettime(CLOCK_THREAD_CPUTIME_ID,&t);return Double(t.tv_sec)*1000+Double(t.tv_nsec)/1e6}
    var slowest=[(String,Double)]()
    func settle(_ id:String?=nil) {
      for l in layers(p.layer) {let t=cpu();l.displayIfNeeded();if let id {slowest.append((id+":"+(l is PartLayer ? "part z\(l.zPosition) \(Int(l.bounds.width))x\(Int(l.bounds.height))" : String(describing:type(of:l))),cpu()-t))}}
      CATransaction.flush()
    }
    settle()
    var timings=[(String,Double,Double)]()
    for i in 1..<PadTheme.all.count {
      let start=CACurrentMediaTime(),work=cpu()
      menu.cursor=i;p.screen.setNeedsDisplay()
      settle(PadTheme.all[i].id)
      timings.append((PadTheme.all[i].id,cpu()-work+1000/60,(CACurrentMediaTime()-start)*1000+1000/60))
      XCTAssertEqual(p.skinName,PadTheme.all[i].id)
    }
    let sorted=timings.map(\.1).sorted(),late=timings.filter{$0.1>150}.map{"\($0.0) \(Int($0.1.rounded()))"}
    let wall=timings.map(\.2).sorted()
    print("POLISH_CHOOSER \(timings.count) highlights, work median \(Int(sorted[sorted.count/2].rounded())) ms, slowest \(Int(sorted.last!.rounded())) ms (\(timings.max{$0.1<$1.1}!.0)); wall clock median \(Int(wall[wall.count/2].rounded())) ms, slowest \(Int(wall.last!.rounded())) ms; over 150 ms: \(late.count) \(late.joined(separator:", "))")
    // Where the slowest highlight's time went, layer by layer.
    let worst=timings.max{$0.1<$1.1}!.0
    print("POLISH_CHOOSER_PARTS \(worst): "+slowest.filter{$0.0.hasPrefix(worst+":")}.sorted{$0.1>$1.1}.prefix(10).map{"\($0.0.dropFirst(worst.count+1)) \(String(format:"%.1f",$0.1))"}.joined(separator:", "))
    XCTAssertTrue(late.isEmpty,late.joined(separator:", "))
  }

  // MARK: B1 on the real compositor

  /// The window as the render server shows it, at the screen's own scale, as RGBA bytes.
  @MainActor private func onScreen(_ window: UIWindow) -> [UInt8] {
    let f=UIGraphicsImageRendererFormat();f.scale=window.screen.scale;f.opaque=true
    return bytes(UIGraphicsImageRenderer(size:window.bounds.size,format:f).image {_ in _=window.drawHierarchy(in:window.bounds,afterScreenUpdates:true)})
  }
  /// The same frame supersampled `factor` x `factor` times and averaged down: the whole pad is
  /// painted again at the screen's own scale with every part moved by a fraction of a pixel, once
  /// for each of the `factor` x `factor` positions inside a pixel, and the pictures are averaged
  /// (a one-pixel box filter over the painter's own antialiasing). Each part repaints through its
  /// own layer, so shadows and blurs are measured as they are on the screen; what Core Animation
  /// draws itself (the effect pass and its shell mask, the glow) moves with the context.
  @MainActor private func supersampled(_ p: ControllerPad, scale: CGFloat, factor: Int) -> [UInt8] {
    let w=Int((p.bounds.width*scale).rounded()),h=Int((p.bounds.height*scale).rounded())
    var sum=[Int](repeating:0,count:w*h*3)
    let stack=(p.layer.sublayers ?? []).enumerated().sorted {($0.element.zPosition,$0.offset)<($1.element.zPosition,$1.offset)}.map(\.element)
    let parts=stack.compactMap {$0 as? PartLayer},mappings=parts.map(\.mapping)
    func paint(_ shift:CGAffineTransform) {
      p.shell=nil
      for (part,m) in zip(parts,mappings) {part.mapping=m.concatenating(shift);part.setNeedsDisplay();part.displayIfNeeded()}
    }
    defer {paint(.identity)}
    for j in 0..<factor {for i in 0..<factor {autoreleasepool {
      // In pixels, the centres of the factor x factor cells of a pixel.
      let dx=(CGFloat(i)+0.5)/CGFloat(factor)-0.5,dy=(CGFloat(j)+0.5)/CGFloat(factor)-0.5
      let shift=CGAffineTransform(translationX:dx/scale,y:dy/scale)
      paint(shift)
      let f=UIGraphicsImageRendererFormat();f.scale=scale;f.opaque=true;f.preferredRange = .standard
      let image=UIGraphicsImageRenderer(size:p.bounds.size,format:f).image {r in
        let ctx=r.cgContext
        ctx.setFillColor(UIColor.black.cgColor);ctx.fill(p.bounds)
        for layer in stack where !layer.isHidden {
          ctx.saveGState()
          ctx.translateBy(x:layer.frame.minX,y:layer.frame.minY)
          // A part's own picture already carries the shift; the rest moves with the context.
          if !(layer is PartLayer) {ctx.translateBy(x:shift.tx,y:shift.ty)}
          layer.render(in:ctx)
          ctx.restoreGState()
        }
      }
      let px=bytes(image)
      for k in 0..<(w*h) {sum[k*3]+=Int(px[k*4]);sum[k*3+1]+=Int(px[k*4+1]);sum[k*3+2]+=Int(px[k*4+2])}
    }}}
    let n=factor*factor
    var out=[UInt8](repeating:255,count:w*h*4)
    for k in 0..<(w*h) {for c in 0..<3 {out[k*4+c]=UInt8((sum[k*3+c]+n/2)/n)}}
    return out
  }
  /// Every fitting that sits on the shell, and the words printed on it, in view points.
  @MainActor private func fittingEdges(_ p: ControllerPad) -> [(String,CGPath)] {
    let l=p.layout
    func circle(_ c:CGPoint,_ r:CGFloat)->CGPath {CGPath(ellipseIn:CGRect(x:c.x-r,y:c.y-r,width:r*2,height:r*2),transform:nil)}
    var paths=[("face-dish",circle(l.face,l.faceDish)),("menu",circle(l.menu,l.menuRadius)),("menu-well",circle(l.menu,l.menuRadius+3)),("bezel",CGPath(roundedRect:l.lcd,cornerWidth:18,cornerHeight:18,transform:nil))]
    if l.hasSelect {paths.append(("select",l.selectPath));paths.append(("select-well",l.pill(l.select,length:l.pillLength+6,thickness:l.pillThickness+6,angle:l.pillAngle)))}
    if l.hasStart {paths.append(("start",l.startPath));paths.append(("start-well",l.pill(l.start,length:l.pillLength+6,thickness:l.pillThickness+6,angle:l.pillAngle)))}
    if l.leftStick == nil || l.kind == .complete {paths.append(("dpad-well",circle(l.dpad,l.dpadRecess)))}
    for (i,c) in [l.leftStick,l.rightStick].enumerated() {if let c {paths.append(("stick-well-\(i)",circle(c,l.stickWell)))}}
    for (word,c,select) in [("SELECT",l.select,true),("START",l.start,false)] where select ? l.hasSelect : l.hasStart {
      let at=l.labelCenter(below:c,gap:l.nameGap)
      var move=CGAffineTransform(translationX:at.x,y:at.y).rotated(by:l.pillAngle * .pi/180)
      paths.append(("print-"+word,Paint.glyphs(word,font:Paint.rounded(l.keyNameSize,.bold),center:.zero,tracking:0.5).copy(using:&move)!))
    }
    paths.append(("print-MENU",Paint.glyphs("MENU",font:Paint.rounded(l.keyNameSize,.bold),center:CGPoint(x:l.menu.x,y:l.menu.y+l.menuRadius+(l.kind == .complete ? 11 : 13)),tracking:0.5)))
    var m=CGAffineTransform(scaleX:p.drawnRect.width/l.size.width,y:p.drawnRect.width/l.size.width)
    return paths.map {($0.0,$0.1.copy(using:&m)!)}
  }
  /// B1 on the real compositor. The pad is shown full screen in landscape at the device's own
  /// scale, every animation stopped where its model stands (particles hidden), and what the render
  /// server shows is compared along every fitting's edge, and around the printed words, with the
  /// same frame painted at four times the scale and averaged down. A cut-out mask leaves a line
  /// of wrong pixels along an edge and a dark halo behind printed words; smooth edges leave
  /// neither. POLISH_OUT names a host folder for the pictures.
  @MainActor func testFittingEdgesOnScreenMatchASupersampledPainting() async throws {
    let scene=try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
    let window=UIWindow(windowScene:scene),host=UIViewController()
    window.windowLevel = .alert+1;window.rootViewController=host;window.makeKeyAndVisible();defer{window.isHidden=true}
    scene.requestGeometryUpdate(.iOS(interfaceOrientations:.landscapeRight)) {_ in}
    for _ in 0..<60 where window.bounds.width<window.bounds.height {try await Task.sleep(nanoseconds:100_000_000)}
    XCTAssertGreaterThan(window.bounds.width,window.bounds.height,"The window turned to landscape")
    let scale=window.screen.scale,w=Int((window.bounds.width*scale).rounded()),h=Int((window.bounds.height*scale).rounded())
    let out=ProcessInfo.processInfo.environment["POLISH_OUT"].map {URL(fileURLWithPath:$0)}
    if let out {try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)}
    func png(_ px:[UInt8],_ name:String) throws {
      guard let out else {return}
      let data=Data(px) as CFData,image=CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),provider:CGDataProvider(data:data)!,decode:nil,shouldInterpolate:false,intent:.defaultIntent)!
      try UIImage(cgImage:image).pngData()!.write(to:out.appendingPathComponent(name+".png"))
    }
    var failures=[String](),lines=[String]()
    for finish in ["lava","galaxy","afterglow","crystal"] {
      let p=ControllerPad(frame:window.bounds);p.completeControls=true;p.skinName=finish
      host.view.addSubview(p);p.refreshLayout();p.layoutIfNeeded()
      try await Task.sleep(nanoseconds:400_000_000)
      for l in layers(p.layer) {l.removeAllAnimations();if l is CAEmitterLayer {l.isHidden=true}}
      CATransaction.flush()
      try await Task.sleep(nanoseconds:500_000_000)
      let seen=onScreen(window),wanted=supersampled(p,scale:scale,factor:4)
      try png(seen,"edges-\(finish)-\(Int(scale))x-screen");try png(wanted,"edges-\(finish)-\(Int(scale))x-reference")
      // The glass is the screen's own view, not paint: leave it out.
      let glass=p.screen.frame.insetBy(dx:-1,dy:-1)
      var line="\(finish) \(Int(scale))x:"
      for (name,path) in fittingEdges(p) {
        // A band two pixels either side of the edge.
        var band=[UInt8](repeating:0,count:w*h)
        band.withUnsafeMutableBytes {b in
          let c=CGContext(data:b.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue)!
          c.translateBy(x:0,y:CGFloat(h));c.scaleBy(x:scale,y:-scale);c.addPath(path);c.setLineWidth(4/scale);c.setStrokeColor(gray:1,alpha:1);c.strokePath()
        }
        var count=0,sum=0,most=0,wrong=Set<Int>()
        for i in 0..<(w*h) where band[i] >= 128 && !glass.contains(CGPoint(x:(CGFloat(i%w)+0.5)/scale,y:(CGFloat(i/w)+0.5)/scale)) {
          let d=(0..<3).map {abs(Int(seen[i*4+$0])-Int(wanted[i*4+$0]))}.max()!
          count+=1;sum+=d;most=max(most,d)
          // A stepped pixel misses the smooth painting by a large share of its edge's own contrast
          // (a cut-out edge misses by up to half of it). The painter's own antialiasing at the
          // screen's scale differs from the averaged painting by a fifth of it at most.
          let x=i%w,y=i/w
          // Only an edge with contrast enough to show a step (48 levels) is judged.
          let share=(0..<3).map {c -> Double in
            var lo=255,hi=0
            for yy in max(0,y-2)...min(h-1,y+2) {for xx in max(0,x-2)...min(w-1,x+2) {let v=Int(wanted[(yy*w+xx)*4+c]);lo=min(lo,v);hi=max(hi,v)}}
            return hi-lo < 48 ? 0 : Double(abs(Int(seen[i*4+c])-Int(wanted[i*4+c])))/Double(hi-lo)
          }.max()!
          if d >= 24 && share >= 0.35 {wrong.insert(i)}
        }
        // The longest stretch of wrong pixels that touch one another.
        var run=0
        while let first=wrong.first {
          wrong.remove(first);var pending=[first],box=(first%w,first%w,first/w,first/w)
          while let at=pending.popLast() {
            let x=at%w,y=at/w;box=(min(box.0,x),max(box.1,x),min(box.2,y),max(box.3,y))
            for dy in -1...1 {for dx in -1...1 {let next=(y+dy)*w+x+dx;if wrong.remove(next) != nil {pending.append(next)}}}
          }
          run=max(run,max(box.1-box.0,box.3-box.2)+1)
        }
        let mean=count == 0 ? 0 : Double(sum)/Double(count)
        line+=String(format:" %@ %.1f/%d/%d",name,mean,most,run)
        if count == 0 {failures.append("\(finish)/\(name): no pixels")} else if mean > 8 || run > 2 {failures.append(String(format:"%@/%@: mean %.1f, most %d, run %d",finish,name,mean,most,run))}
      }
      lines.append(line);p.removeFromSuperview()
    }
    print("POLISH_EDGES "+lines.joined(separator:"; "))
    XCTAssertTrue(failures.isEmpty,failures.joined(separator:"\n"))
  }
  @MainActor func testFinishHighlightShelfNavigationAndCancelAreSeparateFromChoosing() {
    var saved="slate",preview="slate",choices=[String]()
    let screen=LCDScreen();let menu=PadTheme.finishMenu(selected:{saved},highlight:{preview=$0},choose:{saved=$0;choices.append($0)},back:{preview=saved})
    screen.menu=menu;screen.move(1);XCTAssertEqual(preview,"olive");XCTAssertEqual(saved,"slate")
    screen.adjust(1);XCTAssertEqual(preview,"camo");XCTAssertEqual(menu.rows[menu.cursor].section,"Camo · PRO")
    screen.adjust(-1);XCTAssertEqual(preview,"classic")
    menu.cursor=57;XCTAssertEqual(preview,"ice");XCTAssertTrue(choices.isEmpty)
    screen.goBack();XCTAssertEqual(preview,"slate")
    menu.cursor=4;screen.confirm();XCTAssertEqual(saved,"sand");XCTAssertEqual(choices,["sand"])
    XCTAssertTrue(menu.navigationHint.contains("◀︎▶︎ SHELF"))
  }
  /// iOS takes an animation off its layer when the app goes to the background, unless it is kept. A
  /// moving look stood still after coming back, and Neon was a plain white line.
  @MainActor func testMovingLooksKeepMovingAfterTheAppWasInTheBackground() {
    var moving = Set<String>()
    func check(_ root: CALayer, _ name: String) {
      for layer in layers(root) { for key in layer.animationKeys() ?? [] {
        guard let a = layer.animation(forKey:key), a.repeatCount == .infinity else { continue }
        moving.insert(name); XCTAssertFalse(a.isRemovedOnCompletion,"\(name) \(key)")
      } }
    }
    let window = UIWindow(frame:CGRect(x:0,y:0,width:874,height:402)); window.isHidden = false; defer { window.isHidden = true }
    for theme in PadTheme.all where theme.fx != .none {
      let pad = ControllerPad(frame:window.bounds); window.addSubview(pad); pad.skinName = theme.id; pad.layoutIfNeeded()
      check(pad.layer,theme.id); pad.removeFromSuperview()
    }
    XCTAssertTrue(moving.contains("neon"),"\(moving.sorted())"); XCTAssertGreaterThan(moving.count,3)
  }
  /// The arrows on the Pro page go through every Pro finish, from gold round to gold again.
  @MainActor func testTheProPageShowsEveryFinish() throws {
    let page = ProView(frame:CGRect(x:0,y:0,width:402,height:874)); page.layoutIfNeeded()
    func all(_ v: UIView) -> [UIView] { [v] + v.subviews.flatMap(all) }
    let pad = try XCTUnwrap(all(page).compactMap { $0 as? ControllerPad }.first)
    let next = try XCTUnwrap(all(page).first { $0.accessibilityIdentifier == "pro-finish-next" } as? UIControl)
    let ids = PadTheme.all.filter(\.pro).map(\.id); XCTAssertEqual(pad.skinName,"gold")
    var seen = [String](); for _ in ids { next.sendActions(for:.touchUpInside); seen.append(pad.skinName) }
    XCTAssertEqual(Set(seen),Set(ids)); XCTAssertEqual(seen.last,"gold")
  }
  @MainActor func testALookChangedInPlacePaintsWhatAFreshPadPaints() {
    var worst=0,differing=0
    // Each layout in three of the six finishes (solid, effect, see-through, material), each
    // finish on one layout (FULL_MATRIX=1 paints every pair).
    for (layout,finish) in TestMatrix.pairs(["console","full-inner"],["classic","brick","lava","crystal","carbon","gold"],each:3) {autoreleasepool {
      let fresh=bytes(render(makePad(layout,finish),scale:2))
      do {
        let p=makePad(layout,"snow");_=render(p,scale:2)
        p.skinName=finish;let changed=bytes(render(p,scale:2))
        for i in stride(from:0,to:fresh.count,by:4) {
          let d=max(abs(Int(fresh[i])-Int(changed[i])),abs(Int(fresh[i+1])-Int(changed[i+1])),abs(Int(fresh[i+2])-Int(changed[i+2])))
          if d > 0 {differing+=1};worst=max(worst,d)
        }
      }
    }}
    print("POLISH_INPLACE worst channel difference \(worst), \(differing) differing pixels")
    XCTAssertLessThanOrEqual(worst,2)
  }
  @MainActor func testFinishChangesKeepTheSameControlLayersAndDoNotDropHeldState() {
    let p=makePad("full-inner","classic");p.showPressed([0,10]);let before=(p.layer.sublayers ?? []).filter {$0 is PartLayer}.map(ObjectIdentifier.init)
    for f in PadTheme.all {p.skinName=f.id;XCTAssertEqual((p.layer.sublayers ?? []).filter {$0 is PartLayer}.map(ObjectIdentifier.init),before)}
  }
}
