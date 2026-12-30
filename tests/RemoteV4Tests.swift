import UIKit
import XCTest
@testable import ControllerPlus

/// Numbers exported by the public browser renderer, in logical pixels/points.
final class RemoteV4Tests: XCTestCase {
  private let sizes = [CGSize(width:390,height:844), CGSize(width:844,height:390),
    CGSize(width:320,height:568), CGSize(width:932,height:430)]
  private func descendants(_ view: UIView) -> [UIView] { [view]+view.subviews.flatMap(descendants) }
  @MainActor private func paint(_ view: UIView) -> UIImage {
    func update(_ v: UIView) {
      v.setNeedsLayout(); v.layoutIfNeeded(); v.setNeedsDisplay(); v.layer.displayIfNeeded()
      v.subviews.forEach(update)
    }
    update(view)
    let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
    return UIGraphicsImageRenderer(size:view.bounds.size,format:format).image { view.layer.render(in:$0.cgContext) }
  }
  private func rect(_ raw: [String:Double]) -> CGRect {
    CGRect(x:raw["x"]!,y:raw["y"]!,width:raw["width"]!,height:raw["height"]!)
  }
  @MainActor func testGeometryMatchesBrowserNumbersInBothHandsAndAllControlConfigurations() throws {
    let url = try XCTUnwrap(Bundle(for:Self.self).url(forResource:"remote-v4-layout",withExtension:"json"))
    let fixtures = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [[String:Any]])
    var covered = Set<String>()
    for fixture in fixtures where fixture["stickHand"] == nil {
      let width = fixture["width"] as! Double, height = fixture["height"] as! Double
      let left = fixture["hand"] as! String == "left", count = fixture["buttons"] as! Int
      let stick = fixture["stick"] as! Bool
      let insets = try XCTUnwrap(fixture["safe"] as? [String:Double])
      let safe = UIEdgeInsets(top:insets["top"]!,left:insets["left"]!,bottom:insets["bottom"]!,right:insets["right"]!)
      let context = "\(Int(width))x\(Int(height)) \(left ? "left" : "right") buttons=\(count) stick=\(stick) safe=\(safe)"
      XCTAssertTrue(covered.insert(context).inserted,"Duplicate fixture: \(context)")
      let expected = fixture["rects"] as! [String:[String:Double]]
      let l = RemoteLayout(size:CGSize(width:width,height:height),safe:safe,left:left,hasStick:stick,buttons:count)
      let actual = ["shell":l.shell,"header":l.lcd,"aim":l.aim,"deck":l.deck,
        "center":l.center,"view":l.view,"motion":l.motion,"menu":l.menu,"a":l.a,"b":l.b,"stick":l.stick]
      for (name,value) in expected {
        let a = try XCTUnwrap(actual[name]), e = rect(value)
        for (v,w) in zip([a.minX,a.minY,a.width,a.height],[e.minX,e.minY,e.width,e.height]) {
          XCTAssertEqual(v,w,accuracy:0.02,"\(context) \(name)")
        }
      }
      XCTAssertEqual(l.deckRadius,fixture["radius"] as! Double,accuracy:0.02,context)
      XCTAssertEqual(l.scale,fixture["scale"] as! Double,accuracy:0.000001,context)
      if count == 2 {
        // Without a stick the first of the two keys is a trigger: 150 units against the second's 80.
        XCTAssertEqual(l.a.width/l.b.width,((fixture["stick"] as? Bool ?? false) ? 124.0 : 150.0)/80,accuracy:0.000001,context)
        XCTAssertGreaterThan((l.a.midX-l.b.midX)*(left ? -1 : 1),0,context)
        // A trigger on a phone held sideways is the upper key (the thumb comes over the top edge).
        if !stick && width > height*1.12 { XCTAssertLessThan(l.a.midY,l.b.midY,context) } else { XCTAssertGreaterThan(l.a.midY,l.b.midY,context) }
      }
      let deck = UIBezierPath(roundedRect:l.deck,cornerRadius:l.deckRadius)
      let controls = [("a",10.0)]+(count == 2 ? [("b",10.0)] : [])+(stick ? [("stick",6.0)] : [])
      let browserMinimum = controls.map { expected[$0.0]!["width"]! }.min()!
      // The SDK's short-phone fallback can shrink below 44 points with cutouts.
      // Its 16-point margin applies when the browser can keep full touch targets.
      for (name,rim) in controls where browserMinimum >= 44-0.000001 {
        let key = try XCTUnwrap(actual[name]), radius = key.width/2+rim*l.scale+16
        for angle in stride(from:0.0,to:2*Double.pi,by:Double.pi/36) {
          XCTAssertTrue(deck.contains(CGPoint(x:key.midX+cos(angle)*radius,y:key.midY+sin(angle)*radius)),
            "Collar needs 16 points of deck clearance: \(context) \(name)")
        }
      }
    }
    XCTAssertEqual(covered.count,112,"Every size, inset, hand, button count and stick setting must be present")
  }
  @MainActor func testInactivePagesMatchBrowserRecoveryAndRetainOnlyGraphReadings() throws {
    for width: CGFloat in [228,298,358.2,383.8] { for height: CGFloat in [144,200,246] {
      let glass = RemoteMotionGlass(frame:CGRect(x:0,y:0,width:width,height:height))
      for state in [RemoteMotionStatus.off,.denied,.stale] { for page in RemoteMotionGlass.Page.allCases {
        glass.page = page; glass.status = state; _ = paint(glass)
        let lines = glass.paintedLines, dashes = lines.filter { $0.text == "--" }
        XCTAssertEqual(dashes.count,page == .phone ? 0 : 3)
        let title = try XCTUnwrap(lines.first { $0.text == page.title })
        XCTAssertEqual(title.rect.minX,14,accuracy:0.02); XCTAssertEqual(title.rect.minY,12,accuracy:0.02)
        let recovery = try XCTUnwrap(lines.first { $0.text == state.title })
        let valueSize = min(16,max(12,(width-14)/24))
        let expectedY = page == .phone ? height-11-37 : 7+38+valueSize*1.1
        XCTAssertEqual(recovery.rect.minX,page == .phone ? 11 : 13,accuracy:0.02)
        XCTAssertEqual(recovery.rect.minY,expectedY,accuracy:0.02)
        let instruction = try XCTUnwrap(lines.first { $0.text == state.instruction })
        XCTAssertEqual(instruction.rect.minY-recovery.rect.minY,13,accuracy:0.02)
        if page != .phone {
          for dash in dashes { XCTAssertEqual(dash.rect.minY,42,accuracy:0.02) }
        }
      } }
    } }
  }
  /// The two-key Remote without a stick, a trigger and a second key, as pictures for both hands.
  /// REMOTE_OUT names a host folder.
  @MainActor func testCaptureTriggerRemote() throws {
    guard let out = ProcessInfo.processInfo.environment["REMOTE_OUT"] else { throw XCTSkip("REMOTE_OUT is not set") }
    let defaults = UserDefaults.standard, keys = ["remote.hand","remote.buttons","remote.stick"]
    let saved = keys.map { defaults.object(forKey:$0) }
    defer { for (key,value) in zip(keys,saved) { defaults.set(value,forKey:key) } }
    for key in keys { defaults.removeObject(forKey:key) }
    let directory = URL(fileURLWithPath:out)
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    for hand in ["right","left"] {
      RemoteSettings.hand = hand
      let remote = RemoteView(frame:CGRect(x:0,y:0,width:390,height:844))
      remote.testSafeAreaInsets = UIEdgeInsets(top:47,left:0,bottom:34,right:0)
      remote.configure(view:["stick":false,"buttons":[["id":"face.south","label":"Fire"],["id":"face.east","label":"Calibrate"]]])
      remote.motionStatus = .off
      let image = paint(remote)
      let fire = try XCTUnwrap(descendants(remote).first { $0.accessibilityIdentifier == "face.south" })
      // The trigger is the largest key and sits against the side of the hand that holds the phone.
      let frame = remote.convert(fire.bounds,from:fire)
      XCTAssertGreaterThan(frame.width,130); XCTAssertGreaterThan((hand == "right" ? 1 : -1)*(frame.midX-195),30)
      try XCTUnwrap(image.pngData()).write(to:directory.appendingPathComponent("native-trigger-\(hand).png"))
    }
    // The same Remote in a game that has it pointed at the screen, with motion on: the phone
    // tipped up 20 degrees, as a TV remote is held.
    RemoteSettings.hand = "right"
    let remote = RemoteView(frame:CGRect(x:0,y:0,width:390,height:844))
    remote.testSafeAreaInsets = UIEdgeInsets(top:47,left:0,bottom:34,right:0)
    remote.configure(view:["stick":false,"hold":"point","buttons":[["id":"face.south","label":"Fire"],["id":"face.east","label":"Calibrate"]]])
    remote.screen.player = "PLAYER"; remote.screen.gameLines = ["POINT AT THE TARGET","IN THE MIDDLE","THEN PRESS FIRE"]
    let tip = 20*Double.pi/180
    remote.sample(RemoteMotion.Output(pointer:[0,0],motion:["orientation":[sin(tip/2),0,0,cos(tip/2)],"gyro":[0,0,0],"accel":[0,0,0]],events:[],t:1000))
    try XCTUnwrap(paint(remote).pngData()).write(to:directory.appendingPathComponent("native-trigger-pointed.png"))
    // Held like a gun: sideways, on its long edge, the screen to the left. The trigger is the
    // upper key, at the top by the hand's end, where the thumb comes over the top edge.
    for hand in ["right","left"] {
      RemoteSettings.hand = hand
      let gun = RemoteView(frame:CGRect(x:0,y:0,width:844,height:390))
      gun.testSafeAreaInsets = UIEdgeInsets(top:0,left:47,bottom:21,right:47)
      gun.configure(view:["stick":false,"hold":"point","buttons":[["id":"face.south","label":"Fire"],["id":"face.east","label":"Calibrate"]]])
      gun.sample(RemoteMotion.Output(pointer:[0,0],motion:["orientation":[0,-sin(Double.pi/4),0,cos(Double.pi/4)],"gyro":[0,0,0],"accel":[0,0,0]],events:[],t:1000))
      let image = paint(gun)
      let fire = try XCTUnwrap(descendants(gun).first { $0.accessibilityIdentifier == "face.south" }), other = try XCTUnwrap(descendants(gun).first { $0.accessibilityIdentifier == "face.east" })
      let a = gun.convert(fire.bounds,from:fire), b = gun.convert(other.bounds,from:other)
      XCTAssertLessThan(a.midY,b.midY,"the trigger is the upper key"); XCTAssertLessThan(a.minY,390*0.24)
      XCTAssertGreaterThan((hand == "right" ? 1 : -1)*(a.midX-b.midX),0,"and nearer the hand's end")
      try XCTUnwrap(image.pngData()).write(to:directory.appendingPathComponent("native-trigger-sideways-\(hand).png"))
      // With a stick for the other thumb, at the top corner of the far end.
      let two = RemoteView(frame:CGRect(x:0,y:0,width:844,height:390))
      two.testSafeAreaInsets = UIEdgeInsets(top:0,left:47,bottom:21,right:47)
      two.configure(view:["stick":true,"stickHand":"other","hold":"point","buttons":[["id":"face.south","label":"Fire"],["id":"face.east","label":"Calibrate"]]])
      two.sample(RemoteMotion.Output(pointer:[0,0],motion:["orientation":[0,-sin(Double.pi/4),0,cos(Double.pi/4)],"gyro":[0,0,0],"accel":[0,0,0]],events:[],t:1000))
      try XCTUnwrap(paint(two).pngData()).write(to:directory.appendingPathComponent("native-two-thumbs-\(hand).png"))
      // Lining the gun up: the aim glass shows a person aiming at the target the game names.
      two.configure(view:["stick":true,"stickHand":"other","hold":"point","aimAt":[0.1,0.14],"buttons":[["id":"face.south","label":"Fire"],["id":"face.east","label":"Calibrate"]]])
      try XCTUnwrap(paint(two).pngData()).write(to:directory.appendingPathComponent("native-lineup-\(hand).png"))
      // Upright: the stick in the top corner, the small keys two by two beside it.
      let upright = RemoteView(frame:CGRect(x:0,y:0,width:393,height:852))
      upright.testSafeAreaInsets = UIEdgeInsets(top:59,left:0,bottom:34,right:0)
      upright.configure(view:["stick":true,"stickHand":"other","hold":"point","buttons":[["id":"face.south","label":"Fire"],["id":"face.east","label":"Calibrate"]]])
      upright.sample(RemoteMotion.Output(pointer:[0,0],motion:["orientation":[0,0,0,1],"gyro":[0,0,0],"accel":[0,0,0]],events:[],t:1000))
      try XCTUnwrap(paint(upright).pngData()).write(to:directory.appendingPathComponent("native-upright-\(hand).png"))
    }
  }
  /// The stick for the other thumb (a view's stickHand: "other"): it sits apart from the keys, in
  /// the very corner of the far end sideways and in the top corner upright (the small keys then
  /// two by two beside it), as large as a controller's stick, with 40 points clear round it (Kaan,
  /// 13 November 2026), with the kit's numbers; on a screen too small for that it stays on the deck.
  @MainActor func testTheOtherThumbsStickMatchesTheKit() throws {
    let url = try XCTUnwrap(Bundle(for:Self.self).url(forResource:"remote-v4-layout",withExtension:"json"))
    let fixtures = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [[String:Any]]).filter { $0["stickHand"] as? String == "other" }
    XCTAssertEqual(fixtures.count,64)
    var apart = 0
    for fixture in fixtures {
      let width = fixture["width"] as! Double, height = fixture["height"] as! Double, left = fixture["hand"] as! String == "left", count = fixture["buttons"] as! Int
      let insets = try XCTUnwrap(fixture["safe"] as? [String:Double])
      let safe = UIEdgeInsets(top:insets["top"]!,left:insets["left"]!,bottom:insets["bottom"]!,right:insets["right"]!)
      let context = "\(Int(width))x\(Int(height)) \(left ? "left" : "right") buttons=\(count) safe=\(safe)"
      let l = RemoteLayout.make(size:CGSize(width:width,height:height),safe:safe,left:left,hasStick:true,buttons:count,stickApart:true)
      XCTAssertEqual(l.stickApart,fixture["apart"] as! Bool,context)
      if l.stickApart { apart += 1 }
      let expected = fixture["rects"] as! [String:[String:Double]]
      var rects: [String:CGRect] = ["shell":l.shell,"header":l.lcd,"aim":l.aim,"deck":l.deck,"center":l.center,"view":l.view,"motion":l.motion,"menu":l.menu,"a":l.a,"stick":l.stick]
      if count == 2 { rects["b"] = l.b }
      if l.stickApart { rects["pad"] = l.pad }
      for (name,actual) in rects {
        let e = try XCTUnwrap(expected[name],"\(context) \(name)")
        for (v,w) in zip([actual.minX,actual.minY,actual.width,actual.height],[e["x"]!,e["y"]!,e["width"]!,e["height"]!]) { XCTAssertEqual(v,w,accuracy:0.02,"\(context) \(name)") }
      }
      XCTAssertEqual(l.scale,fixture["scale"] as! Double,accuracy:0.000001,context)
      if l.stickApart {
        // The stick is in the top corner of the far end (upright: the top), away from the first key.
        XCTAssertLessThan(l.stick.midY,l.shell.midY,context); XCTAssertLessThan((left ? -1 : 1)*(l.stick.midX-l.a.midX),0,context)
        XCTAssertLessThanOrEqual(left ? l.shell.maxX-l.stick.maxX : l.stick.minX-l.shell.minX,30.01,context); XCTAssertLessThanOrEqual(l.stick.minY-l.shell.minY,26.01,context)
        XCTAssertGreaterThanOrEqual(l.stick.width,100,context); XCTAssertGreaterThanOrEqual(l.lcd.width,200-0.01,context)
        let clear = l.stick.insetBy(dx:-40+0.01,dy:-40+0.01)
        for box in [l.lcd,l.aim,l.deck,l.center,l.view,l.motion,l.menu] { XCTAssertFalse(clear.intersects(box),context) }
        XCTAssertFalse(l.pad.intersects(l.lcd) || l.pad.intersects(l.deck) || l.lcd.intersects(l.deck),context)
      }
    }
    XCTAssertEqual(apart,46,"sideways on 844, 932 and 667 points wide (not quite all of them inside the notch's insets) and upright on 390, 430 and 375; a 568 by 320 phone keeps the stick on the deck")
  }
  /// A game that has the phone pointed at the screen (hold: "point") gets no lamp or cue for the
  /// upright pose: they would contradict what the game tells the player.
  @MainActor func testAPointedRemoteNeverAsksForTheUprightPose() {
    let defaults = UserDefaults.standard, keys = ["remote.hand","remote.buttons","remote.stick"]
    let saved = keys.map { defaults.object(forKey:$0) }
    defer { for (key,value) in zip(keys,saved) { defaults.set(value,forKey:key) } }
    for key in keys { defaults.removeObject(forKey:key) }
    let buttons: [[String:Any]] = [["id":"face.south","label":"Fire"],["id":"face.east","label":"Calibrate"]]
    func output(_ q: [Double], t: Double) -> RemoteMotion.Output {
      RemoteMotion.Output(pointer:[0,0],motion:["orientation":q,"gyro":[0,0,0],"accel":[0,0,0]],events:[],t:t)
    }
    let flat = [0.0,0,0,1], upright = [sin(Double.pi/4),0,0,cos(Double.pi/4)]
    let remote = RemoteView(frame:CGRect(x:0,y:0,width:390,height:844))
    remote.configure(view:["stick":false,"buttons":buttons])
    remote.sample(output(flat,t:1000))
    XCTAssertEqual(remote.motionGlass.footerText,"HOLD UPRIGHT TO CENTER")
    XCTAssertFalse(remote.screen.hidesCentre)
    remote.configure(view:["stick":false,"hold":"point","buttons":buttons])
    remote.sample(output(flat,t:1020))
    XCTAssertEqual(remote.motionGlass.footerText,"")
    XCTAssertTrue(remote.screen.hidesCentre)
    remote.sample(output(upright,t:1040))
    XCTAssertTrue(remote.screen.centre.centred,"the pose itself is still read")
    XCTAssertFalse(remote.motionGlass.showsCentred,"but nothing says CENTERED")
    remote.configure(view:["stick":false,"buttons":buttons])
    XCTAssertFalse(remote.screen.hidesCentre); XCTAssertTrue(remote.motionGlass.showsCentred)
  }
  @MainActor func testRenderedStickCutoutsMatchBrowserFrames() throws {
    let url = try XCTUnwrap(Bundle(for:Self.self).url(forResource:"remote-v4-layout",withExtension:"json"))
    let fixtures = try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [[String:Any]])
    let defaults = UserDefaults.standard, keys = ["remote.hand","remote.buttons","remote.stick"]
    let saved = keys.map { defaults.object(forKey:$0) }
    defer { for (key,value) in zip(keys,saved) { defaults.set(value,forKey:key) } }
    let export = ProcessInfo.processInfo.environment["IOS_PACK_FIX_SCREENSHOTS"] == "1"
    let directory = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("RemotePackFixQA")
    if export { try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true) }
    var manifest: [[String:Any]] = []
    for fixture in fixtures where fixture["stick"] as? Bool == true && fixture["stickHand"] == nil {
      let insets = try XCTUnwrap(fixture["safe"] as? [String:Double])
      guard insets.values.contains(where:{ $0 > 0 }) else { continue }
      let width = fixture["width"] as! Double, height = fixture["height"] as! Double
      let hand = fixture["hand"] as! String, buttons = fixture["buttons"] as! Int
      RemoteSettings.hand = hand; RemoteSettings.buttons = buttons; RemoteSettings.stick = true
      let remote = RemoteView(frame:CGRect(x:0,y:0,width:width,height:height))
      remote.testSafeAreaInsets = UIEdgeInsets(top:insets["top"]!,left:insets["left"]!,bottom:insets["bottom"]!,right:insets["right"]!)
      remote.configure(view:["buttons":[["id":"face.south","label":"Swing"],["id":"face.east","label":"Feed"]]])
      remote.motionStatus = .off
      let image = paint(remote), expected = fixture["rects"] as! [String:[String:Double]]
      var frames: [String:[String:CGFloat]] = [:]
      for (name,id) in [("a","face.south"),("b","face.east"),("stick","remote-stick"),("aim","remote-aim"),
        ("center","remote-center"),("view","remote-view"),("motion","remote-motion"),("menu","remote-menu")] {
        guard name != "b" || buttons == 2 else { continue }
        let control = try XCTUnwrap(descendants(remote).first { $0.accessibilityIdentifier == id })
        let actual = remote.convert(control.bounds,from:control), wanted = rect(try XCTUnwrap(expected[name]))
        for (a,b) in zip([actual.minX,actual.minY,actual.width,actual.height],[wanted.minX,wanted.minY,wanted.width,wanted.height]) {
          XCTAssertEqual(a,b,accuracy:0.02,"Rendered \(Int(width))x\(Int(height)) \(hand) \(buttons) \(insets) \(name)")
        }
        frames[name] = ["x":actual.minX,"y":actual.minY,"width":actual.width,"height":actual.height]
      }
      let capture = buttons == 2 && (width == 390 || width == 430 || width == 844 && insets["left"] == 47 && insets["right"] == 47)
        || buttons == 1 && width == 390 && hand == "right"
      if export && capture {
        let name = "native-\(Int(width))x\(Int(height))-\(hand)-\(buttons)-stick.png"
        try XCTUnwrap(image.pngData()).write(to:directory.appendingPathComponent(name))
        manifest.append(["file":name,"width":width,"height":height,"safe":insets,"hand":hand,"buttons":buttons,"stick":true,"rects":frames])
      }
    }
    if export {
      try JSONSerialization.data(withJSONObject:manifest,options:[.prettyPrinted,.sortedKeys]).write(to:directory.appendingPathComponent("manifest.json"))
      XCTAssertEqual(manifest.count,7)
    }
  }
  @MainActor func testPhysicalKeyFinishAndLegendMatchBrowser() throws {
    let defaults = UserDefaults.standard, keys = ["remote.hand","remote.buttons","remote.stick"]
    let saved = keys.map { defaults.object(forKey:$0) }
    defer { for (key,value) in zip(keys,saved) { defaults.set(value,forKey:key) } }
    RemoteSettings.hand = "right"; RemoteSettings.buttons = 2; RemoteSettings.stick = false
    for size in sizes {
      let remote = RemoteView(frame:CGRect(origin:.zero,size:size)); remote.testSafeAreaInsets = .zero
      remote.configure(view:["buttons":[["id":"face.south","label":"Swing"],["id":"face.east","label":"Feed"]]])
      _ = paint(remote)
      let layout = RemoteLayout(size:size,safe:.zero,left:false,hasStick:false)
      let shell = try XCTUnwrap(remote.subviews.first { $0.frame == layout.shell })
      let plastic = try XCTUnwrap(shell.layer.sublayers?.compactMap { $0 as? CAGradientLayer }.first)
      XCTAssertEqual(plastic.colors! as NSArray,["#e3e0d8","#cac6bd","#aaa69e"].map { UIColor.hex($0).cgColor } as NSArray)
      XCTAssertEqual(plastic.startPoint,.zero); XCTAssertEqual(plastic.endPoint,CGPoint(x:0.85,y:1))
      for key in descendants(remote).compactMap({ $0 as? KeyButton }) {
        XCTAssertEqual(key.title.font.pointSize,10); XCTAssertTrue(key.title.font.fontName.contains("Bold"))
        let gradient = try XCTUnwrap(key.layer.sublayers?.compactMap { $0 as? CAGradientLayer }.first)
        XCTAssertEqual(gradient.colors!.first! as! CGColor,UIColor.hex("#68636d").cgColor)
        XCTAssertEqual(gradient.colors!.last! as! CGColor,UIColor.hex("#39353f").cgColor)
      }
      let face = try XCTUnwrap(descendants(remote).compactMap { $0 as? RemoteKey }.first { $0.label.text == "Swing" })
      let scale = face.bounds.width/150   // two keys and no stick: the first is the 150-unit trigger
      XCTAssertEqual(face.label.font.pointSize,max(10,20*scale),accuracy:0.02)
      let gradient = try XCTUnwrap(face.layer.sublayers?.compactMap { $0 as? CAGradientLayer }.first)
      XCTAssertEqual(gradient.frame,face.bounds)
      // The gamepad's own colour for the same letter, lit from above.
      let letter = PadTheme.named("classic").buttons[1]
      XCTAssertEqual(face.color.lookHex,letter.lookHex)
      XCTAssertGreaterThan(LookContrast.luminance(UIColor(cgColor:gradient.colors!.first! as! CGColor)),LookContrast.luminance(letter))
    }
  }
  @MainActor func testBoxedReticleFollowsAimOnlyOnInactivePhonePage() throws {
    let glass = RemoteMotionGlass(frame:CGRect(x:0,y:0,width:298,height:246))
    for state in [RemoteMotionStatus.off,.denied,.stale] {
      glass.status = state
      for pointer in [[0.0,0],[0.5,-0.25],[-1,1]] {
        glass.pointer = pointer; glass.page = .phone; _ = paint(glass)
        let box = try XCTUnwrap(glass.paintedReticle)
        XCTAssertEqual(box.size,CGSize(width:24,height:24))
        XCTAssertEqual(box.midX,149+pointer[0]*284*0.43,accuracy:0.01)
        XCTAssertEqual(box.midY,123+pointer[1]*232*0.39,accuracy:0.01)
        for page in [RemoteMotionGlass.Page.rotation,.acceleration] {
          glass.page = page; _ = paint(glass); XCTAssertNil(glass.paintedReticle)
        }
      }
    }
    glass.page = .phone
    glass.sample(RemoteMotion.Output(pointer:[0,0],motion:["orientation":[0,0,0,1],"gyro":[0,0,0],"accel":[0,0,0]],events:[],t:0))
    _ = paint(glass); XCTAssertNil(glass.paintedReticle)
  }
  @MainActor func testAxisLettersHaveVisibleInkOverTheGlassHalo() throws {
    for size in [CGSize(width:228,height:164),CGSize(width:298,height:246),CGSize(width:358.2,height:184)] {
      let glass = RemoteMotionGlass(frame:CGRect(origin:.zero,size:size))
      glass.sample(RemoteMotion.Output(pointer:[0,0],motion:["orientation":[0,0,0,1],"gyro":[0,0,0],"accel":[0,0,0]],events:[],t:0))
      let image = try XCTUnwrap(paint(glass).cgImage)
      let geometry = RemoteMotionGlass.phoneGeometry(in:glass.bounds.insetBy(dx:7,dy:7),orientation:[0,0,0,1])
      for (axis,rect) in geometry.labels.enumerated() {
        let crop = try XCTUnwrap(image.cropping(to:rect.integral))
        var bytes = [UInt8](repeating:0,count:crop.width*crop.height*4)
        let context = try XCTUnwrap(CGContext(data:&bytes,width:crop.width,height:crop.height,bitsPerComponent:8,
          bytesPerRow:crop.width*4,space:CGColorSpaceCreateDeviceRGB(),
          bitmapInfo:CGBitmapInfo.byteOrder32Big.rawValue|CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(crop,in:CGRect(x:0,y:0,width:crop.width,height:crop.height))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        RemoteMotionGlass.axisColors[axis].getRed(&r,green:&g,blue:&b,alpha:&a)
        let color = [r,g,b].map { Int(($0*255).rounded()) }
        let ink = stride(from:0,to:bytes.count,by:4).filter { offset in
          (0..<3).allSatisfy { abs(Int(bytes[offset+$0])-color[$0]) < 25 }
        }.count
        XCTAssertGreaterThanOrEqual(ink,12,"\(size), \(["X","Y","Z"][axis]) is covered by its halo")
      }
    }
  }
  @MainActor func testExportExactSizeBrowserFixtureMatrix() throws {
    guard ProcessInfo.processInfo.environment["REMOTE_V4_SCREENSHOTS"] == "1" else { return }
    let directory = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("RemoteV4QA")
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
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
    var manifest: [[String:Any]] = []
    for size in sizes { for hand in ["right","left"] { for state in [RemoteMotionStatus.live,.off,.denied,.stale] {
      for page in RemoteMotionGlass.Page.allCases {
        RemoteSettings.hand = hand; RemoteSettings.buttons = 2; RemoteSettings.stick = false
        let remote = RemoteView(frame:CGRect(origin:.zero,size:size)); remote.testSafeAreaInsets = .zero
        remote.selectedPage = page; remote.screen.player = "PLAYER · P1"
        remote.linkStatus = ControllerLinkStatus(state:.connected,roundTrip:12); remote.screen.connection = "LOCAL · 12 MS"
        remote.instruments = GamepadInstruments(["kind":"remote","instruments":["lcd":["RACKET DEMO","MOTION ON","SWING / FEED"]]])
        remote.configure(view:["buttons":[["id":"face.south","label":"Swing"],["id":"face.east","label":"Feed"]]])
        if state == .live { remote.sample(sample,history:history) } else { remote.motionStatus = state }
        let image = paint(remote)
        let name = "\(Int(size.width))x\(Int(size.height))-\(hand)-\(state)-\(page).png"
        try image.pngData()?.write(to:directory.appendingPathComponent(name))
        let l = RemoteLayout(size:size,safe:.zero,left:hand == "left",hasStick:false)
        func raw(_ r: CGRect) -> [String:CGFloat] { ["x":r.minX,"y":r.minY,"width":r.width,"height":r.height] }
        manifest.append(["file":name,"rects":["shell":raw(l.shell),"header":raw(l.lcd),"aim":raw(l.aim),"deck":raw(l.deck),
          "a":raw(l.a),"b":raw(l.b),"center":raw(l.center),"view":raw(l.view),"motion":raw(l.motion),"menu":raw(l.menu)],
          "lines":remote.motionGlass.paintedLines.map { ["text":$0.text,"rect":raw($0.rect),"size":$0.size] }])
      }
    } } }
    try JSONSerialization.data(withJSONObject:manifest,options:[.prettyPrinted,.sortedKeys]).write(to:directory.appendingPathComponent("manifest.json"))
    XCTAssertEqual(manifest.count,96)
  }
  @MainActor func testASwingOrFlickFlashIsOnScreenBeforeItFades() throws {
    // A window in the app's scene: one without a scene is never drawn, so its layers have no presentation.
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene:scene); window.frame = CGRect(x:0,y:0,width:932,height:430)
    defer { window.isHidden = true }
    let remote = RemoteView(frame:window.bounds); window.addSubview(remote); window.isHidden = false
    remote.layoutIfNeeded()
    let flash = try XCTUnwrap(remote.motionGlass.subviews.compactMap { $0 as? UILabel }.first)
    XCTAssertEqual(flash.layer.presentation()?.opacity ?? 0,0,accuracy:0.01)
    remote.gesture(RemoteMotion.Event(name:"swing",payload:["power":0.4]))
    XCTAssertEqual(flash.text,"SWING\n40%")
    CATransaction.flush()
    RunLoop.main.run(until:Date().addingTimeInterval(0.08))
    // It holds for 0.2 s, then fades; the fade used to start from the hidden state.
    XCTAssertGreaterThan(flash.layer.presentation()?.opacity ?? 0,0.9)
    RunLoop.main.run(until:Date().addingTimeInterval(0.7))
    XCTAssertLessThan(flash.layer.presentation()?.opacity ?? 1,0.05)
  }
}
