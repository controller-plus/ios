import UIKit
import XCTest
@testable import ControllerPlus

/// 11 November 2026, from the owner's own phone: the drawn phone's screen went black when the
/// phone leaned, no CENTERED notice was ever seen, and the Get Pro key vanished from Settings
/// after changing Remote to Gamepad.
final class RemoteCentredTests: XCTestCase {
  private struct Pixels {
    let data: [UInt8], width: Int, height: Int
    func at(_ p: CGPoint) -> (r: Int, g: Int, b: Int) {
      let x = max(0,min(width-1,Int(p.x.rounded()))), y = max(0,min(height-1,Int(p.y.rounded()))), i = (y*width+x)*4
      return (Int(data[i]),Int(data[i+1]),Int(data[i+2]))
    }
  }
  private func pixels(_ image: UIImage) -> Pixels {
    let cg = image.cgImage!, w = cg.width, h = cg.height
    var data = [UInt8](repeating:0,count:w*h*4)
    let ctx = CGContext(data:&data,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),
      bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(cg,in:CGRect(x:0,y:0,width:w,height:h))
    return Pixels(data:data,width:w,height:h)
  }
  @MainActor private func draw(_ view: UIView) -> Pixels {
    view.setNeedsLayout(); view.layoutIfNeeded()
    let format = UIGraphicsImageRendererFormat(); format.scale = 1
    return pixels(UIGraphicsImageRenderer(size:view.bounds.size,format:format).image { _ in view.draw(view.bounds) })
  }
  private func output(_ q: [Double]) -> RemoteMotion.Output {
    RemoteMotion.Output(pointer:[0,0],motion:["orientation":q,"gyro":[0,0,0],"accel":[0,0,0]],events:[],t:0)
  }
  /// 400 repeatable orientations spread over every way a phone can be held.
  private var orientations: [[Double]] {
    var seed: UInt64 = 0x9E3779B97F4A7C15
    func next() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11)/Double(1 << 53)*2-1 }
    var out: [[Double]] = []
    while out.count < 400 {
      let q = [next(),next(),next(),next()], n = sqrt(q.reduce(0) { $0+$1*$1 })
      if n > 0.2 && n <= 1 { out.append(q.map { $0/n }) }
    }
    return out
  }

  // MARK: The drawn phone

  @MainActor func testTheDrawnPhoneShowsItsScreenWheneverItsFrontFacesTheCamera() {
    let glass = RemoteMotionGlass(frame:CGRect(x:0,y:0,width:370,height:260))
    let inner = glass.bounds.insetBy(dx:7,dy:7)
    var fronts = 0, backs = 0
    for q in orientations {
      let facing = RemoteMotionGlass.project([0,0,1],orientation:q).depth
      guard abs(facing) > 0.3 else { continue }
      glass.sample(output(q)); let image = draw(glass)
      let g = RemoteMotionGlass.phoneGeometry(in:inner,orientation:q)
      // Two spots on the screen, clear of the X and Y axis lines; the Z line can cross one at most.
      let lit = [[0.2,-0.42,0.078],[-0.2,-0.42,0.078]].filter { spot in
        let v = RemoteMotionGlass.project(spot,orientation:q)
        let c = image.at(CGPoint(x:g.center.x+CGFloat(v.x)*g.scale,y:g.center.y+CGFloat(v.y)*g.scale))
        return c.r > 205 && c.g > 218
      }.count
      if facing > 0 { fronts += 1; XCTAssertGreaterThanOrEqual(lit,1,"the screen is drawn when the front faces the camera: \(q)") }
      else { backs += 1; XCTAssertEqual(lit,0,"the back shows no screen: \(q)") }
      XCTAssertEqual(RemoteMotionGlass.visibleSides(orientation:q).contains(RemoteMotionGlass.front),facing > 0)
    }
    XCTAssertGreaterThan(fronts,80); XCTAssertGreaterThan(backs,80)
  }
  func testNeverMoreThanThreeSidesAndNeverBothOfAPair() {
    for q in orientations {
      let sides = RemoteMotionGlass.visibleSides(orientation:q)
      XCTAssertLessThanOrEqual(sides.count,3); XCTAssertGreaterThanOrEqual(sides.count,1)
      for (a,b) in [(0,5),(1,3),(2,4)] { XCTAssertFalse(sides.contains(a) && sides.contains(b)) }
    }
  }

  // MARK: A line-up

  /// A game lining the gun up sends the spot of its screen to aim at (aimAt): with motion on, the
  /// glass shows a person aiming the phone at it, whatever page it was on; without motion it keeps
  /// saying how to turn motion on.
  @MainActor func testALineUpShowsAPersonAimingAtTheTargetInsteadOfThePage() {
    let glass = RemoteMotionGlass(frame:CGRect(x:0,y:0,width:370,height:260))
    glass.sample(output([0.7071067811865475,0,0,0.7071067811865476])); glass.page = .rotation
    glass.aimAt = [0.1, 0.14]; _ = draw(glass)
    let words = glass.paintedLines.map(\.text)
    XCTAssertTrue(glass.showsLineup)
    XCTAssertTrue(words.contains("AIM AT THE TV") && words.contains("SHOOT IT HOW YOU'LL PLAY"), "\(words)")
    XCTAssertTrue(words.contains("FROM THE HIP") || words.contains("OR LIKE A GUN"), "\(words)")
    XCTAssertFalse(words.contains(RemoteMotionGlass.Page.rotation.title))
    glass.aimAt = nil; _ = draw(glass)
    XCTAssertTrue(glass.paintedLines.map(\.text).contains(RemoteMotionGlass.Page.rotation.title))
    let off = RemoteMotionGlass(frame:CGRect(x:0,y:0,width:370,height:260)); off.status = .off; off.aimAt = [0.5, 0.5]; _ = draw(off)
    XCTAssertFalse(off.showsLineup); XCTAssertFalse(off.paintedLines.map(\.text).contains("AIM AT THE TV"))
  }

  // MARK: CENTERED

  private let held = [0.7071067811865475,0,0,0.7071067811865476]   // the shared "ready" pose
  @MainActor func testCenteredIsAnInvertedPlateOnEveryPageOfTheBigLCD() throws {
    for width: CGFloat in [212,280,370] { for page in RemoteMotionGlass.Page.allCases {
      let glass = RemoteMotionGlass(frame:CGRect(x:0,y:0,width:width,height:200)); glass.page = page
      glass.sample(output(held)); glass.centre = RemoteCentre.evaluate(output(held).motion)
      XCTAssertTrue(glass.showsCentred)
      let image = draw(glass)
      let line = try XCTUnwrap(glass.paintedLines.first { $0.text == "CENTERED" },"\(page) at \(width)")
      let plate = try XCTUnwrap(glass.paintedTag)
      XCTAssertTrue(glass.bounds.insetBy(dx:7,dy:7).contains(plate),"the plate stays on the glass: \(plate)")
      let corner = image.at(CGPoint(x:plate.minX+2,y:plate.minY+2))
      XCTAssertLessThan(corner.r+corner.g+corner.b,200,"the plate is solid ink")
      for other in glass.paintedLines where other.text != line.text && ["1/3","2/3","3/3",page.title].contains(other.text) {
        // A line's box can be wider than its ink; compare with the ink itself.
        let font = Theme.pixel(other.size,bold:other.text == page.title)
        let wide = (other.text as NSString).size(withAttributes:[.font:font]).width
        let ink = CGRect(x:other.alignment == .right ? other.rect.maxX-wide : other.rect.minX,y:other.rect.minY,width:wide,height:other.rect.height)
        XCTAssertFalse(ink.intersects(plate),"CENTERED covers \(other.text) on \(page) at \(width)")
      }
      XCTAssertEqual(glass.paintedLines.contains { $0.text == "−4s → NOW" },false,"the plate takes the time legend's place")
      XCTAssertTrue(glass.accessibilityValue?.hasSuffix("; centered") == true)
      glass.centre = RemoteCentreResult(); _ = draw(glass)
      XCTAssertFalse(glass.paintedLines.contains { $0.text == "CENTERED" }); XCTAssertNil(glass.paintedTag)
    } }
  }
  @MainActor func testTheFooterSaysHowToFindTheCentreAndEveryLineFits() {
    let glass = RemoteMotionGlass(frame:CGRect(x:0,y:0,width:212,height:200)); glass.sample(output(held))
    var tilted = RemoteCentreResult(); tilted.tiltOff = 40; tilted.headingOff = 0
    glass.centre = tilted; _ = draw(glass)
    XCTAssertTrue(glass.paintedLines.contains { $0.text == "HOLD UPRIGHT TO CENTER" })
    var turned = RemoteCentreResult(); turned.tiltOff = 5; turned.headingOff = 30
    glass.centre = turned; _ = draw(glass)
    XCTAssertTrue(glass.paintedLines.contains { $0.text == "← TURN, OR TAP CENTER" })
    turned.headingOff = -30; glass.centre = turned; _ = draw(glass)
    XCTAssertTrue(glass.paintedLines.contains { $0.text == "TURN, OR TAP CENTER →" })
    // Between the two limits the footer keeps what it said (no flutter at an edge).
    turned.tiltOff = 15; glass.centre = turned; XCTAssertEqual(glass.centreCue,.turnRight)
    turned.tiltOff = 19; glass.centre = turned; XCTAssertEqual(glass.centreCue,.upright)
    turned.tiltOff = 15; glass.centre = turned; XCTAssertEqual(glass.centreCue,.upright)
    for cue in [RemoteMotionGlass.CentreCue.centred,.turnLeft,.turnRight,.upright] {
      // CENTERED is a bold plate with a margin; the hints are the footer's ordinary ten-point line.
      let plate = cue == .centred
      let wide = (cue.text as NSString).size(withAttributes:[.font:Theme.pixel(plate ? 11 : 10,bold:plate)]).width+(plate ? 18 : 0)
      XCTAssertLessThanOrEqual(wide,212-22,"\(cue.text) fits the narrowest Remote")
    }
  }
  @MainActor func testNoCenteredInTheGuidePreviewOrWithoutLiveMotion() {
    let glass = RemoteMotionGlass(frame:CGRect(x:0,y:0,width:280,height:200))
    glass.sample(output(held)); glass.centre = RemoteCentre.evaluate(output(held).motion)
    glass.isDemonstration = true; _ = draw(glass)
    XCTAssertFalse(glass.paintedLines.contains { $0.text == "CENTERED" })
    glass.isDemonstration = false; glass.status = .stale; _ = draw(glass)
    XCTAssertFalse(glass.showsCentred); XCTAssertEqual(glass.centreCue,.upright)
  }
  @MainActor func testTheRemoteLightsBothLCDsFromOneSampleWithOrWithoutAGame() throws {
    let remote = RemoteView(frame:CGRect(x:0,y:0,width:390,height:844)); remote.layoutIfNeeded()
    remote.sample(output(held))
    XCTAssertTrue(remote.motionGlass.showsCentred,"no game is connected and it still says CENTERED")
    XCTAssertTrue(remote.screen.centre.centred)
    remote.sample(output([0,0,0,1]))                       // lying flat
    XCTAssertFalse(remote.motionGlass.showsCentred); XCTAssertEqual(remote.motionGlass.centreCue,.upright)
    let screen = LCDScreen(frame:CGRect(x:0,y:0,width:300,height:96)); screen.remoteStatus = true
    screen.player = "PLAYER · P1"; screen.linkStatus = ControllerLinkStatus(state:.connected)
    screen.centre = RemoteCentre.evaluate(output(held).motion); _ = draw(screen)
    XCTAssertTrue(screen.paintedLines.contains { $0.text == "CENTERED" })
  }

  // MARK: Get Pro on the settings console, before and after a turn

  /// Pixels of the key's own gold (nothing else on the console is gold), in the top left of the
  /// console or anywhere on it.
  @MainActor private func proGold(_ pad: ControllerPad, anywhere: Bool = false) -> Int {
    pad.setNeedsLayout(); pad.layoutIfNeeded()
    func display(_ layer: CALayer) { layer.displayIfNeeded(); layer.sublayers?.forEach(display) }
    display(pad.layer)
    let format = UIGraphicsImageRendererFormat(); format.scale = 1
    let image = pixels(UIGraphicsImageRenderer(size:pad.bounds.size,format:format).image { pad.layer.render(in:$0.cgContext) })
    var count = 0
    let share = anywhere ? 1.0 : 0.4
    for y in 0..<Int(Double(image.height)*share) { for x in 0..<Int(Double(image.width)*share) {
      let c = image.at(CGPoint(x:x,y:y))
      // The key's face runs #fff1a8 to #ffa000: full red, strong green, little blue. The glow
      // alone is the same gold at 35% over grey plastic, which is far paler.
      if c.r > 240 && c.g > 150 && c.g < 245 && c.b < 120 && c.r-c.b > 130 { count += 1 }
    } }
    return count
  }
  /// The upright Remote's settings console has its own Get Pro key (under the screen), and
  /// turning the phone moves it to the landscape console's corner with nothing left behind.
  @MainActor func testGetProIsDrawnOnBothConsolesAndFollowsATurn() throws {
    let saved = ControllerMode.saved; defer { ControllerMode.saved = saved }
    ControllerMode.saved = .gamepad
    let fresh = ControllerPad(frame:CGRect(x:0,y:0,width:844,height:390)); fresh.console = true
    let expected = proGold(fresh)
    XCTAssertGreaterThan(expected,1500,"a console built in landscape shows the gold key")
    ControllerMode.saved = .remote
    let pad = ControllerPad(frame:CGRect(x:0,y:0,width:390,height:844)); pad.console = true
    let key = try XCTUnwrap({ pad.layoutIfNeeded(); return pad.layout.proKey }(),"the portrait Remote console has its key")
    XCTAssertEqual(key.x,195,accuracy:0.5,"centred under the screen")
    XCTAssertGreaterThan(key.y,pad.layout.lcd.maxY,"below the settings screen")
    let upright = proGold(pad,anywhere:true)
    XCTAssertGreaterThan(upright,1500,"the upright console shows the gold key")
    XCTAssertLessThan(proGold(pad),expected/4,"not in the top left corner")
    ControllerMode.saved = .gamepad
    pad.frame = CGRect(x:0,y:0,width:844,height:390)
    XCTAssertNotNil({ pad.layoutIfNeeded(); return pad.layout.proKey }())
    XCTAssertEqual(Double(proGold(pad)),Double(expected),accuracy:Double(expected)*0.05,"turned to landscape it is the same key")
    XCTAssertEqual(Double(proGold(pad,anywhere:true)),Double(proGold(fresh,anywhere:true)),accuracy:Double(expected)*0.05,"and no second key is left under the screen")
    // And back again: the key under the screen, none left in the corner.
    ControllerMode.saved = .remote
    pad.frame = CGRect(x:0,y:0,width:390,height:844)
    XCTAssertEqual(Double(proGold(pad,anywhere:true)),Double(upright),accuracy:Double(upright)*0.05,"back upright, the key is under the screen again")
    XCTAssertLessThan(proGold(pad),expected/4,"and nothing of it is left in the corner")
  }
}
