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
            XCTAssertTrue(part.rect.contains(key.rect))
            // The one main key may fill its side of the body; keys of a grid stay near square.
            let tallest = part.node.shape == "tile" && part.node.keys.count == 1 ? 1.801 : part.node.shape == "screen" ? 1.101 : 1.001
            XCTAssertLessThanOrEqual(key.rect.height/key.rect.width,tallest)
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
      let pad = try XCTUnwrap(SurfaceModel.keyGrid(keys[1].node,keys[1].rect).first)
      XCTAssertGreaterThanOrEqual(open.rect.width*open.rect.height,pad.rect.width*pad.rect.height,"OPEN is the biggest key")
      XCTAssertLessThanOrEqual(open.rect.height,open.rect.width*1.801)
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
  /// The Get Pro page at every phone and iPad size, both ways round, with notch insets: Close,
  /// the three plans, Get Pro and the account links are full-size keys inside the safe area and
  /// clear of each other and prices are never cut. Get Pro follows the chosen plan's terms in the
  /// same scroll view, never pinned over them: from a 390-point short side up it shows without
  /// scrolling, and on smaller or heavily inset screens scrolling to the end brings it fully on screen.
  @MainActor func testProFitsEverySizeAndOrientation() throws {
    for portrait in sizes+[CGSize(width:390,height:844)] { for size in [portrait,CGSize(width:portrait.height,height:portrait.width)] {
      let safe = size.width > size.height ? UIEdgeInsets(top:0,left:59,bottom:21,right:59) : UIEdgeInsets(top:47,left:0,bottom:34,right:0)
      let page = ProView(frame:CGRect(origin:.zero,size:size)); page.layoutIfNeeded(); page.arrange(safe:safe)
      let room = CGRect(origin:.zero,size:size).inset(by:safe)
      // Where each key is on the page, and the part of it a scroll view shows without scrolling.
      func frame(_ id: String) throws -> (whole: CGRect, shown: CGRect) {
        let view = try XCTUnwrap(descendants(page).first { $0.accessibilityIdentifier == id && !$0.isHidden },"\(size) \(id)")
        let whole = view.convert(view.bounds,to:page)
        var parent = view.superview
        while let p = parent, !(p is UIScrollView) { parent = p.superview }
        return (whole,parent.map { whole.intersection($0.convert($0.bounds,to:page)) } ?? whole)
      }
      let ids = ["pro-close","pro-buy","pro-restore","pro-terms","pro-privacy"]+Purchases.productIDs.map { "pro-plan-"+$0 }
      let found = try ids.map(frame), parts = found.map(\.whole)
      for (i,part) in parts.enumerated() {
        XCTAssertGreaterThanOrEqual(part.height,44,"\(size) \(ids[i])"); XCTAssertGreaterThanOrEqual(part.width,44,"\(size) \(ids[i])")
        XCTAssertGreaterThanOrEqual(part.minX,room.minX,"\(size) \(ids[i])"); XCTAssertLessThanOrEqual(part.maxX,room.maxX,"\(size) \(ids[i])")
        for (j,other) in found.enumerated().dropFirst(i+1) where !found[i].shown.isNull && !other.shown.isNull {
          XCTAssertFalse(found[i].shown.intersects(other.shown),"\(size): \(ids[i]) / \(ids[j])")
        }
      }
      let close = parts[0], buy = parts[1]
      XCTAssertGreaterThanOrEqual(close.minY,room.minY,"\(size) Close below the notch")
      let key = try XCTUnwrap(descendants(page).first { $0.accessibilityIdentifier == "pro-buy" })
      let terms = try XCTUnwrap(descendants(page).first { $0.accessibilityIdentifier == "pro-plan-terms" })
      let scroll = try XCTUnwrap(key.superview as? UIScrollView,"\(size) Get Pro scrolls with the plans")
      XCTAssertTrue(terms.superview === scroll && page.planCards.allSatisfy { $0.isDescendant(of:scroll) },"\(size) plans, terms and Get Pro share one scroll view")
      XCTAssertGreaterThanOrEqual(key.frame.minY,max(terms.frame.maxY,page.planCards.map { $0.convert($0.bounds,to:scroll).maxY }.max() ?? 0),"\(size) Get Pro after the prices and terms")
      XCTAssertGreaterThanOrEqual(scroll.frame.minY,close.maxY,"\(size) the scroller starts under the title")
      if min(size.width,size.height) >= 390 { XCTAssertLessThanOrEqual(buy.maxY,room.maxY+1,"\(size) Get Pro on screen") }
      // Scroll only far enough to reveal the entire key above the safe-area edge. On a
      // short phone, the benefits below it can fill the whole viewport at the very end.
      let visibleHeight = min(room.maxY,scroll.frame.maxY) - scroll.frame.minY
      let reveal = max(0,key.frame.maxY - visibleHeight)
      XCTAssertLessThanOrEqual(reveal,max(0,scroll.contentSize.height - scroll.bounds.height) + 1)
      scroll.contentOffset.y = min(reveal,max(0,scroll.contentSize.height - scroll.bounds.height))
      let end = key.convert(key.bounds,to:page)
      XCTAssertGreaterThanOrEqual(end.minY,scroll.frame.minY,"\(size) Get Pro reachable"); XCTAssertLessThanOrEqual(end.maxY,room.maxY+1,"\(size) Get Pro reachable above the home bar")
      for card in page.planCards {
        XCTAssertGreaterThanOrEqual(card.priceLabel.font.pointSize,16); XCTAssertGreaterThanOrEqual(card.nameLabel.font.pointSize,16)
        XCTAssertLessThanOrEqual(card.priceLabel.intrinsicContentSize.width,card.priceLabel.bounds.width+0.5,"\(size) price cut short")
      }
    } }
  }
  /// On a wide phone the leading column ends between two lines of the benefits, never through one,
  /// whatever the height of a language's letters.
  @MainActor func testTheProPageNeverCutsALineInHalf() throws {
    let language = L10n.choice; defer { L10n.choose(language) }
    for tag in ["en","ur","ar","hi","th","ja","de"] {
      XCTAssertTrue(L10n.choose(tag))
      for size in [CGSize(width:667,height:375),CGSize(width:844,height:390),CGSize(width:874,height:402),CGSize(width:956,height:440)] {
        let page = ProView(frame:CGRect(origin:.zero,size:size)); page.layoutIfNeeded()
        page.arrange(safe:UIEdgeInsets(top:0,left:59,bottom:21,right:59))
        let text = try XCTUnwrap(descendants(page).first { $0.accessibilityIdentifier == "pro-benefits" } as? UILabel)
        let scroll = try XCTUnwrap(text.superview as? UIScrollView), room = scroll.bounds.height-text.frame.minY
        guard room > 0, text.frame.height > room else { continue }
        let open = CGRect(x:0,y:0,width:text.bounds.width,height:.greatestFiniteMagnitude)
        XCTAssertTrue((1...40).contains { abs(text.textRect(forBounds:open,limitedToNumberOfLines:$0).height-room) < 1 },"\(tag) \(size): \(room) points show")
      }
    }
  }
  /// One tap anywhere on a row chooses that plan; it alone reads as selected, and Get Pro waits
  /// for the store's price instead of buying blind. With no store in this host the page says it
  /// is loading prices.
  @MainActor func testProPlansSelectWithOneTapAndPriceStatesStayHonest() throws {
    let page = ProView(frame:CGRect(x:0,y:0,width:390,height:844)); page.layoutIfNeeded()
    XCTAssertEqual(page.planCards.map(\.id),Purchases.productIDs)
    for card in page.planCards {
      card.sendActions(for:.touchUpInside); page.layoutIfNeeded()
      for other in page.planCards {
        XCTAssertEqual(other.isSelected,other === card)
        XCTAssertEqual(other.accessibilityTraits.contains(.selected),other === card)
        XCTAssertTrue(other.accessibilityTraits.contains(.button))
        XCTAssertTrue(other.isAccessibilityElement); XCTAssertFalse((other.accessibilityLabel ?? "").isEmpty)
      }
    }
    let buy = try XCTUnwrap(descendants(page).first { $0.accessibilityIdentifier == "pro-buy" } as? KeyButton)
    XCTAssertEqual(buy.title.text,"Get Pro")
    let status = try XCTUnwrap(descendants(page).first { $0.accessibilityIdentifier == "pro-status" } as? UILabel)
    let terms = try XCTUnwrap(descendants(page).first { $0.accessibilityIdentifier == "pro-plan-terms" } as? UILabel)
    if page.planCards.contains(where: { $0.price == nil }) {
      XCTAssertTrue(["Loading prices from the App Store…","App Store prices are unavailable. Close this page and try again."].contains(status.text ?? ""))
      XCTAssertTrue(terms.isHidden)
    } else {
      XCTAssertTrue((terms.text ?? "").contains("for life"),"lifetime is selected last")
    }
    XCTAssertFalse(descendants(page).contains { $0 is InsetLCD },"no LCD glass for reading or prices")
  }
  /// Once the store has answered without a price for the chosen plan, Get Pro reads Retry, and
  /// Retry only asks the store again: it shows loading and never opens a purchase.
  @MainActor func testProMissingPriceTurnsTheKeyIntoRetryThatOnlyReloads() async throws {
    let page = ProView(frame:CGRect(x:0,y:0,width:390,height:844)); page.layoutIfNeeded()
    let buy = try XCTUnwrap(descendants(page).first { $0.accessibilityIdentifier == "pro-buy" } as? KeyButton)
    let status = try XCTUnwrap(descendants(page).first { $0.accessibilityIdentifier == "pro-status" } as? UILabel)
    let unavailable = "App Store prices are unavailable. Close this page and try again."
    for _ in 0..<100 where status.text != unavailable && page.planCards[0].price == nil { try await Task.sleep(nanoseconds:50_000_000); page.layoutIfNeeded() }
    guard page.planCards[0].price == nil else { throw XCTSkip("this host has store prices") }
    XCTAssertEqual(status.text,unavailable); XCTAssertEqual(buy.title.text,"Retry"); XCTAssertTrue(buy.isEnabled)
    buy.sendActions(for:.touchUpInside); page.layoutIfNeeded()
    XCTAssertEqual(status.text,"Loading prices from the App Store…"); XCTAssertEqual(buy.title.text,"Get Pro")
  }
  /// A mix from the finish chooser is the hero, exactly, under "Mix and match", with no
  /// previous/next keys; without one, the keys step through real Pro finishes on the live pad.
  @MainActor func testProHeroShowsTheExactMixOrStepsThroughProFinishes() throws {
    let mix = ControllerLook(body:"sand",buttons:"cobalt",screen:"paper",effect:"galaxy")
    let page = ProView(frame:CGRect(x:0,y:0,width:844,height:390)); page.previewLook = mix; page.layoutIfNeeded()
    let pad = try XCTUnwrap(descendants(page).first { $0 is ControllerPad } as? ControllerPad)
    XCTAssertEqual(pad.look,mix)
    XCTAssertTrue(descendants(page).contains { ($0 as? UILabel)?.text == "Mix and match" })
    for id in ["pro-finish-previous","pro-finish-next"] { XCTAssertTrue(try XCTUnwrap(descendants(page).first { $0.accessibilityIdentifier == id }).isHidden) }
    RunLoop.current.run(until:Date().addingTimeInterval(2.6))
    XCTAssertEqual(pad.look,mix,"nothing cycles away from the user's mix")

    let plain = ProView(frame:CGRect(x:0,y:0,width:390,height:844)); plain.layoutIfNeeded()
    let showcase = try XCTUnwrap(descendants(plain).first { $0 is ControllerPad } as? ControllerPad)
    let first = showcase.look.finish
    XCTAssertTrue(PadTheme.all.contains { $0.id == first && $0.pro })
    let next = try XCTUnwrap(descendants(plain).first { $0.accessibilityIdentifier == "pro-finish-next" } as? UIButton)
    let previous = try XCTUnwrap(descendants(plain).first { $0.accessibilityIdentifier == "pro-finish-previous" } as? UIButton)
    next.sendActions(for:.touchUpInside)
    XCTAssertNotEqual(showcase.look.finish,first); XCTAssertTrue(PadTheme.all.contains { $0.id == showcase.look.finish && $0.pro })
    previous.sendActions(for:.touchUpInside)
    XCTAssertEqual(showcase.look.finish,first)
  }
  /// Close, the escape gesture and a second press all end in exactly one onClose.
  @MainActor func testProCloseIsIdempotent() throws {
    let host = UIView(frame:CGRect(x:0,y:0,width:390,height:844)), page = ProView()
    var closed = 0; page.onClose = { closed += 1 }
    page.present(in:host)
    let close = try XCTUnwrap(descendants(page).first { $0.accessibilityIdentifier == "pro-close" } as? UIButton)
    XCTAssertEqual(close.accessibilityLabel,"Close")
    close.sendActions(for:.touchUpInside); XCTAssertTrue(page.accessibilityPerformEscape()); page.dismissPage()
    let done = expectation(description:"closed"); DispatchQueue.main.asyncAfter(deadline:.now()+0.6) { done.fulfill() }
    wait(for:[done],timeout:2)
    XCTAssertEqual(closed,1); XCTAssertNil(page.superview)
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
  @MainActor func testAReportKeyReplacesOnlyWhatItChanged() throws {
    // A key changes only what it types, so the rest of the report keeps its marks (the English
    // letter forms of a name or the details); the editor once rewrote all text before the cursor.
    let panel = SupportController(page:.report,report:ProblemReport(app:"Controller+",version:"1",build:"1",os:"iOS",device:"Phone",network:"Wi-Fi",target:"Computer",hostVersion:"1",route:"Direct",player:"1",mode:"Remote",issue:nil,journal:ConnectionJournal())); panel.loadViewIfNeeded()
    let edit = try XCTUnwrap(descendants(panel.view).compactMap { $0 as? KeyButton }.first { $0.accessibilityIdentifier == "report-edit" })
    edit.sendActions(for:.touchUpInside)
    let editor = try XCTUnwrap(descendants(panel.view).compactMap { $0 as? LCDDocument }.first { $0.accessibilityIdentifier == "report-body" })
    let keys = try XCTUnwrap(descendants(panel.view).compactMap { $0 as? ReportKeyboard }.first)
    editor.text = "Mini PC said hi"
    let marked = NSMutableAttributedString(attributedString:editor.attributedText)
    marked.addAttribute(.underlineStyle,value:NSUnderlineStyle.single.rawValue,range:NSRange(location:0,length:7))
    editor.attributedText = marked
    func underlined(_ at: Int) -> Bool { (editor.attributedText.attribute(.underlineStyle,at:at,effectiveRange:nil) as? Int ?? 0) != 0 }
    editor.selectedRange = NSRange(location:15,length:0); keys.onKey?(BoardKey(kind:"char",text:"s"))
    XCTAssertEqual(editor.text,"Mini PC said his"); XCTAssertTrue(underlined(0)); XCTAssertTrue(underlined(6)); XCTAssertFalse(underlined(15))
    keys.onKey?(BoardKey(kind:"delete"))
    XCTAssertEqual(editor.text,"Mini PC said hi"); XCTAssertTrue(underlined(0)); XCTAssertTrue(underlined(6))
    // A selection is replaced whole.
    editor.selectedRange = NSRange(location:13,length:2); keys.onKey?(BoardKey(kind:"char",text:"o"))
    XCTAssertEqual(editor.text,"Mini PC said o"); XCTAssertTrue(underlined(0)); XCTAssertTrue(underlined(6))
  }
  @MainActor func testTransientNoticeWaitsUntilEveryPageHasBeenShown() async throws {
    let saved = ControllerMode.saved; ControllerMode.saved = .remote
    let controller = GameViewController(), window = UIWindow(frame:CGRect(x:0,y:0,width:402,height:874))
    window.rootViewController = controller; window.makeKeyAndVisible()
    defer { window.isHidden = true; window.rootViewController = nil; controller.session.close(); ControllerMode.saved = saved }
    let text = String(repeating:"Keep this phone connected while the next player chooses. ",count:8)
    controller.session.onNotice?(text, []); controller.view.layoutIfNeeded()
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
  @MainActor func testALongerTranslationTurnsThePageAtALineEndAndNeverLeavesAWordAlone() {
    // G2 in Turkish, on the LCDs of the flight stick, the wheel and the gamepad: it used to put
    // its last word, BAS., on a page of its own.
    let text = "Oyun yan\u{131}t vermiyor.\nGeri d\u{F6}nmesi bekleniyor.\nOdadan \u{E7}\u{131}kmak i\u{E7}in BA\u{11E}LANTIYI KES\u{2019}e bas."
    for size in [CGSize(width:240,height:60),CGSize(width:247,height:63),CGSize(width:230,height:70),CGSize(width:205,height:120)] {
      let view = LCDNoticeView(frame:CGRect(origin:.zero,size:size)); view.notice = LCDNotice(text:text,code:"G2"); view.layoutIfNeeded()
      XCTAssertEqual(view.pages.joined(),view.notice?.shownText,"\(size)")
      for page in view.pages {
        XCTAssertGreaterThan(page.split(whereSeparator:\.isWhitespace).count,1,"\(size): \(view.pages)")
      }
      if view.pages.count > 1 { XCTAssertTrue(view.pages[0].hasSuffix("\n"),"\(size): \(view.pages)") }
    }
  }
  @MainActor func testTheScannersBoxNeverEndsWithAWordAlone() {
    // The scanner's box about the free app, at the widths it takes beside or under the camera
    // window: its last line used to be LINUX. alone.
    let line = "For all your other games: the free app for Mac, Windows and Linux.".uppercased().keepingLastWordsTogether
    for width in [300, 286, 272, 260, 240, 360] as [CGFloat] {
      let lcd = InsetLCD(frame:CGRect(x:0,y:0,width:width,height:68))
      lcd.text = line; lcd.textSize = 11; lcd.fitsText = true; lcd.layoutIfNeeded()
      let layout = lcd.editor.layoutManager, text = lcd.editor.text as NSString
      var lines: [String] = []
      layout.enumerateLineFragments(forGlyphRange:layout.glyphRange(for:lcd.editor.textContainer)) { _, _, _, glyphs, _ in
        lines.append(text.substring(with:layout.characterRange(forGlyphRange:glyphs,actualGlyphRange:nil)))
      }
      XCTAssertGreaterThan(lines.count,1,"\(width)")
      XCTAssertGreaterThan(lines.last?.split(whereSeparator:\.isWhitespace).count ?? 0,1,"\(width): \(lines)")
    }
  }
}
