import UIKit
import XCTest
@testable import ControllerPlus

final class RemoteV3Tests: XCTestCase {
  private let sizes = [CGSize(width:320,height:568),CGSize(width:390,height:844),CGSize(width:430,height:932),
    CGSize(width:568,height:320),CGSize(width:844,height:390),CGSize(width:932,height:430)]
  private func descendants(_ view: UIView) -> [UIView] { [view]+view.subviews.flatMap(descendants) }
  @MainActor private func draw(_ view: UIView) -> UIImage {
    view.setNeedsLayout(); view.layoutIfNeeded()
    let format = UIGraphicsImageRendererFormat(); format.scale = 1
    return UIGraphicsImageRenderer(size:view.bounds.size,format:format).image { _ in view.draw(view.bounds) }
  }
  @MainActor func testMotionKeyPaintsOnlyLiveSamplesAndKeysTravelTwoPoints() throws {
    let remote = RemoteView(frame:CGRect(x:0,y:0,width:390,height:844)); remote.layoutIfNeeded()
    let keys = descendants(remote).compactMap { $0 as? KeyButton }
    let motion = try XCTUnwrap(keys.first { $0.accessibilityIdentifier == "remote-motion" })
    func colors() -> NSArray { (motion.layer.sublayers?.compactMap { $0 as? CAGradientLayer }.first?.colors ?? []) as NSArray }
    remote.motionStatus = .off; let dark = colors()
    for state in [RemoteMotionStatus.waiting,.denied,.unavailable,.stale] {
      remote.motionStatus = state; XCTAssertEqual(colors(),dark)
    }
    remote.sample(RemoteMotion.Output(pointer:[0,0],motion:["orientation":[0,0,0,1],"gyro":[0,0,0],"accel":[0,0,0]],events:[],t:0))
    XCTAssertNotEqual(colors(),dark,"Live MOTION needs a visible gold face")
    XCTAssertTrue(motion.accessibilityTraits.contains(.selected))
    remote.motionStatus = .stale; XCTAssertEqual(colors(),dark)
    XCTAssertFalse(motion.accessibilityTraits.contains(.selected))
    for key in keys {
      XCTAssertGreaterThanOrEqual(key.title.font.pointSize,10)
      XCTAssertEqual(key.title.minimumScaleFactor,1)
      key.layoutIfNeeded(); let y = key.title.frame.minY
      key.isHighlighted = true; key.layoutIfNeeded()
      XCTAssertEqual(key.title.frame.minY-y,2,accuracy:0.01)
      key.isHighlighted = false
    }
  }
  @MainActor func testShellReservesItsBrandAndDeckClearanceInEveryConfiguration() throws {
    let defaults = UserDefaults.standard, keys = ["remote.hand","remote.buttons","remote.stick"]
    let saved = keys.map { defaults.object(forKey:$0) }
    defer { for (key,value) in zip(keys,saved) { defaults.set(value,forKey:key) } }
    for size in sizes { for left in [false,true] { for hasStick in [false,true] { for count in [1,2] {
      let layout = RemoteLayout(size:size,safe:.zero,left:left,hasStick:hasStick,buttons:count)
      for key in [layout.a]+(count == 2 ? [layout.b] : [])+(hasStick ? [layout.stick] : []) {
        XCTAssertTrue(layout.deck.insetBy(dx:16,dy:16).contains(key),"\(size), stick \(hasStick), \(key)")
      }
      // The deck and both screens stay clear of the bright rim, which reaches three points inside the body's outline.
      var toShell = CGAffineTransform(translationX:layout.shell.minX,y:layout.shell.minY)
      let body = try XCTUnwrap(RemoteLayout.outline(layout.shell.size).copy(using:&toShell))
      for (name,box,radius) in [("deck",layout.deck,layout.deckRadius),("status",layout.lcd,14),("motion",layout.aim,14)] {
        let grown = CGPath(roundedRect:box.insetBy(dx:-4.5,dy:-4.5),cornerWidth:radius+4.5,cornerHeight:radius+4.5,transform:nil)
        XCTAssertTrue(grown.subtracting(body).isEmpty,"\(size), left \(left), stick \(hasStick), \(count) keys: \(name) at the rim")
      }
      RemoteSettings.hand = left ? "left" : "right"; RemoteSettings.buttons = count; RemoteSettings.stick = hasStick
      let remote = RemoteView(frame:CGRect(origin:.zero,size:size)); remote.testSafeAreaInsets = .zero; remote.layoutIfNeeded()
      let labels = descendants(remote).compactMap { $0 as? UILabel }
      XCTAssertFalse(labels.contains { $0.text == "REMOTE" && !$0.isHidden },"REMOTE belongs on glass")
      let brand = try XCTUnwrap(labels.first { $0.text == "CONTROLLER+" })
      XCTAssertFalse(brand.isHidden,"Reserve brand space: \(size), stick \(hasStick)")
      let brandFrame = brand.convert(brand.bounds,to:remote)
      XCTAssertFalse(layout.deck.intersects(brandFrame)); XCTAssertTrue(layout.shell.contains(brandFrame))
    } } } }
  }
  @MainActor func testStatusKeepsRegularTenPointGameLinesAndKnownRoute() {
    for size in sizes {
      let l = RemoteLayout(size:size,safe:.zero,left:false,hasStick:false)
      let screen = LCDScreen(frame:CGRect(origin:.zero,size:l.lcd.size)); screen.remoteStatus = true
      screen.player = "PLAYER · P1"; screen.connection = "LOCAL · —"
      screen.linkStatus = ControllerLinkStatus(state:.connected)
      screen.gameLines = ["RACKET DEMO","MOTION ON","SWING / FEED"]
      _ = draw(screen)
      XCTAssertEqual(screen.paintedLines.map(\.text),["REMOTE","PLAYER · P1","CENTER","LOCAL","RACKET DEMO","MOTION ON","SWING / FEED"])
      for line in screen.paintedLines {
        if line.text == "CENTER" { XCTAssertEqual(line.size,9);XCTAssertTrue(line.bold) }
        else {
          XCTAssertGreaterThanOrEqual(line.size,10)
          XCTAssertEqual(line.bold,line.text == "REMOTE" || line.text == "PLAYER · P1")
        }
        XCTAssertTrue(screen.bounds.insetBy(dx:7,dy:7).contains(line.rect))
      }
    }
  }
  @MainActor func testEveryKeyLegendFitsAtTenPoints() {
    for size in sizes {
      let remote = RemoteView(frame:CGRect(origin:.zero,size:size)); remote.testSafeAreaInsets = .zero
      remote.layoutIfNeeded()
      for key in descendants(remote).compactMap({ $0 as? KeyButton }) {
        key.layoutIfNeeded()
        let width = ((key.title.text ?? "") as NSString).size(withAttributes:[.font:key.title.font!]).width
        XCTAssertLessThanOrEqual(width,key.title.bounds.width,"\(size): \(key.title.text ?? "")")
      }
    }
  }
  /// The Remote's stick is drawn as every controller's (Kaan, 13 November 2026: "a regular
  /// joystick that we render on controllers"): a round well moulded into the plastic, in shade
  /// under its upper lip and lit at its foot, and a dark cap with a dished top.
  @MainActor func testOptionalStickIsAControllersStick() throws {
    let stick = RemoteStick(frame:CGRect(x:0,y:0,width:60,height:60)); stick.layoutIfNeeded()
    let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = false
    let image = UIGraphicsImageRenderer(size:stick.bounds.size,format:format).image { stick.layer.render(in:$0.cgContext) }
    var pixels = [UInt8](repeating:0,count:60*60*4)
    let context = try XCTUnwrap(CGContext(data:&pixels,width:60,height:60,bitsPerComponent:8,bytesPerRow:240,
      space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo.byteOrder32Big.rawValue|CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(try XCTUnwrap(image.cgImage),in:stick.bounds)
    var outsideAlpha: UInt8 = 0, cap: [Double] = [], upper: [Double] = [], lower: [Double] = []
    for y in 0..<60 { for x in 0..<60 {
      let dx = Double(x)+0.5-30, dy = Double(y)+0.5-30, radius = hypot(dx,dy), offset = (y*60+x)*4, red = Double(pixels[offset])
      if radius > 31 { outsideAlpha = max(outsideAlpha,pixels[offset+3]) }
      if radius < 6 { cap.append(red) }
      if radius > 25 && radius < 28 && abs(dx) < 10 { if dy < 0 { upper.append(red) } else { lower.append(red) } }
    } }
    let mean = { (v: [Double]) in v.reduce(0,+)/Double(max(1,v.count)) }
    XCTAssertLessThan(outsideAlpha,80,"Only the soft cap shadow may extend beyond the circular well")
    XCTAssertLessThan(mean(cap),110,"the cap is dark")
    XCTAssertGreaterThan(mean(lower),140,"the well is the light plastic")
    XCTAssertGreaterThan(mean(lower),mean(upper)+12,"in shade under its upper lip, lit at its foot")
  }
  @MainActor func testReadingsStayCentredAndRecoveryIsBelowMissingValues() throws {
    for width: CGFloat in [212,280,370] { for page in RemoteMotionGlass.Page.allCases {
      let glass = RemoteMotionGlass(frame:CGRect(x:0,y:0,width:width,height:164)); glass.page = page
      for state in [RemoteMotionStatus.off,.denied,.stale] {
        glass.status = state; _ = draw(glass)
        let dashes = glass.paintedLines.filter { $0.text == "--" }
        XCTAssertEqual(dashes.count,page == .phone ? 0 : 3)
        let instruction = try XCTUnwrap(glass.paintedLines.first { $0.text == state.instruction })
        for line in dashes {
          XCTAssertLessThanOrEqual(line.rect.maxY,instruction.rect.minY)
          XCTAssertEqual(line.alignment,.center)
        }
        XCTAssertFalse(glass.paintedLines.contains { $0.text == "CENTER SETS FORWARD" })
      }
      if page != .phone {
        glass.sample(RemoteMotion.Output(pointer:[0,0],motion:["orientation":[0,0,0,1],"gyro":[100,-100,0],"accel":[100,-100,0]],events:[],t:0))
        _ = draw(glass)
        let values = glass.paintedLines.filter { $0.text.hasPrefix("+") || $0.text == "-5729.6" || $0.text == "-100.00" }
        XCTAssertEqual(values.count,3)
        for line in values { XCTAssertEqual(line.alignment,.center); XCTAssertGreaterThanOrEqual(line.size,width >= 300 ? 14 : 12) }
      }
    } }
  }
  @MainActor func testModeReportsSupportedChoicesOnceAndAgainAfterWelcome() throws {
    let defaults = UserDefaults.standard, keys = ["controller-mode", "remote.hand"]
    let saved = keys.map { defaults.object(forKey: $0) }
    defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
    RemoteSettings.hand = "right"
    ControllerMode.saved = .gamepad
    let controller = GameViewController(); controller.loadViewIfNeeded(); defer { controller.session.close() }
    var events: [String] = []
    controller.session.captureEventSink = { frame in
      if frame["event"] as? String == "controller-mode", let payload = frame["payload"] as? [String:Any] {
        let mode = payload["mode"] as? String ?? ""
        XCTAssertEqual(payload as? [String: String], mode == "remote" ? ["mode": mode, "hand": "right"] : ["mode": mode])
        events.append(mode)
      }
    }
    let view: [String:Any] = ["kind":"remote","title":"Local fixture","modes":["remote","gamepad","wheel"]]
    controller.render(view); XCTAssertTrue(events.isEmpty,"Do not report before joining")
    controller.session.closed = false; controller.session.ready = true
    controller.session.onFrame?("welcome",[:])
    XCTAssertEqual(events,["remote"])
    for _ in 0..<3 { controller.render(view) }; XCTAssertEqual(events,["remote"])
    let mode = try XCTUnwrap(controller.controllerSettings(proAvailable:false).first { $0.id == "mode" })
    XCTAssertTrue(mode.apply("wheel",fromComputer:false)); XCTAssertEqual(events,["remote","wheel"])
    XCTAssertTrue(mode.apply("wheel",fromComputer:false)); XCTAssertEqual(events,["remote","wheel"])
    XCTAssertTrue(mode.apply("flight",fromComputer:false)); XCTAssertEqual(events,["remote","wheel"],"Unlisted choices are not game events")
    controller.render(view); XCTAssertEqual(events,["remote","wheel","remote"])
    controller.session.ready = false; controller.session.ready = true
    controller.session.onFrame?("welcome",[:])
    controller.render(view); XCTAssertEqual(events,["remote","wheel","remote","remote"])
    controller.render(["kind":"gamepad","title":"Plane","modes":["flight","gamepad"]])
    XCTAssertEqual(events.last,"flight"); XCTAssertEqual(events.count,5)
    controller.render(["kind":"gamepad","title":"Plane","modes":["flight","gamepad"]])
    XCTAssertEqual(events.count,5)
    controller.render(["kind":"waiting","modes":["gamepad"]])
    controller.applyControllerSettings(["mode":"gamepad"]); XCTAssertEqual(events.count,5)
  }
  @MainActor func testExportFaceAndRecoveryMatrix() throws {
    let export = ProcessInfo.processInfo.environment["REMOTE_V3_SCREENSHOTS"] == "1"
    let directory = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("RemoteV3QA")
    if export { try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true) }
    let defaults = UserDefaults.standard, keys = ["remote.hand","remote.buttons","remote.stick"]
    let saved = keys.map { defaults.object(forKey:$0) }
    defer { for (key,value) in zip(keys,saved) { defaults.set(value,forKey:key) } }
    var history = RemoteMotionHistory()
    for index in 0...80 {
      let t = Double(index)/20
      history.append(RemoteMotion.Output(pointer:[0,0],motion:["orientation":[0,0,0,1],
        "gyro":[sin(t*2),cos(t*3),sin(t*4)],"accel":[sin(t*3)*0.2,cos(t*2)*0.3,sin(t*4)*0.4]],events:[],t:t*1000))
    }
    let last = try XCTUnwrap(history.samples.last)
    let sample = RemoteMotion.Output(pointer:[0,0],motion:["orientation":[0,0,0,1],"gyro":last.gyro,"accel":last.accel],events:[],t:last.t)
    func paint(_ view: UIView) {
      view.setNeedsLayout(); view.layoutIfNeeded(); view.setNeedsDisplay(); view.layer.displayIfNeeded()
      for child in view.subviews { paint(child) }
    }
    var manifest: [[String:Any]] = []
    for size in sizes { for hand in ["right","left"] { for paired in [false,true] {
      var sheetImages: [UIImage] = []
      for state in [RemoteMotionStatus.live,.off,.denied,.stale] { for page in RemoteMotionGlass.Page.allCases {
        RemoteSettings.hand = hand; RemoteSettings.buttons = 2; RemoteSettings.stick = false
        let remote = RemoteView(frame:CGRect(origin:.zero,size:size)); remote.testSafeAreaInsets = .zero
        remote.selectedPage = page
        remote.screen.player = paired ? "PLAYER · P1" : "PLAYER"
        if paired {
          remote.linkStatus = ControllerLinkStatus(state:.connected,roundTrip:12)
          remote.screen.connection = "LOCAL · 12 MS"
          remote.instruments = GamepadInstruments(["kind":"remote","instruments":["lcd":["RACKET DEMO","MOTION ON","SWING / FEED"]]])
          remote.configure(view:["buttons":[["id":"face.south","label":"Swing"],["id":"face.east","label":"Feed"]]])
        }
        if state == .live { remote.sample(sample,history:history) } else { remote.motionStatus = state }
        paint(remote)
        let lines = remote.motionGlass.paintedLines
        for line in lines {
          XCTAssertGreaterThanOrEqual(line.size,10)
          XCTAssertTrue(remote.motionGlass.bounds.insetBy(dx:7,dy:7).contains(line.rect),line.text)
          let font = Theme.pixel(line.size)
          XCTAssertLessThanOrEqual((line.text as NSString).size(withAttributes:[.font:font]).width,line.rect.width+0.5,line.text)
        }
        if paired {
          for text in ["LOCAL · 12 MS","RACKET DEMO","MOTION ON","SWING / FEED"] {
            XCTAssertTrue(remote.screen.paintedLines.contains { $0.text == text })
          }
        } else {
          XCTAssertTrue(remote.screen.paintedLines.contains { $0.text == "NO GAME CONNECTED" })
          XCTAssertTrue(remote.screen.paintedLines.contains { $0.text == "MENU → SCAN QR" })
        }
        let name = "\(Int(size.width))x\(Int(size.height))-\(hand)-\(paired ? "paired" : "unpaired")-\(state)-\(page).png"
        // The picture is only for the export; the checks above read what the screens painted.
        if export {
          let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
          let image = UIGraphicsImageRenderer(size:size,format:format).image { remote.layer.render(in:$0.cgContext) }
          try image.pngData()?.write(to:directory.appendingPathComponent(name)); sheetImages.append(image)
        }
        manifest.append(["file":name,"size":[Int(size.width),Int(size.height)],"hand":hand,"paired":paired,"state":state.rawValue,"page":page.rawValue+1])
      } }
      if export {
        let sheetSize = CGSize(width:size.width*3,height:(size.height+22)*4)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let sheet = UIGraphicsImageRenderer(size:sheetSize,format:format).image { context in
          UIColor.black.setFill(); context.fill(CGRect(origin:.zero,size:sheetSize))
          for (index,image) in sheetImages.enumerated() {
            let x = CGFloat(index%3)*size.width, y = CGFloat(index/3)*(size.height+22)
            let title = ["LIVE","OFF","BLOCKED","STOPPED"][index/3]+" · "+["PHONE","TURN SPEED","ACCELERATION"][index%3]
            (title as NSString).draw(at:CGPoint(x:x+8,y:y+3),withAttributes:[.font:UIFont.systemFont(ofSize:12),.foregroundColor:UIColor.white])
            image.draw(at:CGPoint(x:x,y:y+22))
          }
        }
        let name = "sheet-\(Int(size.width))x\(Int(size.height))-\(hand)-\(paired ? "paired" : "unpaired").png"
        try sheet.pngData()?.write(to:directory.appendingPathComponent(name))
      }
    } } }
    XCTAssertEqual(manifest.count,288)
    if export { try JSONSerialization.data(withJSONObject:manifest,options:[.prettyPrinted,.sortedKeys]).write(to:directory.appendingPathComponent("manifest.json")) }
  }
}
