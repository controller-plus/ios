import UIKit
import XCTest
@testable import ControllerPlus

final class MenuBarTests: XCTestCase {
  @MainActor func testOnlyTheMainMenuShowsTheBundlesOwnVersion() {
    XCTAssertEqual(MenuBar.versionTag, "v" + AppVersion.current)
    let c = GameViewController(); c.loadViewIfNeeded(); defer { c.session.close() }
    c.view.frame = CGRect(x: 0, y: 0, width: 844, height: 390)
    c.pad.onMenu?()
    XCTAssertTrue(try MenuBar.showsVersion(XCTUnwrap(c.pad.screen.menu)))
    XCTAssertFalse(try MenuBar.showsVersion(c.pad.screen.openList("Help and more")))
    XCTAssertFalse(MenuBar.showsVersion(LCDMenu(title:"Menu",rows:[LCDMenu.Row(title:"Shape") { _ in }])), "a computer called Menu")
    XCTAssertEqual(MenuBar.spoken("Sürüm"), "Sürüm " + AppVersion.current)
  }

  func testTitleAndVersionSlotsNeverMeetAndMirrorRightToLeft() {
    for width in [88, 140, 220, 320, 500] as [CGFloat] { for version in [10, 40, 400] as [CGFloat] {
      let left: CGFloat = 6, right = width - 6, gap: CGFloat = 8
      let ltr = MenuBar.slots(left:left,right:right,versionWidth:version,gap:gap,rightToLeft:false)
      XCTAssertEqual(ltr.title.lowerBound, left); XCTAssertEqual(ltr.version.upperBound, right)
      XCTAssertLessThanOrEqual(ltr.title.upperBound + gap, ltr.version.lowerBound + 0.001)
      XCTAssertGreaterThanOrEqual(ltr.title.upperBound - ltr.title.lowerBound, (right - left) * 0.6 - gap - 0.001)
      let rtl = MenuBar.slots(left:left,right:right,versionWidth:version,gap:gap,rightToLeft:true)
      XCTAssertEqual(rtl.version.lowerBound, left); XCTAssertEqual(rtl.title.upperBound, right)
      XCTAssertLessThanOrEqual(rtl.version.upperBound + gap, rtl.title.lowerBound + 0.001)
    } }
  }

  @MainActor func testTheMainMenuBarPaintsTitlePlaceAndVersionApartAndReadsTheVersion() {
    for width in [220, 460] as [CGFloat] {
      let screen = LCDScreen(frame:CGRect(x:0,y:0,width:width,height:width*0.63))
      let rows = ["Mode","Version"].map { LCDMenu.Row(title:$0,value:{ "On" },adjustable:false) { _ in } }
      let menu = LCDMenu(title:"Menu",rows:rows); menu.isMain = true; screen.menu = menu
      _ = UIGraphicsImageRenderer(size:screen.bounds.size).image { screen.layer.render(in:$0.cgContext) }
      let title = screen.paintedLines.first { $0.text == "MENU 1/2" }, tag = screen.paintedLines.first { $0.text == MenuBar.versionTag }
      XCTAssertNotNil(title); XCTAssertNotNil(tag)
      if let title, let tag { XCTAssertFalse(title.rect.intersects(tag.rect)); XCTAssertLessThanOrEqual(tag.rect.maxX, width) }
      XCTAssertTrue(screen.paintedLines.contains { $0.text.hasPrefix("1 ") }, "row numbers stay")
      XCTAssertTrue(screen.accessibilityLabel?.contains(AppVersion.current) == true)
    }
  }

  @MainActor func testVersionLineDropsTheParenthesesWithoutABuild() {
    XCTAssertEqual(SupportController.versionLine("1.2.3",build:"45"), "Controller+ 1.2.3 (45)")
    XCTAssertEqual(SupportController.versionLine("1.2.3",build:""), "Controller+ 1.2.3")
    XCTAssertEqual(SupportController.versionLine("1.2.3",build:" \n"), "Controller+ 1.2.3")
  }

  @MainActor func testTheVersionPageHoldsOnlyTheVersionAddressAndItsKeys() {
    let issue = ConnectionIssue(code:"L1",text:"Local network is off",action:"Open Settings")
    let report = ProblemReport(app:"Controller+",version:"9.9",build:"9",os:"Secret OS",device:"Secret Phone",network:"Secret Wi-Fi",target:"Secret Computer",hostVersion:"1",route:"Secret Route",player:"Secret Player",mode:"Remote",issue:issue,journal:ConnectionJournal())
    let page = SupportController(page:.version,report:report); page.loadViewIfNeeded()
    page.view.frame = CGRect(x:0,y:0,width:390,height:844); page.view.layoutIfNeeded()
    func all(_ v: UIView) -> [UIView] { [v] + v.subviews.flatMap(all) }
    let views = all(page.view)
    let ids = Set(views.compactMap { $0.accessibilityIdentifier })
    XCTAssertTrue(ids.isSuperset(of:["version-copy","version-email","support-close"]))
    for absent in ["support-settings","support-update","support-report","contact-report","support-email","contact-email","contact-copy","desktop-downloads","report-copy"] { XCTAssertFalse(ids.contains(absent),absent) }
    let header = views.first { $0.accessibilityIdentifier == "support-header" } as? InsetLCD
    let body = views.first { $0.accessibilityIdentifier == "version-text" } as? UITextView
    XCTAssertEqual(header?.text, SupportController.versionLine())
    let text = body?.text ?? ""
    XCTAssertTrue(text.contains(ProblemReport.recipient))
    XCTAssertFalse(text.contains("Secret"),"no connection details"); XCTAssertFalse(text.contains("Local network"))
    XCTAssertFalse(text.contains(SupportController.versionLine()),"the header holds the version, the document does not repeat it")
    let copy = views.first { $0.accessibilityIdentifier == "version-copy" }
    XCTAssertEqual(copy?.accessibilityLabel, tr("Copy") + " " + tr("Version"))
  }
}
