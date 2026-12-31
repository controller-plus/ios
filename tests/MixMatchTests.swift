import UIKit
import XCTest
@testable import ControllerPlus

final class MixMatchTests: XCTestCase {
  @MainActor func testMatchedFreeOrderAndAtomicParts() throws {
    XCTAssertEqual(PadTheme.all.filter{!$0.pro}.map(\.id),ControllerLook.free)
    for t in PadTheme.all {
      let look=ControllerLook.matched(t.id)
      XCTAssertTrue(look.valid);XCTAssertEqual(look.finish,t.id);XCTAssertEqual(look.needsPro,t.pro)
      XCTAssertEqual(look.theme.bodyTop,t.bodyTop);XCTAssertEqual(look.theme.labels,t.labels);XCTAssertEqual(look.theme.lcdInk,t.lcdInk)
      for id in ControllerLook.rowIDs {
        var mix=look;mix[id] = id=="look-screen" ? "paper" : id=="look-effect" ? (look.effect=="none" ? "sheen" : "none") : t.id=="classic" ? "brick" : "classic"
        XCTAssertEqual(mix.finish,"mix");XCTAssertTrue(mix.needsPro)
      }
    }
    let brick=ControllerLook.matched("brick")
    XCTAssertEqual(ControllerLook.matched("classic").applying(Dictionary(uniqueKeysWithValues:ControllerLook.rowIDs.map {($0,brick[$0] as Any)})),brick)
    XCTAssertNil(brick.applying(["look-body":"snow","look-buttons":"#ffffff,bad"]))
    XCTAssertNil(brick.applying(["look-screen":42]))
    XCTAssertEqual(brick.applying(["future-look-row":"anything"]),brick)
    XCTAssertEqual(ControllerLook.matched("classic_dual"),.matched("classic"))
  }
  @MainActor func testCustomGrammarScreensRimsAndSurprise() {
    XCTAssertTrue(ControllerLook.valid("look-body","#abc012"));XCTAssertFalse(ControllerLook.valid("look-body","#ABC012"))
    XCTAssertTrue(ControllerLook.valid("look-buttons","#ffffff,#000000,#ff0000,#00ff00"))
    for bad in ["#ffffff\n","#ffffff "," #ffffff","#ffffff\t"] {XCTAssertFalse(ControllerLook.valid("look-body",bad));XCTAssertFalse(ControllerLook.valid("look-buttons","#000000,#000000,#000000,"+bad))}
    for s in ControllerLook.screens {XCTAssertGreaterThanOrEqual(LookContrast.ratio(.hex(s.glass),.hex(s.ink)),7,s.id)}
    for _ in 0..<300 {let l=ControllerLook.surprise();XCTAssertTrue(l.valid);XCTAssertEqual(l.finish,"mix");let t=l.theme
      for i in 0..<4 {XCTAssertGreaterThanOrEqual(LookContrast.ratio(t.buttons[i],t.labels[i]),4.5)}
      XCTAssertGreaterThanOrEqual(LookContrast.ratio(t.lcdBack,t.lcdInk),7)
    }
    let own=ControllerLook(body:"#ffffff",buttons:"#ffffff,#ffffff,#ffffff,#ffffff",screen:"paper",effect:"none").theme
    XCTAssertTrue(own.buttonRims.allSatisfy{$0 != nil});XCTAssertNotNil(own.dpadRim);XCTAssertNotNil(own.stickRim)
    XCTAssertEqual(own.dpad.lookHex,"#ffffff");XCTAssertEqual(own.stick.lookHex,"#ffffff")
    let textured=ControllerLook(body:"carbon",buttons:"snow",screen:"night",effect:"none").theme
    XCTAssertEqual(textured.texture,PadTheme.named("carbon").texture);XCTAssertEqual(textured.fx,.none)
    XCTAssertEqual(textured.bodyTop,PadTheme.named("carbon").bodyTop)
  }
  @MainActor func testPartsRemainIndependentOnRemoteAndCustomColours() {
    let classic=ControllerLook.matched("classic").theme.remotePalette
    let screenOnly=ControllerLook(body:"classic",buttons:"classic",screen:"paper",effect:"none").theme.remotePalette
    XCTAssertEqual(classic.buttons,screenOnly.buttons);XCTAssertEqual(classic.stick,screenOnly.stick)
    XCTAssertEqual(classic.sourceBody,screenOnly.sourceBody);XCTAssertEqual(screenOnly.lcdBack.lookHex,"#ffffff")
    for (index,swatch) in ControllerLook.swatches.enumerated() {
      let buttons=(0..<4).map {ControllerLook.swatches[(index+$0)%16][0]}.joined(separator:",")
      let t=ControllerLook(body:swatch[0],buttons:buttons,screen:"night",effect:"none").theme
      XCTAssertEqual(t.dpad.lookHex,swatch[0]);XCTAssertEqual(t.stick.lookHex,swatch[0]);XCTAssertTrue(t.buttonRims.allSatisfy{$0 != nil})
      for i in 0..<4 {XCTAssertGreaterThanOrEqual(LookContrast.ratio(t.buttons[i],t.labels[i]),4.5)}
    }
  }
  @MainActor func testSixSlotsRoundTripAndExplicitReplacement() throws {
    let name="mix-match-tests-"+UUID().uuidString,d=UserDefaults(suiteName:name)!;defer{d.removePersistentDomain(forName:name)}
    let store=LookStore(d),mix=ControllerLook(body:"sand",buttons:"cobalt",screen:"paper",effect:"sheen")
    XCTAssertEqual(store.committed,.matched("classic"));store.commit(mix);XCTAssertEqual(LookStore(d).committed,mix)
    for i in 1...6 {XCTAssertTrue(store.save(mix,name:"Look \(i)"))}
    XCTAssertEqual(store.saved.map(\.id),(1...6).map{"saved-\($0)"});XCTAssertFalse(store.save(mix,name:"Seven"))
    XCTAssertTrue(store.save(.matched("brick"),name:"New name",replacing:"saved-2"));XCTAssertEqual(store.saved[1].name,"New name")
    XCTAssertEqual(store.saved[0].name,"Look 1");XCTAssertEqual(store.saved.count,6)
    XCTAssertFalse(store.save(mix,name:"   "));XCTAssertFalse(store.save(mix,name:"Bad slot",replacing:"saved-7"))
    XCTAssertEqual(mix.applying(["finish":"saved-2"],saved:store.saved),.matched("brick"))
    let chooser=PadTheme.finishMenu(selected:{"mix"},saved:store.saved,choose:{_ in},back:{})
    XCTAssertEqual(chooser.rows.first?.section,"My looks");XCTAssertEqual(chooser.rows[6].title,"Mix")
  }
  @MainActor func testPreviewExpiresAndFreeChoiceCancelsIt() async throws {
    let d=UserDefaults.standard,keys=["controller-look","controller-looks","controller-skin"],old=Dictionary(uniqueKeysWithValues:keys.map{($0,d.object(forKey:$0))})
    defer{for key in keys{if let v=old[key] ?? nil{d.set(v,forKey:key)}else{d.removeObject(forKey:key)}}}
    let c=GameViewController();c.loadViewIfNeeded();defer{c.session.close()}
    c.chooseLook(.matched("sand"),proAvailable:false)
    let mix=ControllerLook(body:"sand",buttons:"cobalt",screen:"paper",effect:"galaxy")
    c.chooseLook(mix,proAvailable:false);XCTAssertEqual(c.pad.look,mix);XCTAssertEqual(c.lookStore.committed,.matched("sand"))
    // The preview's own timer is set for four seconds; it fires now instead of after a wait
    // (MixMatchUITests waits the real four seconds in the running app).
    let timer=try XCTUnwrap(Mirror(reflecting:c).children.first{$0.label=="lookPreviewTimer"}?.value as? Timer)
    XCTAssertEqual(timer.fireDate.timeIntervalSinceNow,4,accuracy:0.5,"A free preview lasts four seconds")
    timer.fire()
    XCTAssertEqual(c.pad.look,.matched("sand"));XCTAssertFalse(c.previewingLook)
    c.chooseLook(mix,proAvailable:false);c.chooseLook(.matched("brick"),proAvailable:false)
    c.finishLookPreview();XCTAssertEqual(c.pad.look,.matched("brick"));XCTAssertEqual(c.lookStore.committed,.matched("brick"))
    c.chooseLook(mix,proAvailable:true);XCTAssertEqual(c.lookStore.committed,mix)
  }
  /// A free phone with the menu open on a hosted controller whose kept look is Sand. The store is
  /// the local one, with Debug's Pro preview off.
  @MainActor private func freeMenuHost() async throws -> (GameViewController,() -> Void) {
    let d=UserDefaults.standard,keys=["controller-look","controller-looks","controller-skin"],old=Dictionary(uniqueKeysWithValues:keys.map{($0,d.object(forKey:$0))})
    let oldWindow=UIApplication.shared.connectedScenes.compactMap{$0 as? UIWindowScene}.flatMap(\.windows).first{$0.isKeyWindow}
    Purchases.previewOff=true;await Purchases.shared.restoreState()
    let window=UIWindow(frame:CGRect(x:0,y:0,width:900,height:430)),c=GameViewController()
    window.rootViewController=c;window.makeKeyAndVisible();c.loadViewIfNeeded()
    let done={c.view.subviews.compactMap{$0 as? ProView}.forEach{$0.removeFromSuperview()};c.session.close();window.isHidden=true;window.rootViewController=nil;oldWindow?.makeKeyAndVisible();Purchases.previewOff=false
      for key in keys {if let value=old[key] ?? nil{d.set(value,forKey:key)}else{d.removeObject(forKey:key)}}}
    if Purchases.shared.available {done();throw XCTSkip("This store already has Pro")}
    c.chooseLook(.matched("sand"));XCTAssertEqual(c.lookStore.committed,.matched("sand"))
    c.pad.onMenu?();XCTAssertEqual(c.pad.screen.menu?.title,"Menu");try c.pad.screen.openList("Look");return (c,done)
  }
  @MainActor private func choose(_ title:String,_ c:GameViewController,adjust:Int?=nil) throws {
    let menu=try XCTUnwrap(c.pad.screen.menu);menu.cursor=try XCTUnwrap(menu.rows.firstIndex{$0.title==title},title)
    if let adjust {c.pad.screen.adjust(adjust)} else {c.pad.screen.confirm()}
  }
  @MainActor private func proPages(_ c:GameViewController)->[ProView] {c.view.subviews.compactMap{$0 as? ProView}}
  @MainActor private func closePro(_ c:GameViewController) async throws {
    for page in proPages(c) {page.dismissPage();page.dismissPage()}
    for _ in 0..<40 where !proPages(c).isEmpty {try await Task.sleep(for:.milliseconds(50))}
    XCTAssertTrue(proPages(c).isEmpty)
  }
  /// Kaan, 19 Dec 2026: in the menu a mix that needs Pro stays put (no four-second rollback), and
  /// leaving the menu shows the Get Pro page for it once; without Pro the kept look comes back.
  @MainActor func testMenuMixIsHeldThenOfferedOnceAndCancelRestoresTheKeptLook() async throws {
    let (c,done)=try await freeMenuHost();defer{done()}
    try choose("Body",c,adjust:1)
    let first=try XCTUnwrap(c.menuCandidate);XCTAssertTrue(first.needsPro);XCTAssertEqual(c.pad.look,first)
    XCTAssertNil(Mirror(reflecting:c).children.first{$0.label=="lookPreviewTimer"}?.value as? Timer,"No timed preview in the menu")
    c.finishLookPreview();XCTAssertEqual(c.pad.look,first,"A stale timer cannot drop a held look")
    // Own colours, part rows and Surprise me all keep the newest locked look held.
    c.controllerSettings().first{$0.id=="look-buttons"}?.write("cobalt")
    c.controllerSettings().first{$0.id=="look-surprise"}?.write("random")
    let candidate=try XCTUnwrap(c.menuCandidate);XCTAssertEqual(c.pad.look,candidate);XCTAssertTrue(c.previewingLook)
    XCTAssertEqual(c.lookStore.committed,.matched("sand"),"Nothing locked is saved before Pro")
    // Nested Back stays in the editor: the finish list shows the held look as its Mix and goes back.
    try choose("Finish",c);XCTAssertTrue(c.pad.screen.menu?.rows.contains{$0.title=="Mix"} ?? false);XCTAssertEqual(c.pad.look,candidate)
    c.pad.screen.goBack();XCTAssertEqual(c.pad.screen.menu?.title,"Look");XCTAssertTrue(proPages(c).isEmpty);XCTAssertEqual(c.pad.look,candidate)
    c.pad.screen.goBack();XCTAssertEqual(c.pad.screen.menu?.title,"Menu");XCTAssertTrue(proPages(c).isEmpty);XCTAssertEqual(c.pad.look,candidate)
    // Back out of the menu: the Get Pro page, once, for this exact look.
    c.pad.screen.goBack()
    XCTAssertNil(c.pad.screen.menu);XCTAssertEqual(proPages(c).count,1);XCTAssertEqual(proPages(c).first?.source,"mix")
    XCTAssertEqual(c.mixDecision,candidate);XCTAssertEqual(c.pad.look,candidate);XCTAssertEqual(c.metricScreen,"pro")
    // MENU and the options key do nothing behind the page; a store check without Pro changes nothing
    // (a cancelled store sheet leaves the player on the plans with the look still shown).
    c.pad.onMenu?();XCTAssertNil(c.pad.screen.menu);XCTAssertEqual(proPages(c).count,1)
    Purchases.shared.onChanged?();XCTAssertEqual(c.mixDecision,candidate);XCTAssertEqual(c.pad.look,candidate)
    try await closePro(c)
    XCTAssertNil(c.mixDecision);XCTAssertFalse(c.previewingLook);XCTAssertEqual(c.pad.look,.matched("sand"));XCTAssertEqual(c.lookStore.committed,.matched("sand"))
    // No second page: an unchanged menu opens and closes as usual.
    c.pad.onMenu?();XCTAssertEqual(c.pad.screen.menu?.title,"Menu");c.pad.screen.goBack()
    XCTAssertNil(c.pad.screen.menu);XCTAssertTrue(proPages(c).isEmpty)
  }
  @MainActor func testProGainedOnTheOfferKeepsTheExactLookOnce() async throws {
    let (c,done)=try await freeMenuHost();defer{done()}
    c.controllerSettings().first{$0.id=="look-surprise"}?.write("random")
    let candidate=try XCTUnwrap(c.menuCandidate)
    c.pad.screen.goBack();c.pad.screen.goBack();XCTAssertEqual(proPages(c).count,1);XCTAssertEqual(c.mixDecision,candidate)
    // A purchase or restore while the page is open (the entitlement is injected here).
    c.proArrived(proAvailable:true)
    XCTAssertEqual(c.lookStore.committed,candidate);XCTAssertNil(c.mixDecision);XCTAssertFalse(c.previewingLook)
    let reported=c.controllerSettings(proAvailable:true).first{$0.id=="finish"}?.reportedValue?()
    XCTAssertEqual(reported,candidate.finish)
    c.proArrived(proAvailable:true);XCTAssertEqual(c.lookStore.committed,candidate)
    try await closePro(c)
    XCTAssertEqual(c.pad.look,candidate,"Closing the page after Pro keeps the look");XCTAssertEqual(c.lookStore.committed,candidate)
  }
  @MainActor func testExplicitGetProUsesTheSameDecisionAndForcedExitsRevertSilently() async throws {
    let (c,done)=try await freeMenuHost();defer{done()}
    // Get Pro while a locked look is held: the page decides it; the menu stays under the page.
    try choose("Body",c,adjust:1);let candidate=try XCTUnwrap(c.menuCandidate)
    c.pad.screen.goBack();try c.pad.screen.openList("Help and more");try choose("Get Pro",c)
    XCTAssertEqual(proPages(c).count,1);XCTAssertEqual(proPages(c).first?.source,"mix");XCTAssertEqual(c.mixDecision,candidate)
    try await closePro(c)
    XCTAssertEqual(c.pad.screen.menu?.title,"Help and more");XCTAssertEqual(c.pad.look,.matched("sand"));XCTAssertNil(c.menuCandidate)
    c.pad.screen.goBack();c.pad.screen.goBack();XCTAssertNil(c.pad.screen.menu);XCTAssertTrue(proPages(c).isEmpty,"Once dismissed, leaving the menu shows no second page")
    // A way out that is not Back (here Enter code) drops the held look without any page.
    c.pad.onMenu?();try c.pad.screen.openList("Look");try choose("Body",c,adjust:1);XCTAssertNotNil(c.menuCandidate)
    c.pad.screen.goBack();try choose("Enter code",c)
    XCTAssertTrue(proPages(c).isEmpty);XCTAssertNil(c.menuCandidate);XCTAssertEqual(c.pad.look,.matched("sand"))
    c.presentedViewController?.dismiss(animated:false)
    for _ in 0..<40 where c.presentedViewController != nil {try await Task.sleep(for:.milliseconds(50))}
    // A computer's look while the menu is open stays the four-second preview, and is never offered.
    if c.pad.screen.menu == nil {c.pad.onMenu?()}
    c.applyControllerSettings(["look-body":"brick"])
    XCTAssertNil(c.menuCandidate);XCTAssertTrue(c.previewingLook)
    let timer=try XCTUnwrap(Mirror(reflecting:c).children.first{$0.label=="lookPreviewTimer"}?.value as? Timer)
    XCTAssertEqual(timer.fireDate.timeIntervalSinceNow,4,accuracy:0.5)
    c.pad.screen.goBack();XCTAssertTrue(proPages(c).isEmpty)
    timer.fire();XCTAssertEqual(c.pad.look,.matched("sand"));XCTAssertFalse(c.previewingLook)
  }
  @MainActor func testSettingsAdvertiseCustomColoursAndSavedMetadata() throws {
    let c=GameViewController();defer{c.session.close()}
    let reports=c.controllerSettings(proAvailable:true).compactMap(\.report)
    for id in ControllerLook.rowIDs+["look-surprise","look-save"] {XCTAssertNotNil(reports.first{$0["id"] as? String==id},id)}
    XCTAssertEqual(reports.first{$0["id"] as? String=="look-body"}?["custom"] as? String,"color")
    XCTAssertEqual(reports.first{$0["id"] as? String=="look-buttons"}?["custom"] as? String,"colors4")
    let dir=FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("MixMatchEvidence")
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    try JSONSerialization.data(withJSONObject:["settings":reports],options:[.prettyPrinted,.sortedKeys]).write(to:dir.appendingPathComponent("ios-settings.json"))
  }
  @MainActor func testFirstPartyEventsContainPartsAndMixSource() async throws {
    let analytics=Analytics.shared,wasEnabled=analytics.enabled,endpoint=Analytics.endpoint
    // The tests' scheme starts the app as a capture, which records nothing.
    let demo=analytics.demoRun;analytics.demoRun=false;defer {analytics.demoRun=demo}
    Analytics.endpoint=nil;analytics.enabled=true
    let d=UserDefaults.standard,keys=["controller-look","controller-looks","controller-skin"],old=Dictionary(uniqueKeysWithValues:keys.map{($0,d.object(forKey:$0))})
    let oldWindow=UIApplication.shared.connectedScenes.compactMap{$0 as? UIWindowScene}.flatMap(\.windows).first{$0.isKeyWindow}
    let window=UIWindow(frame:CGRect(x:0,y:0,width:900,height:430)),c=GameViewController()
    window.rootViewController=c;window.makeKeyAndVisible();c.loadViewIfNeeded()
    defer {c.session.close();window.isHidden=true;window.rootViewController=nil;oldWindow?.makeKeyAndVisible();analytics.enabled=wasEnabled;Analytics.endpoint=endpoint
      for key in keys {if let value=old[key] ?? nil{d.set(value,forKey:key)}else{d.removeObject(forKey:key)}}}
    d.removeObject(forKey:"controller-looks")
    let look=ControllerLook(body:"sand",buttons:"cobalt",screen:"paper",effect:"sheen")
    c.chooseLook(look,proAvailable:true);c.chooseLook(.matched("classic"),proAvailable:false);c.chooseLook(look,proAvailable:false)
    c.controllerSettings(proAvailable:false).first{$0.id=="look-save"}?.write("save")
    let panel=try XCTUnwrap(c.presentedViewController as? JoinNameController)
    panel.onFinish?("Private look name")
    try await Task.sleep(for:.milliseconds(400))
    c.pad.onPro?()
    c.controllerSettings(proAvailable:false).first{$0.id=="look-surprise"}?.write("random")
    let events=try XCTUnwrap(Mirror(reflecting:analytics).children.first{$0.label=="queue"}?.value as? [[String:Any]])
    for name in ["look_mix_preview","look_mix_set","look_surprise","look_saved"] {XCTAssertTrue(events.contains{$0["n"] as? String==name},name)}
    for event in events where ["look_mix_preview","look_mix_set","look_saved"].contains(event["n"] as? String ?? "") {
      let props=try XCTUnwrap(event["p"] as? [String:String]);XCTAssertEqual(Set(props.keys),Set(["body","buttons","screen","effect","colours","surface"]))
      XCTAssertTrue(ControllerLook.valid("look-colours",props["colours"] ?? "-"),"only colours");XCTAssertTrue(["glossy","matte"].contains(props["surface"] ?? ""),"only a surface")
    }
    XCTAssertTrue(events.contains { $0["n"] as? String=="paywall_view" && ($0["p"] as? [String:String])?["source"]=="mix" })
    let relevant=events.filter {($0["n"] as? String ?? "").hasPrefix("look_") || $0["n"] as? String=="paywall_view"}
    let data=try JSONSerialization.data(withJSONObject:relevant,options:[.prettyPrinted,.sortedKeys])
    XCTAssertFalse(String(decoding:data,as:UTF8.self).contains("Private look name"))
    let dir=FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("MixMatchEvidence")
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);try data.write(to:dir.appendingPathComponent("ios-tracking.json"))
    c.view.subviews.compactMap{$0 as? ProView}.forEach{$0.dismissPage()};c.finishLookPreview()
  }
  @MainActor private func image(_ view:UIView)->UIImage {
    view.layoutIfNeeded()
    func display(_ layer:CALayer){layer.contentsScale=1;layer.displayIfNeeded();for child in layer.sublayers ?? []{display(child)}}
    display(view.layer);let f=UIGraphicsImageRendererFormat();f.scale=1;f.opaque=true;f.preferredRange = .standard
    return UIGraphicsImageRenderer(size:view.bounds.size,format:f).image {c in UIColor.black.setFill();c.fill(view.bounds);view.layer.render(in:c.cgContext)}
  }
  private struct Pixels {
    let w:Int,h:Int,bytes:[UInt8]
    init(_ image:UIImage){let cg=image.cgImage!;w=cg.width;h=cg.height;var data=[UInt8](repeating:0,count:w*h*4)
      data.withUnsafeMutableBytes{b in CGContext(data:b.baseAddress,width:cg.width,height:cg.height,bitsPerComponent:8,bytesPerRow:cg.width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(cg,in:CGRect(x:0,y:0,width:cg.width,height:cg.height))};bytes=data}
    func colour(_ x:Int,_ y:Int)->UIColor {let p=(max(0,min(h-1,y))*w+max(0,min(w-1,x)))*4;return UIColor(red:CGFloat(bytes[p])/255,green:CGFloat(bytes[p+1])/255,blue:CGFloat(bytes[p+2])/255,alpha:1)}
    func matching(_ expected:UIColor,_ rect:CGRect)->UIColor? {
      let hex=expected.lookHex, raw=Int(hex.dropFirst(),radix:16)!, target=[(raw>>16)&255,(raw>>8)&255,raw&255]
      for y in Int(rect.minY)...Int(rect.maxY){for x in Int(rect.minX)...Int(rect.maxX){let at=(max(0,min(h-1,y))*w+max(0,min(w-1,x)))*4
        if (0..<3).allSatisfy({abs(Int(bytes[at+$0])-target[$0])<=5}) { return colour(x,y) }
      }};return nil
    }
  }
  @MainActor private func check(_ view:UIView,_ probes:[(String,CGRect,Int)],_ theme:PadTheme,_ tag:String) throws {
    let shot=image(view),p=Pixels(shot)
    for (name,r,index) in probes {
      let inside=r.insetBy(dx:r.width*0.26,dy:r.height*0.26)
      let colour: UIColor
      if name == "flight.fire" {
        // FIRE has the same red anodised cap and pale lettering with every button set.
        colour = p.colour(Int(r.midX), Int(r.midY + 15))
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        colour.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        XCTAssertGreaterThan(red, 0.6, tag)
        XCTAssertLessThan(max(green, blue), 0.28, tag)
        let ink = try XCTUnwrap(p.matching(.hex("#f5e6e2"), inside), tag)
        XCTAssertGreaterThanOrEqual(LookContrast.ratio(ink, colour), 3, tag)
      } else {
        colour=index>=0 ? theme.buttons[index] : index == -1 ? theme.dpad : theme.stick
      }
      if index>=0 && name != "flight.fire" {
      guard let ink=p.matching(theme.labels[index],inside),let face=p.matching(colour,inside) else {
        try save(shot,"failure-"+tag);XCTFail("\(tag) \(name): missing rendered ink or button colour");throw NSError(domain:"Mix pixels",code:1)
      }
      XCTAssertGreaterThanOrEqual(LookContrast.ratio(ink,face),4.5,tag)
      }
      var separation=0.0
      for k in 0..<16 {let a=CGFloat(k)*CGFloat.pi/8
        let outside=p.colour(Int(r.midX+cos(a)*r.width*0.57),Int(r.midY+sin(a)*r.height*0.57))
        let edge=p.colour(Int(r.midX+cos(a)*r.width*0.49),Int(r.midY+sin(a)*r.height*0.49))
        separation=max(separation,LookContrast.ratio(colour,outside),LookContrast.ratio(edge,outside))}
      guard separation>=1.6 else{try save(shot,"failure-"+tag);XCTFail("\(tag) \(name): control separation \(separation)");throw NSError(domain:"Mix pixels",code:2)}
    }
  }
  @MainActor private func save(_ shot:UIImage,_ name:String) throws {
    let dir=FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("MixMatchEvidence")
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);try shot.pngData()!.write(to:dir.appendingPathComponent(name+".png"))
  }
  @MainActor func testEveryBodyAndButtonSetOnEveryPainter() throws {
    let oldStick=UserDefaults.standard.object(forKey:"remote.stick");UserDefaults.standard.set(true,forKey:"remote.stick")
    defer {if let oldStick{UserDefaults.standard.set(oldStick,forKey:"remote.stick")}else{UserDefaults.standard.removeObject(forKey:"remote.stick")}}
    var frames=0,controls=0,bodies=Set<String>(),sets=Set<String>()
    // Every body with two button sets (its own and one half the list away) and every button set on
    // two bodies, on all four painters (FULL_MATRIX=1 paints every pair).
    for (body,buttons) in TestMatrix.pairs(PadTheme.all,PadTheme.all,each:2) {
      bodies.insert(body.id);sets.insert(buttons.id)
      try autoreleasepool {
        let look=ControllerLook(body:body.id,buttons:buttons.id,screen:"paper",effect:"none"),theme=look.theme,tag=body.id+"-"+buttons.id
        let pad=ControllerPad(frame:CGRect(x:0,y:0,width:1000,height:450));pad.animation=false;pad.look=look;pad.completeControls=true;pad.layoutIfNeeded()
        let k=pad.drawnRect.width/pad.layout.size.width,r=pad.layout.faceButtonRadius*k
        var probes=pad.layout.facePositions.enumerated().compactMap{index,c->(String,CGRect,Int)? in guard let c else{return nil};return ("face",CGRect(x:c.x*k-r,y:c.y*k-r,width:r*2,height:r*2),index)}
        let l=pad.layout
        probes.append(("D-pad",CGRect(x:(l.dpad.x-l.dpadArm)*k,y:(l.dpad.y-l.dpadArm)*k,width:l.dpadArm*2*k,height:l.dpadArm*2*k),-1))
        for c in [l.leftStick,l.rightStick].compactMap({$0}) {probes.append(("stick",CGRect(x:(c.x-l.stickCap)*k,y:(c.y-l.stickCap)*k,width:l.stickCap*2*k,height:l.stickCap*2*k),-2))}
        try check(pad,probes,theme,"pad-"+tag);frames+=1;controls+=probes.count
        for mode in ["wheel","flight"] {
          let v:DrawnSurface=mode=="wheel" ? WheelView(frame:CGRect(x:0,y:0,width:1000,height:460)) : FlightView(frame:CGRect(x:0,y:0,width:1000,height:460))
          v.effects=false;v.theme=theme;v.layoutIfNeeded()
          let keys=(v.accessibilityElements ?? []).compactMap{$0 as? UIAccessibilityElement}.compactMap{e->(String,CGRect,Int)? in
            let id=e.accessibilityIdentifier ?? "";if id=="flight.fire" {return(id,e.accessibilityFrameInContainerSpace,1)}
            guard id.contains(".button"),let n=Int(id.suffix(1)),n<4 else{return nil};return(id,e.accessibilityFrameInContainerSpace,[2,1,3,0][n])}
          XCTAssertFalse(keys.isEmpty);try check(v,keys,theme,mode+"-"+tag);frames+=1;controls+=keys.count
        }
        let remote=RemoteView(frame:CGRect(x:0,y:0,width:450,height:900));remote.effects=false;remote.testSafeAreaInsets = .zero;remote.theme=theme;remote.configure(view:["stick":true]);remote.layoutIfNeeded()
        var keys=remote.subviews.compactMap{$0 as? RemoteKey}.filter{!$0.isHidden}.map{($0.accessibilityIdentifier ?? "remote",$0.frame,$0.accessibilityIdentifier=="face.south" ? 1 : 2)}
        if let stick=remote.subviews.first(where:{$0 is RemoteStick}) {let r=stick.frame;keys.append(("remote stick",r.insetBy(dx:r.width*0.16,dy:r.height*0.16),-2))}
        try check(remote,keys,theme.remotePalette,"remote-"+tag);frames+=1;controls+=keys.count
      }
    }
    XCTAssertEqual(bodies.count,PadTheme.all.count);XCTAssertEqual(sets.count,PadTheme.all.count)
    print("MIX_MATRIX \(frames) native renders, \(controls) controls; every one of the \(PadTheme.all.count) bodies and button sets")
  }
  @MainActor func testRemoteDeckDoesNotCrossTheMouldOnTallPhones() throws {
    let d=UserDefaults.standard,keys=["remote.hand","remote.buttons","remote.stick"],old=Dictionary(uniqueKeysWithValues:keys.map{($0,d.object(forKey:$0))})
    defer{for key in keys {if let value=old[key] ?? nil{d.set(value,forKey:key)}else{d.removeObject(forKey:key)}}}
    for hand in ["right","left"] {for stick in [false,true] {
      d.set(hand,forKey:"remote.hand");d.set(2,forKey:"remote.buttons");d.set(stick,forKey:"remote.stick")
      let r=RemoteView(frame:CGRect(x:0,y:0,width:430,height:932));r.testSafeAreaInsets = .zero
      r.theme=ControllerLook(body:"snow",buttons:"cobalt",screen:"paper",effect:"none").theme;r.configure(view:[:])
      // The deck is judged against the black screen: the glow under the body is set aside.
      r.layoutIfNeeded();r.glow.isHidden=true
      // Just outside the body's own edge and its rim (3 points), on the side the deck leans to.
      let shot=image(r),pixels=Pixels(shot),l=RemoteLayout(size:r.bounds.size,safe:.zero,left:hand=="left",hasStick:stick,buttons:2),body=RemoteLayout.outline(l.shell.size),out:CGFloat=hand=="right" ? 1 : -1
      for y in [540,550,560] {
        var x=out==1 ? l.deck.maxX : l.deck.minX
        XCTAssertTrue(body.contains(CGPoint(x:x-l.shell.minX,y:CGFloat(y)-l.shell.minY)),"The deck ends inside the body: \(hand)/\(stick)/\(y)")
        while x>0,x<430,body.contains(CGPoint(x:x-l.shell.minX,y:CGFloat(y)-l.shell.minY)) {x+=out}
        XCTAssertLessThan(LookContrast.luminance(pixels.colour(Int(x+5*out),y)),0.001,"The raised deck escaped the body: \(hand)/\(stick)/\(y)")
      }
      if stick {try save(shot,"ios-remote-tall-"+hand)}
    }}
  }
  @MainActor func testMixPicturesOnAllLayouts() throws {
    try TestPictures.required()
    let mix=ControllerLook(body:"sand",buttons:"cobalt",screen:"paper",effect:"aurora")
    let oldTriggers=PadLayout.Triggers.saved;defer{PadLayout.Triggers.saved=oldTriggers}
    let layouts=["classic","full-inner","full-top","full-off","stick","two-buttons","console"] + ["dpad","stick"].flatMap {move in (1...4).map {"compact-\(move)-\($0)"}}
    for layout in layouts {
      PadLayout.Triggers.saved = layout=="full-top" ? .stacked : layout=="full-off" ? .off : .inner
      let p=ControllerPad(frame:CGRect(x:0,y:0,width:1000,height:450));p.look=mix;p.completeControls=layout.hasPrefix("full");p.analog=layout=="stick";p.twoButtons=layout=="two-buttons";p.console=layout=="console"
      if layout.hasPrefix("compact") {let parts=layout.split(separator:"-");p.compact=CompactPad(move:String(parts[1]),labels:Dictionary(uniqueKeysWithValues:CompactPad.faceIDs.prefix(Int(parts[2])!).map{($0,"GO")}),start:true)}
      p.layoutIfNeeded();try save(image(p),"ios-"+layout)
    }
    let w=WheelView(frame:CGRect(x:0,y:0,width:1000,height:460));w.theme=mix.theme;try save(image(w),"ios-wheel")
    let f=FlightView(frame:CGRect(x:0,y:0,width:1000,height:460));f.theme=mix.theme;try save(image(f),"ios-flight")
    let oldHand=UserDefaults.standard.object(forKey:"remote.hand"),oldStick=UserDefaults.standard.object(forKey:"remote.stick")
    defer {UserDefaults.standard.set(oldHand,forKey:"remote.hand");UserDefaults.standard.set(oldStick,forKey:"remote.stick")}
    for hand in ["right","left"] {UserDefaults.standard.set(hand,forKey:"remote.hand");UserDefaults.standard.set(true,forKey:"remote.stick");let r=RemoteView(frame:CGRect(x:0,y:0,width:450,height:900));r.testSafeAreaInsets = .zero;r.theme=mix.theme;r.configure(view:["hand":hand,"stick":true]);try save(image(r),"ios-remote-"+hand)}
  }
}
