import UIKit
import XCTest
@testable import ControllerPlus

extension LCDScreen {
  /// Opens one of the main menu's lists, as a press on its row does.
  @discardableResult func openList(_ title: String, file: StaticString = #filePath, line: UInt = #line) throws -> LCDMenu {
    try XCTUnwrap(menu?.rows.first { $0.title == title }, title, file: file, line: line).action(1)
    let list = try XCTUnwrap(menu, title, file: file, line: line)
    XCTAssertEqual(list.title, title, file: file, line: line)
    return list
  }
}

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
          // The first page: the ways in and out, Shape, and the four lists that hold the rest.
          let lists=["Controls","Look","Sound and vibration","Help and more"]
          XCTAssertTrue(menu.isMain); XCTAssertLessThanOrEqual(menu.rows.count,10)
          XCTAssertEqual(menu.rows.suffix(5).map(\.title),["Shape"]+lists)
          XCTAssertTrue(menu.rows.allSatisfy { $0.section.isEmpty })
          XCTAssertEqual(Set(menu.rows.map(\.title)).count,menu.rows.count)
          XCTAssertGreaterThanOrEqual(c.pad.screen.accessibilityElements?.count ?? 0,4,"\(shape) \(entry) \(portrait)")
          // The list opens on its Shape row (WEBSITE / APP sits above it), and its header says where.
          XCTAssertEqual(menu.rows[menu.cursor].title,"Shape")
          XCTAssertTrue(c.pad.screen.paintedLines.contains { $0.text.hasPrefix("MENU \(menu.cursor+1)/\(menu.rows.count)") })
          try capture("menu")
          // Spoken rows carry their number; first activation selects a different row.
          let elements=(c.pad.screen.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }
          XCTAssertTrue(elements.allSatisfy { $0.accessibilityLabel?.first?.isNumber==true })
          if elements.count>1 { let other=menu.cursor==0 ? 1:0;_=elements[other].accessibilityActivate();XCTAssertEqual(menu.cursor,other) }
          var held=[String]()
          for title in lists {
            let list=try c.pad.screen.openList(title)
            XCTAssertFalse(list.isMain); XCTAssertTrue((1...13).contains(list.rows.count),"\(shape) \(entry) \(title) \(list.rows.map(\.title))")
            held += list.rows.map(\.title)
            c.pad.screen.goBack()
            XCTAssertTrue(c.pad.screen.menu?.isMain ?? false); XCTAssertEqual(c.pad.screen.menu.map { $0.rows[$0.cursor].title },title,"BACK returns to the list's own row")
          }
          XCTAssertEqual(held.filter { $0=="Get Pro" || $0=="Pro is active" }.count,1)
          XCTAssertEqual(held.filter { $0=="Version" }.count,1)
          c.pad.screen.goBack();layout(c.view)
          XCTAssertTrue(c.pad.mirror === active,"Menu must keep \(entry)'s active view")
          c.session.close()
        }
      }
    }
  }
}

