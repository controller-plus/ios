import UIKit
import XCTest
@testable import ControllerPlus

final class LCDListTests: XCTestCase {
  @MainActor func testListWrapsAndPaintsPositionAndNumbers() {
    let screen = LCDScreen(frame:CGRect(x:0,y:0,width:460,height:290))
    let rows = (1...14).map { n in LCDMenu.Row(title:"Choice \(n)",value:{"On"},help:"Choose what feels right.") { _ in } }
    let menu = LCDMenu(title:"Settings",rows:rows,footer:"▲▼ MOVE   ◀▶ CHANGE   A OK   B BACK")
    screen.menu = menu
    screen.move(-1)
    XCTAssertEqual(menu.cursor,13)
    screen.move(1)
    XCTAssertEqual(menu.cursor,0)
    _ = UIGraphicsImageRenderer(size:screen.bounds.size).image { screen.layer.render(in:$0.cgContext) }
    XCTAssertTrue(screen.paintedLines.contains { $0.text == "SETTINGS 1/14" })
    XCTAssertTrue(screen.paintedLines.contains { $0.text.hasPrefix("1 ") })
    XCTAssertGreaterThanOrEqual((screen.accessibilityElements ?? []).count,4)
  }
  @MainActor func testEveryControllerMenuKeepsTheActiveView() {
    let old = ControllerMode.saved
    defer { ControllerMode.saved = old }
    for mode in ControllerMode.allCases {
      ControllerMode.saved = mode
      let c = GameViewController()
      c.loadViewIfNeeded()
      c.render(["kind":"gamepad","modes":[mode.rawValue]])
      let before = c.pad.mirror
      c.pad.onMenu?()
      XCTAssertNotNil(c.pad.screen.menu,"\(mode)")
      c.pad.screen.goBack()
      XCTAssertTrue(c.pad.mirror === before,"\(mode) must keep its view and local state")
      c.session.close()
    }
  }
}

extension LCDListTests {
  @MainActor func testSectionsTouchAccessibilityAndCaptureMatrix() throws {
    let oldMode=ControllerMode.saved, oldOrientation=Orientation.followsDevice
    defer { ControllerMode.saved=oldMode; Orientation.followsDevice=oldOrientation }
    let folder=FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("LCDListQA")
    if TestPictures.wanted { try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true) }
    let demos=try JSONSerialization.jsonObject(with:Data(contentsOf:Bundle.main.url(forResource:"surface-demos",withExtension:"json")!)) as! [String:[String:Any]]
    let keyboard:[String:Any] = ["kind":"surface","surface":["v":1,"id":"desktop/keyboard","root":["type":"column","children":[["type":"lcd","size":90,"title":"Keyboard","text":"Ready"],["type":"keyboard","charset":"text","language":"en"]]]]]
    for (shape,w,h) in [("small",667,375),("large",956,440),("tablet",1376,1032)] {
      for entry in ["classic","full","wheel","flight","remote","trackpad","keyboard","deck"] {
        for portrait in [false,true] where !portrait || shape=="tablet" || entry=="remote" {
          ControllerMode.saved=ControllerMode(rawValue:entry) ?? .gamepad
          PadStyle.saved=entry=="full" ? .full : .classic
          Orientation.followsDevice=shape=="tablet"
          let c=GameViewController();c.loadViewIfNeeded()
          let size=CGSize(width:portrait ? h:w,height:portrait ? w:h)
          c.view.frame=CGRect(origin:.zero,size:size)
          if entry=="keyboard" { c.render(keyboard) }
          else if entry=="deck" || entry=="trackpad" { c.render(demos[entry]!["view"] as! [String:Any]) }
          else { c.render(["kind":"gamepad","modes":[ControllerMode.saved.rawValue],"completeControls":entry=="full"]) }
          c.view.setNeedsLayout();c.view.layoutIfNeeded()
          func layout(_ v:UIView) { v.setNeedsLayout();v.layoutIfNeeded();v.setNeedsDisplay();v.layer.displayIfNeeded();v.subviews.forEach(layout) }
          func capture(_ suffix:String) throws {
            layout(c.view)
            // The pictures are for a person to look at (TEST_PICTURES=1).
            guard TestPictures.wanted else { return }
            let format=UIGraphicsImageRendererFormat();format.scale=2;format.opaque=true
            let image=UIGraphicsImageRenderer(size:size,format:format).image { ctx in UIColor.black.setFill();ctx.fill(CGRect(origin:.zero,size:size));c.view.layer.render(in:ctx.cgContext) }
            try image.pngData()!.write(to:folder.appendingPathComponent("\(shape)-\(entry)-\(portrait ? "portrait":"landscape")-\(suffix).png"))
          }
          if entry=="deck" { try capture("after") }
          let active=c.pad.mirror
          // All physical MENU keys use this same callback.
          c.pad.onMenu?();layout(c.view)
          let menu=try XCTUnwrap(c.pad.screen.menu)
          let sections=menu.rows.map(\.section).reduce(into:[String]()) { if $0.last != $1 { $0.append($1) } }
          // The ways in and out come first under no heading, then the sections.
          XCTAssertEqual(sections,["","PLAY","LOOK","FEEL","CONNECTION","ABOUT"].filter { sections.contains($0) })
          XCTAssertEqual(menu.rows.filter { $0.title=="Get Pro" || $0.title=="Pro is active" }.count,1)
          XCTAssertGreaterThanOrEqual(c.pad.screen.accessibilityElements?.count ?? 0,4,"\(shape) \(entry) \(portrait)")
          // The list opens on its Shape row (WEBSITE / APP sits above it), and its header says where.
          XCTAssertEqual(menu.rows[menu.cursor].title,"Shape")
          XCTAssertTrue(c.pad.screen.paintedLines.contains { $0.text.hasPrefix("MENU \(menu.cursor+1)/\(menu.rows.count)") })
          try capture("menu")
          // Spoken rows carry their number; first activation selects a different row.
          let elements=(c.pad.screen.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }
          XCTAssertTrue(elements.allSatisfy { $0.accessibilityLabel?.first?.isNumber==true })
          if elements.count>1 { let other=menu.cursor==0 ? 1:0;_=elements[other].accessibilityActivate();XCTAssertEqual(menu.cursor,other) }
          c.pad.screen.goBack();layout(c.view)
          XCTAssertTrue(c.pad.mirror === active,"Menu must keep \(entry)'s active view")
          c.session.close()
        }
      }
    }
  }
}

