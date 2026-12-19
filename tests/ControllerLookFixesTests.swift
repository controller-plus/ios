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
