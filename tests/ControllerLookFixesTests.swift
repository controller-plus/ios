import UIKit
import XCTest
@testable import ControllerPlus

final class ControllerLookFixesTests: XCTestCase {
  private let sizes = [CGSize(width:320,height:568),CGSize(width:375,height:667),CGSize(width:402,height:874),CGSize(width:440,height:956),CGSize(width:834,height:1210)]
  private func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0]+descendants($0) } }

  @MainActor func testGuideDocumentsAndPhysicalKeysFitAllSizesAndBothOrientations() {
    for portrait in sizes { for size in [portrait,CGSize(width:portrait.height,height:portrait.width)] { for count in [0,1,3,4] {
      let safe = size.width > size.height ? UIEdgeInsets(top:0,left:59,bottom:21,right:59) : UIEdgeInsets(top:portrait.height < 700 ? 20 : 59,left:0,bottom:portrait.height < 700 ? 0 : 34,right:0)
      let l = GuidePanelLayout(size:size,safe:safe,actions:count)
      let parts = [l.header,l.preview,l.document,l.up,l.down]+l.navigation+l.actions
      for (i,rect) in parts.enumerated() {
        XCTAssertTrue(l.shell.contains(rect),"\(size), \(count): \(rect) outside shell")
        XCTAssertGreaterThanOrEqual(rect.width,44); XCTAssertGreaterThanOrEqual(rect.height,44)
        for other in parts.dropFirst(i+1) { XCTAssertFalse(rect.intersects(other),"\(size), \(count): \(rect) / \(other)") }
      }
    } } }
  }
  @MainActor func testFirstSixGuidePagesContainNoProseOutsideLCDs() throws {
    let guide = AppGuide(pro:false,scan:true)
    guide.frame = CGRect(x:0,y:0,width:667,height:375); guide.layoutIfNeeded()
    let pages = descendants(guide).compactMap { $0 as? GuideLCDPage }
    XCTAssertEqual(pages.count,7)
    for page in pages.prefix(6) {
      page.layoutIfNeeded()
      XCTAssertFalse(page.hardwareOnly); XCTAssertFalse(page.header.text.isEmpty); XCTAssertFalse(page.document.text.isEmpty)
      XCTAssertTrue(page.document.showsPosition)
      let keys = page.subviews.compactMap { $0 as? KeyButton }
      XCTAssertTrue(["guide-up","guide-down","guide-previous","guide-next","guide-close"].allSatisfy { id in keys.contains { $0.accessibilityIdentifier == id } })
      for label in descendants(page).compactMap({ $0 as? UILabel }) where !(label.text ?? "").isEmpty {
        var parent = label.superview, housed = false
        while let view = parent, view !== page {
          if view is InsetLCD || view is KeyButton || view === page.visual { housed = true; break }
          parent = view.superview
        }
        XCTAssertTrue(housed,"Guide text outside its LCD or key: \(label.text ?? "")")
      }
    }
    let modes = pages[1]
    XCTAssertEqual(modes.header.text,"Four controller modes.")
    XCTAssertTrue(modes.document.text.contains("REMOTE"))
    let remote = try XCTUnwrap(modes.actions.first { $0.accessibilityIdentifier == "guide-mode-remote" })
    remote.sendActions(for:.touchUpInside); modes.layoutIfNeeded()
    XCTAssertTrue(remote.accessibilityTraits.contains(.selected))
    let preview = try XCTUnwrap(descendants(modes.visual).compactMap { $0 as? RemoteView }.first)
    XCTAssertTrue(preview.motionGlass.isDemonstration)
    XCTAssertNotNil(preview.motionGlass.orientation)
    XCTAssertTrue(preview.motionGlass.history.samples.isEmpty)
    XCTAssertEqual(preview.motionGlass.accessibilityValue,"Rotation preview; sensors off")
    XCTAssertFalse(pages[0].subviews.compactMap { $0 as? UIPageControl }.contains { !$0.isHidden })
  }
  @MainActor func testPairingFallbackOpensTheCodePanelBeforeAskingOrJoining() {
    let bay = PairingBay(screen:LCDScreen())
    var opened = 0; bay.onEnterCode = { opened += 1 }
    bay.show(.code)
    XCTAssertEqual(opened,1); XCTAssertEqual(bay.mode,.pair)
    let panel = JoinCodeController()
    var asked = 0, joins = 0
    panel.lookup = { _ in await MainActor.run { asked += 1 }; return .notFound }; panel.onJoin = { _ in joins += 1 }
    panel.loadViewIfNeeded()
    XCTAssertEqual(panel.cells.code,""); XCTAssertFalse(panel.join.isEnabled)
    XCTAssertEqual(asked,0); XCTAssertEqual(joins,0)
  }
  @MainActor func testEditingPanelLCDKeysAndKeyboardStaySeparateInBothOrientations() {
    for portrait in sizes { for size in [portrait,CGSize(width:portrait.height,height:portrait.width)] {
      let safe = size.width > size.height ? UIEdgeInsets(top:0,left:59,bottom:21,right:59) : UIEdgeInsets(top:portrait.height < 700 ? 20 : 59,left:0,bottom:portrait.height < 700 ? 0 : 34,right:0)
      let l = SupportPanelLayout(size:size,safe:safe,actions:2,editing:true)
      let parts = [l.header,l.document,l.keyboard,l.up,l.down]+l.keys
      for (i,rect) in parts.enumerated() {
        XCTAssertTrue(l.shell.contains(rect),"\(size): \(rect)")
        XCTAssertGreaterThanOrEqual(rect.width,44); XCTAssertGreaterThanOrEqual(rect.height,44)
        for other in parts.dropFirst(i+1) { XCTAssertFalse(rect.intersects(other),"\(size): \(rect) / \(other)") }
      }
    } }
  }
  @MainActor func testBundledKeyboardLettersFitTheirKeysOnSmallPhones() {
    for size in [CGSize(width:320,height:568),CGSize(width:375,height:667),CGSize(width:568,height:320),CGSize(width:667,height:375)] {
      let panel = JoinNameController(); panel.loadViewIfNeeded()
      panel.view.frame = CGRect(origin:.zero,size:size); panel.view.setNeedsLayout(); panel.view.layoutIfNeeded()
      panel.viewDidLayoutSubviews()
      panel.keyboard.layoutIfNeeded()
      let keys = descendants(panel.keyboard).compactMap { $0 as? KeyButton }
      XCTAssertGreaterThan(keys.count,26)
      for key in keys {
        key.layoutIfNeeded()
        let text = key.title.text ?? "", width = key.title.intrinsicContentSize.width
        let minimum = text.count == 1 ? width : width*key.title.minimumScaleFactor
        XCTAssertGreaterThanOrEqual(key.title.bounds.width,minimum,"\(size) clips \(text)")
        XCTAssertGreaterThanOrEqual(key.title.bounds.height,key.title.font.lineHeight)
      }
    }
  }
  @MainActor func testRemoteCenterAndMotionStayAvailableAcrossPairingStates() throws {
    let defaults = UserDefaults.standard, names = ["remote.hand","remote.stick","remote.buttons"]
    let saved = names.map { defaults.object(forKey:$0) }
    defer { for (name,value) in zip(names,saved) { defaults.set(value,forKey:name) } }
    for portrait in sizes { for size in [portrait,CGSize(width:portrait.height,height:portrait.width)] { for hand in ["left","right"] { for stick in [false,true] { for buttons in [1,2] {
      RemoteSettings.hand = hand; RemoteSettings.stick = stick; RemoteSettings.buttons = buttons
      let remote = RemoteView(frame:CGRect(origin:.zero,size:size))
      remote.configure(view:["hand":hand,"stick":stick,"buttons":(0..<buttons).map { ["id":$0 == 0 ? "face.south" : "face.east","label":$0 == 0 ? "Swing" : "Lob"] }])
      remote.layoutIfNeeded()
      XCTAssertEqual(remote.hand,hand); XCTAssertEqual(remote.buttonCount,buttons); XCTAssertEqual(remote.hasStick,stick)
      let key = try XCTUnwrap(descendants(remote).compactMap { $0 as? KeyButton }.first { $0.accessibilityIdentifier == "remote-center" })
      let motion = try XCTUnwrap(descendants(remote).compactMap { $0 as? KeyButton }.first { $0.accessibilityIdentifier == "remote-motion" })
      let parts = remote.subviews.map(\.frame), center = key.frame, scanFrame = motion.frame
      remote.scansOnSelect = true
      XCTAssertEqual(key.title.text,"CENTER")
      remote.disconnects = true; remote.layoutIfNeeded(); motion.layoutIfNeeded()
      XCTAssertEqual(key.title.text,"CENTER"); XCTAssertEqual(key.accessibilityIdentifier,"remote-center")
      XCTAssertEqual(motion.title.text,"MOTION"); XCTAssertEqual(motion.accessibilityIdentifier,"remote-motion")
      XCTAssertEqual(key.frame,center); XCTAssertEqual(motion.frame,scanFrame); XCTAssertEqual(remote.subviews.map(\.frame),parts)
      XCTAssertTrue(motion.title.adjustsFontSizeToFitWidth); XCTAssertGreaterThan(motion.title.bounds.width,0)
      remote.disconnects = false; remote.layoutIfNeeded()
      XCTAssertEqual(motion.title.text,"MOTION"); XCTAssertEqual(key.title.text,"CENTER")
      XCTAssertEqual(remote.subviews.map(\.frame),parts)
    } } } } }
  }
}