extension LCDListTests {
  @MainActor func testInitialOrientationRespectsTheSavedControllerAndTabletSetting() {
    let previous = ControllerMode.own, game = ControllerMode.game, follows = Orientation.followsDevice
    defer { ControllerMode.own = previous; ControllerMode.game = game; Orientation.followsDevice = follows }
    let phone = UITraitCollection(userInterfaceIdiom: .phone)
    let tablet = UITraitCollection(userInterfaceIdiom: .pad)
    for mode in [ControllerMode.gamepad, .wheel, .flight] {
      ControllerMode.saved = mode
      Orientation.followsDevice = true
      XCTAssertEqual(Orientation.initialMask(for: phone, device: .portrait), .landscape)
      XCTAssertEqual(Orientation.initialMask(for: tablet, device: .portrait), .all)
      Orientation.followsDevice = false
      XCTAssertEqual(Orientation.initialMask(for: tablet, device: .portrait), .landscape)
    }
    ControllerMode.saved = .remote
    XCTAssertEqual(Orientation.initialMask(for: phone, device: .portrait), .portrait)
    XCTAssertEqual(Orientation.initialMask(for: phone, device: .landscapeLeft), .landscape)
    XCTAssertEqual(Orientation.mask(for: phone), .allButUpsideDown)
    XCTAssertEqual(Orientation.initialMask(for: tablet, device: .portrait), .all)
  }

  @MainActor func testLaunchAndPracticeState() throws {
    let launch=try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey:"UILaunchScreen") as? [String:Any])
    XCTAssertEqual(launch["UIColorName"] as? String,"LaunchBlack")
    XCTAssertNil(launch["UIImageName"], "The first controller comes from the live view.")
    let phone = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey:"UISupportedInterfaceOrientations") as? [String])
    XCTAssertEqual(Set(phone), ["UIInterfaceOrientationLandscapeRight", "UIInterfaceOrientationLandscapeLeft"])
    XCTAssertNil(UIImage(named:"LaunchOutline"))
    let color=try XCTUnwrap(UIColor(named:"LaunchBlack"))
    var r:CGFloat=1,g:CGFloat=1,b:CGFloat=1,a:CGFloat=0
    color.getRed(&r,green:&g,blue:&b,alpha:&a)
    XCTAssertEqual(r,0);XCTAssertEqual(g,0);XCTAssertEqual(b,0);XCTAssertEqual(a,1)
    ControllerMode.saved = .gamepad
    let c=GameViewController();c.loadViewIfNeeded();defer { c.session.close() }
    // Practice is in the menu now, near the top, before a game is joined.
    c.pad.onMenu?()
    let practice=try XCTUnwrap(c.pad.screen.menu?.rows.first { $0.title=="Practice" })
    practice.action(1)
    let game=try XCTUnwrap(c.pad.screen.practice)
    c.pad.onMenu?();c.pad.screen.goBack()
    XCTAssertTrue(c.pad.screen.practice === game,"B must keep the same practice game")
  }
}

extension LCDListTests {
  func testMenuKeepsNavigationLettersAndRestoresGameLetters() {
    let game=["B","A","X1","Y1"]
    XCTAssertEqual(FaceLabels.letter(0,standard:true,custom:game),"B")
    XCTAssertEqual(FaceLabels.letter(0,standard:true,custom:game,menu:true),"A")
    XCTAssertEqual(FaceLabels.letter(1,standard:true,custom:game,menu:true),"B")
    XCTAssertEqual(FaceLabels.letter(0,standard:false,custom:game,menu:true),"B")
    XCTAssertEqual(FaceLabels.letter(0,standard:true,custom:game),"B")
  }
}