extension LCDListTests {
  /// In Arabic, Persian, Hebrew and Urdu a row reads from the right: its name there, its value at the left.
  @MainActor func testRowsReadFromTheLanguagesSide() throws {
    let language = L10n.choice; defer { L10n.choose(language) }
    for (tag, fromTheRight) in [("en", false), ("ar", true), ("he", true), ("de", false)] {
      XCTAssertTrue(L10n.choose(tag))
      let screen = LCDScreen(frame: CGRect(x: 0, y: 0, width: 460, height: 290))
      let swatches: () -> [UIColor] = { [.red, .green, .blue] }
      var colours = LCDMenu.Row(title: "Color", value: { "7" }) { _ in }
      colours.swatches = swatches
      screen.menu = LCDMenu(title: "Menu", rows: [LCDMenu.Row(title: "Practice") { _ in }, LCDMenu.Row(title: "Sound", value: { "5" }) { _ in }, colours], footer: "")
      _ = UIGraphicsImageRenderer(size: screen.bounds.size).image { screen.layer.render(in: $0.cgContext) }
      for (number, value) in [(1, tr("OPEN")), (2, "5"), (3, "7")] {
        let name = try XCTUnwrap(screen.paintedLines.first { $0.text.hasPrefix("\(number) ") }, "\(tag) \(number)").rect
        let shown = try XCTUnwrap(screen.paintedLines.first { $0.text == value }, "\(tag) \(value)").rect
        XCTAssertEqual(name.midX > shown.midX, fromTheRight, "\(tag) \(number)")
        if fromTheRight { XCTAssertGreaterThan(name.maxX, 430, "\(tag): the name starts at the right edge"); XCTAssertLessThan(shown.minX, 20, tag) }
      }
    }
    let line: [LCDPiece] = [.words("▲ MOVE   "), .key(.menu(.confirm)), .words("OK   "), .key(.menu(.back)), .words("BACK")]
    XCTAssertEqual(LCDPiece.mirrored(line), [.words("BACK"), .key(.menu(.back)), .words("   "), .words("OK"), .key(.menu(.confirm)), .words("   "), .words("▲ MOVE")])
  }
  /// The game puts up a waiting screen while the player is in the menu: the menu stays, and the wheel comes when it closes.
  @MainActor func testAWaitingGameLeavesAnOpenMenuAlone() throws {
    let old = ControllerMode.saved; defer { ControllerMode.saved = old }
    ControllerMode.saved = .wheel
    let c = GameViewController(); c.loadViewIfNeeded(); defer { c.session.close() }
    c.view.frame = CGRect(x: 0, y: 0, width: 844, height: 390)
    c.render(["kind": "surface", "surface": ["v": 1, "id": "cards/hand", "root": ["type": "button", "id": "play", "label": "Play"]]])
    c.pad.onMenu?()
    XCTAssertNotNil(c.pad.screen.menu); XCTAssertNotNil(c.pad.window ?? c.pad.superview)
    c.render(["kind": "waiting", "title": "Card game"])
    XCTAssertNotNil(c.pad.screen.menu); XCTAssertNotNil(c.pad.superview, "the menu stays on the screen")
    c.pad.screen.goBack()
    XCTAssertNil(c.pad.screen.menu); XCTAssertNil(c.pad.superview, "the wheel takes the menu's place")
  }
  @MainActor func testChoosingTheRemoteOpensItsPracticeShelf() throws {
    let old = ControllerMode.saved; defer { ControllerMode.saved = old }
    ControllerMode.saved = .gamepad
    let c = GameViewController(); c.loadViewIfNeeded(); defer { c.session.close() }
    c.view.frame = CGRect(x: 0, y: 0, width: 844, height: 390)
    func open() throws -> LCDMenu { c.pad.onMenu?(); return try XCTUnwrap(c.pad.screen.menu) }
    XCTAssertTrue(c.pad.practiceKey.accessibilityActivate())
    XCTAssertNotNil(c.pad.screen.practice)
    XCTAssertFalse(try open().rows.contains { $0.title.lowercased().contains("practice") }, "PRACTICE and BACK are keys, not rows")
    ControllerMode.saved = .remote; c.pad.screen.goBack()
    let remote = try XCTUnwrap(c.pad.mirror as? RemoteView)
    XCTAssertEqual(remote.screen.practice?.mode, .remote)
    XCTAssertEqual(remote.screen.practice?.size, CGSize(width: 160, height: 144))
    XCTAssertNil(c.pad.screen.practice)
    func key(_ view: UIView) -> UIControl? {
      if let k = view as? UIControl, k.accessibilityIdentifier == "remote-view" { return k }
      return view.subviews.lazy.compactMap(key).first
    }
    let back = try XCTUnwrap(key(remote))
    XCTAssertEqual(back.accessibilityLabel, "Back")
    back.sendActions(for: .touchUpInside)
    XCTAssertNil(remote.screen.practice)
    XCTAssertEqual(remote.screen.prompt?.title, "Scan QR code")
  }
  /// Forgetting the computer the phone is on goes home. Forgetting another one leaves the game alone.
  @MainActor func testForgettingTheConnectedComputerGoesHome() throws {
    let old = ControllerMode.saved; ControllerMode.saved = .gamepad
    let ids = [UUID().uuidString, UUID().uuidString]
    defer { ControllerMode.saved = old; ids.forEach(ComputerStore.remove) }
    for (n, id) in ids.enumerated() {
      ComputerStore.save(RememberedComputer(id: id, name: "Desk \(n)", os: "macOS", host: "127.0.0.1", port: 49639, path: "/ws", fingerprint: PinFixtures.leafPin, origin: "http://127.0.0.1:49639", lastUsed: Date()), secret: String(repeating: "s", count: 43))
    }
    let c = GameViewController(); c.loadViewIfNeeded(); defer { c.session.close() }
    c.view.frame = CGRect(x: 0, y: 0, width: 844, height: 390)
    let here = try XCTUnwrap(ComputerStore.all().first { $0.id == ids[0] })
    try c.session.connect(to: here, name: "Player")
    c.render(["kind": "gamepad"])
    func forget(_ name: String) throws {
      c.pad.onMenu?()
      try c.pad.screen.openList("Help and more")
      try XCTUnwrap(c.pad.screen.menu?.rows.first { $0.title == "My computers" }).action(1)
      try XCTUnwrap(c.pad.screen.menu?.rows.first { $0.title == name }).action(1)
      try XCTUnwrap(c.pad.screen.menu?.rows.first { $0.title == "Forget" }).action(1)
    }
    try forget("Desk 1")
    XCTAssertFalse(c.session.closed); XCTAssertFalse(c.pad.attract, "still on the computer")
    XCTAssertEqual(c.pad.screen.menu?.title, "My computers")
    while c.pad.screen.menu != nil { c.pad.screen.goBack() }
    try forget("Desk 0")
    XCTAssertTrue(c.session.closed)
    XCTAssertNotNil(c.pad.screen.menu, "with the list of computers still open")
    while c.pad.screen.menu != nil { c.pad.screen.goBack() }
    XCTAssertTrue(c.pad.attract, "the home screen")
    c.pad.onMenu?()
    XCTAssertFalse(try XCTUnwrap(c.pad.screen.menu).rows.contains { $0.title.hasPrefix("Disconnect") })
  }
  /// Two codes in the camera's view: ours is the one that counts.
  @MainActor func testTheScannerPicksOurCodeOutOfSeveral() {
    let ours = "https://game.example/play#v=1&room=ABCD12&token=" + String(repeating: "a", count: 43)
    XCTAssertNotNil(try? Pairing(ours))
    XCTAssertEqual(QRScanner.chosen(["https://example.com/menu", ours]), ours)
    XCTAssertEqual(QRScanner.chosen(["https://example.com/menu"]), "https://example.com/menu")
    XCTAssertNil(QRScanner.chosen([]))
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
    XCTAssertTrue(c.pad.practiceKey.accessibilityActivate())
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