/// A press's light (Kaan, 21 Dec 2026: "the effects should radiate from under the buttons - over
/// the controller - ... includin the buttonpad"): over the wells and the button pad, under every
/// cap and the screen, inside the controller's outline.
final class PressLightTests: XCTestCase {
  @MainActor private func pad(_ finish: String, complete: Bool = false, pixels: PixelFX = .off) -> ControllerPad {
    let p = ControllerPad(frame: CGRect(x: 0, y: 0, width: 874, height: 402))
    p.look = .matched(finish); p.completeControls = complete; p.pixelFX = pixels
    p.animation = true; p.refreshLayout(); p.layoutIfNeeded()
    return p
  }
  @MainActor func testThePressLightSitsOverTheFittingsAndUnderEveryCapAndTheScreen() {
    for complete in [false, true] {
      let probe = pad("flamingo", complete: complete).pressLightProbe
      XCTAssertLessThan(probe.fittings, probe.light, "The light covers the wells and the button pad")
      XCTAssertFalse(probe.caps.isEmpty)
      for z in probe.caps { XCTAssertLessThan(probe.light, z, "Every cap stays on top of a press's light") }
      XCTAssertLessThan(probe.caps.max()!, probe.screen, "The screen stays on top of everything")
      XCTAssertEqual([PadStack.fittings, PadStack.pressLight, PadStack.caps, PadStack.screen], [PadStack.fittings, PadStack.pressLight, PadStack.caps, PadStack.screen].sorted())
    }
  }
  @MainActor func testEveryPressPutsItsLightInThePressLayerNotUnderTheFittings() {
    for finish in ["flamingo", "chrome", "neon", "afterglow", "crystal"] {
      let p = pad(finish, complete: true, pixels: .coins)
      p.showPressed([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 15])
      let probe = p.pressLightProbe
      XCTAssertGreaterThan(probe.pressed, 0, "\(finish): the presses lit the press layer")
      XCTAssertEqual(probe.underFittings, 0, "\(finish): nothing a press throws is left under the fittings")
    }
  }
  /// The wheel and the flight stick: a key's bits come out over the deck and the pedals, under
  /// the keys, the glass and the screen.
  @MainActor func testTheSurfacesPutAPressOverTheDeckAndUnderTheKeys() {
    let surfaces: [DrawnSurface] = [WheelView(frame: CGRect(x: 0, y: 0, width: 874, height: 402)), FlightView(frame: CGRect(x: 0, y: 0, width: 874, height: 402))]
    for v in surfaces {
      v.theme = PadTheme.all.first { $0.id == "flamingo" }!; v.effects = true; v.pixelFX = .stars; v.layoutIfNeeded()
      let z = v.pressLight.zPosition
      XCTAssertTrue(v.parts.contains { $0.zPosition < z && $0.zPosition >= 1 }, "\(type(of: v)): the deck sits under a press")
      for key in v.parts where key.zPosition >= 3 { XCTAssertLessThan(z, key.zPosition) }
      XCTAssertLessThan(z, v.screen.layer.zPosition)
      guard let key = v.parts.first(where: { $0.zPosition == 3 }) else { return XCTFail("\(type(of: v)) has keys") }
      v.pixelBurst(key, color: .white)
      XCTAssertGreaterThan(v.pressLight.sublayers?.count ?? 0, 0, "\(type(of: v)): the bits are in the press layer")
      XCTAssertEqual(v.fx.sublayers?.filter { $0.animation(forKey: "burst") != nil }.count ?? 0, 0, "\(type(of: v)): none under the deck")
    }
  }
  @MainActor func testThePressLightStaysInsideTheController() {
    let p = pad("flamingo", complete: true)
    guard let outline = p.pressLightProbe.outline else { return XCTFail("The press light has the controller's outline as its mask") }
    let box = outline.boundingBoxOfPath
    XCTAssertFalse(outline.contains(CGPoint(x: 1, y: 1)), "Nothing lands on the black screen round the controller")
    XCTAssertTrue(outline.contains(CGPoint(x: box.midX, y: box.midY)))
    XCTAssertLessThanOrEqual(box.maxX, p.bounds.maxX + 0.5)
    // Where a flap runs behind the shell the light is the shell's, and past the shell the flap's:
    // the mask is their union, with no hole where two outlines that wind apart overlap.
    let parts = p.pressLightProbe.parts, body = parts[0], flaps = parts.dropFirst()
    XCTAssertGreaterThan(flaps.count, 0, "The complete pad has flaps")
    var behind: CGPoint?, past: CGPoint?
    for y in stride(from: CGFloat(1), to: p.bounds.height, by: 2) { for x in stride(from: CGFloat(1), to: p.bounds.width, by: 2) {
      let at = CGPoint(x: x, y: y)
      guard flaps.contains(where: { $0.contains(at) }) else { continue }
      if body.contains(at) { behind = behind ?? at } else { past = past ?? at }
    } }
    guard let behind, let past else { return XCTFail("A flap both runs behind the shell and shows past it") }
    XCTAssertTrue(outline.contains(behind), "Lit where a flap runs behind the shell: \(behind)")
    XCTAssertTrue(outline.contains(past), "Lit on a flap past the shell: \(past)")
  }

  /// The Remote's keys sit on its deck: their bits go over the deck and under every key and the screen.
  @MainActor func testTheRemotePutsAPressOverTheDeckAndUnderItsKeys() {
    let remote = RemoteView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
    remote.testSafeAreaInsets = .zero
    remote.pixelFX = .stars
    remote.setNeedsLayout(); remote.layoutIfNeeded()
    remote.pressForTest(0)
    let p = remote.pressLightProbe
    XCTAssertGreaterThan(p.deck, -1); XCTAssertGreaterThan(p.light, p.deck, "Over the deck")
    for key in p.keys { XCTAssertGreaterThan(key, p.light, "Under every key") }
    XCTAssertGreaterThan(p.screen, p.light, "Under the screen")
    XCTAssertGreaterThan(p.bits, 0, "A press throws its bits into the press light")
  }
}
