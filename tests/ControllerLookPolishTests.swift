import UIKit
import XCTest
@testable import ControllerPlus

final class ControllerLookPolishTests: XCTestCase {
  private let sizes = [CGSize(width:320,height:568),CGSize(width:375,height:667),CGSize(width:402,height:874),CGSize(width:440,height:956),CGSize(width:834,height:1210)]
  private func descendants(_ view: UIView) -> [UIView] { view.subviews.flatMap { [$0]+descendants($0) } }
  private func demo(_ name: String) throws -> SurfaceDescription {
    let data = try Data(contentsOf:XCTUnwrap(Bundle.main.url(forResource:"surface-demos",withExtension:"json")))
    let demos = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:[String:Any]])
    return try XCTUnwrap(SurfaceModel.normalize((demos[name]?["view"] as? [String:Any])?["surface"]))
  }
  @MainActor func testPortraitKeysKeepTheirShapeAndPartsNeverOverlap() throws {
    for portrait in sizes { for size in [portrait,CGSize(width:portrait.height,height:portrait.width)] { for name in ["guess","vault","artist","vault-sync"] {
      let fit = SurfaceModel.fit(width:size.width,height:size.height,side:0,bottom:34)
      let layout = SurfaceModel.layout(try demo(name),fit)
      for (i,part) in layout.parts.enumerated() {
        XCTAssertTrue(layout.content.insetBy(dx:-0.000001,dy:-0.000001).contains(part.rect),"\(name) \(size): \(part.rect)")
        for other in layout.parts.dropFirst(i+1) { XCTAssertFalse(part.rect.intersects(other.rect)) }
        if part.node.type == "keyboard" {
          let keys = SurfaceKeyboard.shared.keys(part.node,rect:part.rect,language:"en",player:"en",page:"letters",shift:false)
          for key in keys {
            XCTAssertTrue(part.rect.contains(key.rect)); XCTAssertGreaterThan(key.rect.height,0)
            if key.key.width == 1 { XCTAssertLessThanOrEqual(key.rect.height/key.rect.width,1.401) }
          }
        } else if part.node.type == "keys" {
          for key in SurfaceModel.keyGrid(part.node,part.rect) {
            XCTAssertTrue(part.rect.contains(key.rect)); XCTAssertLessThanOrEqual(key.rect.height/key.rect.width,1.001)
            XCTAssertLessThanOrEqual(key.rect.width/key.rect.height,2.201)
          }
        }
      }
    } } }
  }
  @MainActor func testPortraitVaultKeepsItsLandscapeCodebookKeypadAndOpenOrder() throws {
    for size in sizes {
      let fit = SurfaceModel.fit(width:size.width,height:size.height,side:0,bottom:34)
      let keys = SurfaceModel.layout(try demo("vault"),fit).parts.filter { $0.node.type == "keys" }
      XCTAssertEqual(keys.count,3)
      XCTAssertLessThan(keys[0].rect.maxX,keys[1].rect.minX)
      XCTAssertLessThan(keys[1].rect.maxX,keys[2].rect.minX)
      let open = try XCTUnwrap(SurfaceModel.keyGrid(keys[2].node,keys[2].rect).first)
      XCTAssertLessThanOrEqual(open.rect.height,132)
      XCTAssertGreaterThanOrEqual(open.rect.width*fit.scale,44)
    }
  }
  @MainActor func testSurfaceGlassAndControlsClearThePortraitTopSafeArea() throws {
    for size in sizes { for top: CGFloat in [20,59] { for name in ["guess","vault"] {
      let fit = SurfaceModel.fit(width:size.width,height:size.height,side:0,bottom:34)
      let layout = SurfaceModel.layout(try demo(name),fit,top:top)
      XCTAssertGreaterThanOrEqual(layout.content.minY*fit.scale,top-0.001)
      for part in layout.parts { XCTAssertGreaterThanOrEqual(part.rect.minY*fit.scale,top-0.001) }
    } } }
  }
  @MainActor func testDesktopUsesOnlyBundledPartsAndKeepsTheTextPermission() throws {
    for typing in [false,true] {
      let description = try XCTUnwrap(SurfaceModel.normalize(LegacyDesktopSurface.make(["title":"My computer","textInput":typing],typing:true)))
      for size in sizes+[CGSize(width:667,height:375),CGSize(width:1210,height:834)] {
        let fit = SurfaceModel.fit(width:size.width,height:size.height,side:0,bottom:34)
        let parts = SurfaceModel.layout(description,fit).parts
        XCTAssertEqual(parts.filter { $0.node.type == "keyboard" }.count,typing ? 1 : 0)
        XCTAssertEqual(parts.filter { $0.node.type == "trackpad" }.count,typing ? 0 : 1)
        XCTAssertTrue(parts.contains { $0.node.type == "lcd" && $0.node.entry == typing })
        XCTAssertTrue(parts.contains { $0.node.keys.contains { $0.id == "desktop-pad" } })
        XCTAssertEqual(parts.flatMap { $0.node.keys }.first { $0.id == "desktop-type" }?.disabled,!typing)
      }
    }
  }
  @MainActor func testLegacyDesktopEventsPreserveComputerActionsAndReleaseEveryKey() throws {
    let move = try XCTUnwrap(LegacyDesktopSurface.events("desktop-pointer",["dx":12,"dy":-7]).first)
    XCTAssertEqual(move.0,"system"); XCTAssertEqual(move.1["x"] as? Int,12); XCTAssertEqual(move.1["y"] as? Int,-7)
    XCTAssertEqual(LegacyDesktopSurface.events("desktop-click",["button":2,"down":true]).first?.1["button"] as? Int,1)
    for key in ["Enter","MediaPlayPause","VolumeMute"] {
      let pair = LegacyDesktopSurface.events("desktop-key",["key":key])
      XCTAssertEqual(pair.count,2); XCTAssertEqual(pair.map { $0.1["down"] as? Bool },[true,false])
      XCTAssertEqual(pair.map { $0.1["key"] as? String },[key,key])
    }
    XCTAssertTrue(LegacyDesktopSurface.events("desktop-key",["key":"Unknown"]).isEmpty)
    XCTAssertEqual(LegacyDesktopSurface.events("desktop-text",["text":String(repeating:"x",count:300)]).first?.1["text"] as? String,String(repeating:"x",count:256))
    XCTAssertEqual(LegacyDesktopSurface.events("desktop-pad",[:]).first?.1["enabled"] as? Bool,false)
  }
  @MainActor func testDesktopLCDKeepsReadableNoticeLinesIncludingGameLoss() throws {
    let text = "The game needs every phone to stay open. Match your answer on the LCD, then press the blue key when everyone is ready. Keep the phone connected to this game."
    for portrait in sizes { for size in [portrait,CGSize(width:portrait.height,height:portrait.width)] { for typing in [false,true] {
      let fit = SurfaceModel.fit(width:size.width,height:size.height,side:0,bottom:34)
      let description = try XCTUnwrap(SurfaceModel.normalize(LegacyDesktopSurface.make([:],typing:typing)))
      let lcd = try XCTUnwrap(SurfaceModel.layout(description,fit,top:20).parts.first { $0.node.type == "lcd" })
      let glass = SurfacePaint.lcdGeometry(lcd.rect,withMenu:lcd.menu).glass
      for lost in [false,true] {
        let height = glass.height*fit.scale
        let reader = LCDNoticeView(frame:CGRect(x:0,y:0,width:glass.width*fit.scale,height:height-(lost ? min(44,height*0.42) : 0)))
        reader.notice = LCDNotice(text:text,code:"X42"); reader.layoutIfNeeded()
        XCTAssertGreaterThanOrEqual(reader.body.bounds.height,reader.body.font.lineHeight,"\(size), lost: \(lost)")
        XCTAssertLessThan(reader.pages.count,16,"A short LCD must not turn words into single-character pages")
        XCTAssertEqual(reader.pages.joined(),text.uppercased())
        for _ in reader.pages {
          XCTAssertLessThanOrEqual(reader.body.sizeThatFits(reader.body.bounds.size).height,reader.body.bounds.height+0.5)
          reader.advance(); reader.layoutIfNeeded()
        }
      }
    } } }
  }
  @MainActor func testLegacyDesktopHasNoFormOrScrollContainerAndUsesTheWholeViewport() {
    let saved = ControllerMode.saved; defer { ControllerMode.saved = saved }
    ControllerMode.saved = .remote
    let controller = GameViewController(); controller.loadViewIfNeeded()
    controller.view.frame = CGRect(x:0,y:0,width:834,height:1210)
    controller.render(["kind":"desktop","title":"Computer controls"]); controller.view.layoutIfNeeded()
    let views = descendants(controller.view)
    func visible(_ view: UIView) -> [UIView] {
      guard !view.isHidden else { return [] }; return [view]+view.subviews.flatMap(visible)
    }
    XCTAssertFalse(visible(controller.view).contains { $0 is UIScrollView || $0 is UITextField })
    let surface = views.compactMap { $0 as? GameSurfaceView }.first
    XCTAssertEqual(surface?.frame.size,CGSize(width:1210,height:834))
    if let surface {
      let frame = surface.convert(surface.bounds,to:controller.view), expected = controller.view.bounds
      XCTAssertEqual(frame.minX,expected.minX,accuracy:0.001); XCTAssertEqual(frame.minY,expected.minY,accuracy:0.001)
      XCTAssertEqual(frame.width,expected.width,accuracy:0.001); XCTAssertEqual(frame.height,expected.height,accuracy:0.001)
    }
    XCTAssertEqual(surface?.localTextLimit,256)
    XCTAssertEqual(controller.supportedInterfaceOrientations,.allButUpsideDown)
    controller.session.close()
  }
  @MainActor func testDesktopDragReleasesWhenTheComputerChangesControllers() async throws {
    let saved = ControllerMode.saved; defer { ControllerMode.saved = saved }
    for replacement: [String:Any] in [["kind":"gamepad"],["kind":"surface","surface":["v":1,"id":"next","root":["type":"lcd","text":"Next round"]]]] {
      let controller = GameViewController(); controller.loadViewIfNeeded()
      defer { controller.session.close() }
      controller.view.frame = CGRect(x:0,y:0,width:874,height:402)
      controller.render(["kind":"desktop"]); controller.view.layoutIfNeeded()
      let surface = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? GameSurfaceView }.first)
      surface.connectionSuspended = false
      let track = try XCTUnwrap(surface.layout?.parts.first { $0.node.type == "trackpad" })
      var frames = [[String:Any]]()
      controller.session.captureEventSink = { frames.append($0) }
      surface.beginTouch(1,at:CGPoint(x:track.rect.midX,y:track.rect.midY))
      try await Task.sleep(for:.milliseconds(500))
      func clicks() -> [Bool] { frames.filter { $0["event"] as? String == "system" }.compactMap { $0["payload"] as? [String:Any] }.filter { $0["action"] as? String == "click" }.compactMap { $0["down"] as? Bool } }
      XCTAssertEqual(clicks(),[true])
      controller.render(replacement)
      XCTAssertEqual(clicks(),[true,false],"Switching controllers must release the computer's held mouse")
      XCTAssertFalse(frames.contains { $0["event"] as? String == "desktop-click" })
    }
  }
  @MainActor func testProHardwareAndLCDsFitEverySizeAndOrientation() {
    for portrait in sizes { for size in [portrait,CGSize(width:portrait.height,height:portrait.width)] {
      let safe = size.width > size.height ? UIEdgeInsets(top:0,left:59,bottom:21,right:59) : UIEdgeInsets(top:20,left:0,bottom:0,right:0)
      let l = ProPanelLayout(size:size,safe:safe)
      let parts = [l.preview,l.finish,l.document,l.buy]+l.plans+l.tools+l.links
      for (i,part) in parts.enumerated() {
        XCTAssertTrue(l.shell.contains(part),"\(size): \(part)")
        XCTAssertGreaterThanOrEqual(part.width,44); XCTAssertGreaterThanOrEqual(part.height,40)
        for other in parts.dropFirst(i+1) { XCTAssertFalse(part.intersects(other),"\(size): \(part) / \(other)") }
      }
    } }
  }
  @MainActor func testEveryProWordLivesOnGlassOrAKey() {
    let page = ProView(frame:CGRect(x:0,y:0,width:667,height:375)); page.layoutIfNeeded()
    for label in descendants(page).compactMap({ $0 as? UILabel }) where !(label.text ?? "").isEmpty {
      var parent = label.superview, housed = false
      while let view = parent, view !== page {
        if view is InsetLCD || view is KeyButton || view is ControllerPad { housed = true; break }
        parent = view.superview
      }
      XCTAssertTrue(housed,"Pro text outside its LCD or key: \(label.text ?? "")")
    }
    XCTAssertEqual(page.planCards.count,3)
    for card in page.planCards { XCTAssertFalse(card.display.text.isEmpty); XCTAssertFalse(card.display.heading.isEmpty) }
    XCTAssertTrue(page.document.showsPosition); XCTAssertEqual(page.document.textSize,12)
    XCTAssertTrue(page.document.text.contains("Renews automatically") || page.document.text.contains("Loading prices"))
    page.document.heading = "PURCHASE RESTORED"
    page.setNeedsLayout(); page.layoutIfNeeded()
    XCTAssertEqual(page.document.heading,"PURCHASE RESTORED","Layout must preserve purchase feedback on the LCD")
  }
  @MainActor func testProRotatesAndClosingRestoresTheRemoteOrientation() {
    let saved = ControllerMode.saved; ControllerMode.saved = .remote
    defer { ControllerMode.saved = saved }
    let controller = GameViewController(); controller.loadViewIfNeeded()
    let page = ProView(frame:controller.view.bounds); controller.view.addSubview(page)
    XCTAssertEqual(controller.supportedInterfaceOrientations,.allButUpsideDown)
    page.removeFromSuperview()
    XCTAssertEqual(controller.supportedInterfaceOrientations,controller.traitCollection.userInterfaceIdiom == .pad ? .all : .allButUpsideDown)
    controller.session.close()
  }
  @MainActor func testSmallProReaderAndPlanPricesKeepCompleteLines() {
    for size in [CGSize(width:320,height:568),CGSize(width:568,height:320)] {
      let page = ProView(frame:CGRect(origin:.zero,size:size))
      for card in page.planCards { card.set(name:"MONTHLY",price:"1.23/mo") }
      page.layoutIfNeeded()
      XCTAssertGreaterThanOrEqual(page.document.editor.bounds.height,page.document.editor.font!.lineHeight*2)
      for card in page.planCards {
        XCTAssertTrue((card.display.heading+card.display.text).contains("MONTHLY"))
        XCTAssertEqual(card.display.text.replacingOccurrences(of:"\n",with:""),card.display.heading.isEmpty ? "MONTHLY1.23/mo" : "1.23/mo")
        XCTAssertGreaterThanOrEqual(card.display.editor.font!.pointSize,8)
        XCTAssertLessThanOrEqual(card.display.editor.contentSize.height,card.display.editor.bounds.height+0.5)
      }
    }
  }
  @MainActor func testReportPasteAcceptsAuthorizedTextAtTheSelection() async throws {
    let panel = SupportController(page:.report,report:ProblemReport(app:"Controller+",version:"1",build:"1",os:"iOS",device:"Phone",network:"Wi-Fi",target:"Computer",hostVersion:"1",route:"Direct",player:"1",mode:"Remote",issue:nil,journal:ConnectionJournal())); panel.loadViewIfNeeded()
    let edit = try XCTUnwrap(descendants(panel.view).compactMap { $0 as? KeyButton }.first { $0.accessibilityIdentifier == "report-edit" })
    edit.sendActions(for:.touchUpInside)
    panel.view.frame = CGRect(x:0,y:0,width:667,height:375); panel.view.layoutIfNeeded()
    XCTAssertGreaterThanOrEqual(panel.pasteControl.frame.width,88,"The native Paste control needs a visible, usable well")
    XCTAssertTrue(panel.pasteControl.target === panel)
    XCTAssertEqual(panel.pasteConfiguration?.acceptableTypeIdentifiers,["public.plain-text"])
    let editor = try XCTUnwrap(descendants(panel.view).compactMap { $0 as? LCDDocument }.first { $0.accessibilityIdentifier == "report-body" })
    editor.text = "before OLD after"; editor.selectedRange = NSRange(location:7,length:3)
    panel.paste(itemProviders:[NSItemProvider(object:"PASTED" as NSString)])
    for _ in 0..<100 where editor.text != "before PASTED after" { try? await Task.sleep(for:.milliseconds(10)) }
    XCTAssertEqual(editor.text,"before PASTED after"); XCTAssertNil(panel.presentedViewController)
    let done = try XCTUnwrap(descendants(panel.view).compactMap { $0 as? KeyButton }.first { $0.accessibilityIdentifier == "report-edit-done" })
    done.sendActions(for:.touchUpInside); panel.paste(itemProviders:[NSItemProvider(object:"LATE" as NSString)])
    try? await Task.sleep(for:.milliseconds(30)); XCTAssertEqual(editor.text,"before PASTED after")
  }
  @MainActor func testTransientNoticeWaitsUntilEveryPageHasBeenShown() async throws {
    let saved = ControllerMode.saved; ControllerMode.saved = .remote
    let controller = GameViewController(), window = UIWindow(frame:CGRect(x:0,y:0,width:402,height:874))
    window.rootViewController = controller; window.makeKeyAndVisible()
    defer { window.isHidden = true; window.rootViewController = nil; controller.session.close(); ControllerMode.saved = saved }
    let text = String(repeating:"Keep this phone connected while the next player chooses. ",count:8)
    controller.session.onNotice?(text); controller.view.layoutIfNeeded()
    let reader = try XCTUnwrap(descendants(controller.view).compactMap { $0 as? LCDNoticeView }.first { $0.notice?.text == text && !$0.isHidden })
    reader.layoutIfNeeded(); XCTAssertGreaterThan(reader.pages.count,2)
    try await Task.sleep(for:.milliseconds(3650))
    XCTAssertEqual(reader.notice?.text,text,"The minimum lifetime cannot discard unread pages")
    for _ in 0..<reader.pages.count { reader.finishPage(); reader.layoutIfNeeded() }
    XCTAssertNotEqual(reader.notice?.text,text)
  }
  @MainActor func testLongNoticesPageAtTheirReadableSizeAndRetainEveryCharacter() {
    XCTAssertEqual(LCDNoticeView.pageDuration,2.5)
    let text = "The game needs every phone to stay open. Match your answer on the LCD, then press the blue key when everyone is ready. Keep the phone connected to this game."
    for size in [CGSize(width:104,height:42),CGSize(width:146,height:66),CGSize(width:220,height:74),CGSize(width:330,height:100)] {
      let view = LCDNoticeView(frame:CGRect(origin:.zero,size:size)); view.notice = LCDNotice(text:text,code:"X42"); view.layoutIfNeeded()
      let font = view.body.font.pointSize, frames = view.subviews.map(\.frame)
      XCTAssertEqual(view.pages.joined(),text.uppercased()); XCTAssertGreaterThan(view.pages.count,1)
      XCTAssertGreaterThanOrEqual(font,8); XCTAssertFalse(view.hasReadAllPages)
      var completed = 0; view.onReadThrough = { completed += 1 }
      for _ in 0..<view.pages.count {
        view.finishPage(); view.layoutIfNeeded(); XCTAssertEqual(view.body.font.pointSize,font)
        XCTAssertEqual(view.subviews.map(\.frame),frames)
      }
      XCTAssertTrue(view.hasReadAllPages); XCTAssertEqual(completed,1)
      view.notice = LCDNotice(text:"New notice",code:"X43"); view.layoutIfNeeded(); XCTAssertFalse(view.hasReadAllPages)
    }
  }
  @MainActor func testNoticeLineBreaksNeverCreateBlankOrPartialWordPages() {
    let text = ConnectionIssue.make("G2").lcdText
    let reader = LCDNoticeView(frame:CGRect(x:0,y:0,width:330,height:42))
    reader.notice = LCDNotice(text:text,code:"G2"); reader.layoutIfNeeded()
    XCTAssertEqual(reader.pages.joined(),text.uppercased())
    let lines = text.uppercased().components(separatedBy:"\n")
    XCTAssertLessThanOrEqual(reader.pages.count,lines.count)
    XCTAssertTrue(reader.body.text?.hasPrefix(lines[0]) == true,"A complete fitting phrase stays on its page")
    for _ in reader.pages {
      XCTAssertFalse((reader.body.text ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
      XCTAssertLessThanOrEqual(reader.body.sizeThatFits(reader.body.bounds.size).height,reader.body.bounds.height+0.5)
      reader.advance(); reader.layoutIfNeeded()
    }
  }
}
