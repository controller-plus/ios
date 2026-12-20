import XCTest
@testable import ControllerPlus

final class SDKFeaturesTests: XCTestCase {
  @MainActor func testLongBadgesOnNarrowKeysStillRenderEveryKey() {
    for (width,height) in [(79.0,38.0),(62,38),(132,44)] { for shape in ["paddle","screen"] {
      let format = UIGraphicsImageRendererFormat(); format.scale = 2; format.opaque = true
      let size = CGSize(width:(width+20)*8+40,height:height+64)
      let image = UIGraphicsImageRenderer(size:size,format:format).image { context in
        context.cgContext.setFillColor(UIColor.hex("#b9b5ac").cgColor); context.cgContext.fill(CGRect(origin:.zero,size:size))
        for i in 0..<8 {
          var key = SurfaceKey(id:"undo-\(i)",label:"UNDO",icon:"undo")
          key.badge = String(repeating:"W",count:12)
          SurfacePaint.key(context.cgContext,key,CGRect(x:20+CGFloat(i)*(width+20),y:32,width:width,height:height),.classic,shape:shape)
        }
      }
      XCTAssertNotNil(image.cgImage)
      let attachment = XCTAttachment(image:image)
      attachment.name = "narrow-badges-\(shape)-\(Int(width))x\(Int(height))"; attachment.lifetime = .keepAlways; add(attachment)
    } }
  }
  @MainActor func testComputerPairingAndKeptSeatsSkipTheFirstNamePrompt() throws {
    let pin = String(repeating: "ab", count: 32)
    let computer = "http://192.168.1.20:4320/join#v=1&room=ABCD12&token=" + String(repeating: "t", count: 24) + "&tlsPort=4321&pin=" + pin
    let game = "https://controller.plus/join#v=1&room=WXYZ99&token=" + String(repeating: "g", count: 24)
    XCTAssertTrue(ControllerSession.skipsNamePrompt(computer), "a computer's pairing code never waits for a name")
    XCTAssertFalse(ControllerSession.skipsNamePrompt(game), "a new game asks for a name first")
    XCTAssertFalse(ControllerSession.skipsNamePrompt("not a link"))
    // A game this phone already has a kept seat in: come straight back.
    let parsed = try Pairing(game)
    let key = parsed.endpoint.absoluteString + "/" + parsed.room + "#system-trust"
    defer { SeatStore.write(key, nil) }
    SeatStore.write(key, "kept-seat")
    XCTAssertTrue(ControllerSession.skipsNamePrompt(game))
  }
  @MainActor func testMenuDPadNeverChangesASettingWhileRockingUpAndDown() {
    // One finger rocking from up (-90°) to down (90°), a little left of centre, crosses the left side (180°).
    var vertical = false, pressed = Set<Int>()
    let path: [CGFloat] = [-90, -100, -120, -140, -160, 180, 160, 140, 120, 100, 90]
    for angle in path { pressed.formUnion(ControllerPad.menuDirections(ControllerPad.dpadDirections(angle: angle, console: true), vertical: &vertical)) }
    XCTAssertTrue(pressed.isDisjoint(with: [14, 15]), "rocking up and down must not press left or right: \(pressed)")
    XCTAssertTrue(pressed.isSuperset(of: [12, 13]))
    // A fresh finger on the left changes the setting, even near the diagonal.
    var fresh = false
    XCTAssertEqual(ControllerPad.menuDirections(ControllerPad.dpadDirections(angle: 140, console: true), vertical: &fresh), [14])
    // In play the D-pad keeps its diagonals; menus have four directions.
    XCTAssertEqual(ControllerPad.dpadDirections(angle: -135, console: false), [14, 12])
    XCTAssertEqual(ControllerPad.dpadDirections(angle: -135, console: true).count, 1)
  }
  func testSimulatorBuildCanKeepASeatInTheKeychain() {
    let key = "sdk-features-test-"+UUID().uuidString
    defer { SeatStore.write(key,nil) }
    SeatStore.write(key,"local-test-seat")
    XCTAssertEqual(SeatStore.read(key),"local-test-seat")
  }
  @MainActor func testNameEntryLimitsTheFieldTo24Characters() {
    let controller = GameViewController(), field = UITextField()
    defer { controller.session.close() }
    field.text = String(repeating:"A",count:24)
    XCTAssertFalse(controller.textField(field,shouldChangeCharactersIn:NSRange(location:24,length:0),replacementString:"B"))
    XCTAssertTrue(controller.textField(field,shouldChangeCharactersIn:NSRange(location:23,length:1),replacementString:"B"))
    field.text = String(repeating:"😀",count:12)
    XCTAssertFalse(controller.textField(field,shouldChangeCharactersIn:NSRange(location:24,length:0),replacementString:"A"))
    XCTAssertEqual(PlayerName.clean(String(repeating:"😀",count:20)),String(repeating:"😀",count:12))
    XCTAssertEqual(PlayerName.clean("  Deniz Yılmaz  "),"Deniz Yılmaz")
  }
  private func fixture() -> [String: Any] {
    ["v":1,"id":"features","root":["type":"column","children":[
      ["type":"lcd","id":"score","entry":true,"title":"Round","text":"Question","tips":["Press blue now","Try the other answer"],"timer":["left":30,"total":30]],
      ["type":"canvas","event":"stroke"],
      ["type":"keyboard","charset":"digits","slots":4],
      ["type":"keys","keys":[["id":"hit","label":"Hit","button":0],["id":"pick","label":"Pick","toggle":"choice","event":"pick"]]]
    ]]]
  }
  func testFinalTextLimitsAndWholeQuizAnswers() throws {
    let n = try XCTUnwrap(SurfaceModel.normalize(["v":1,"root":["type":"column","children":[
      ["type":"lcd","title":String(repeating:"T",count:90),"text":String(repeating:"Q",count:520),"sub":String(repeating:"S",count:270),
       "tips":[String(repeating:"I",count:270)],"flash":["text":String(repeating:"F",count:130)],"meter":["label":String(repeating:"M",count:30)],"secret":true,"cover":String(repeating:"C",count:90)],
      ["type":"keys","keys":[["label":String(repeating:"L",count:100)],["label":"Four slices for each friend"]]]
    ]]]))
    let lcd = n.root.children[0]
    XCTAssertEqual(lcd.title.count,80); XCTAssertEqual(lcd.text.count,512); XCTAssertEqual(lcd.sub.count,256)
    XCTAssertEqual(lcd.tips.first?.count,256); XCTAssertEqual(lcd.flash?.text.count,120)
    XCTAssertEqual(lcd.meter?.label.count,24); XCTAssertEqual(lcd.cover.count,80)
    XCTAssertEqual(n.root.children[1].keys[0].label.count,96)
    XCTAssertEqual(n.root.children[1].keys[1].label,"Four slices for each friend")
  }
  func testTimedWirePreservesEveryEarlierFieldAndWrapsAtTheTail() {
    var controls = Controls(); controls.axes = [0.25,-0.5,0.75,-1]; controls.buttons[6] = 0.3
    controls.motion = ["gyro":[1,2,3],"accel":[4,5,6],"orientation":[0,0,0,1]]
    let old = Wire.encodeInput(controls,seq:42), timed = Wire.encodeInput(controls,seq:42,at:4294967303.9)
    XCTAssertEqual(old.count,32); XCTAssertEqual(timed.count,36)
    XCTAssertEqual(timed[3],old[3]|32)
    var beforeTail = Data(timed.dropLast(4)); beforeTail[3] &= ~32
    XCTAssertEqual(beforeTail,old); XCTAssertEqual(Array(timed.suffix(4)),[7,0,0,0])
    XCTAssertEqual(Wire.encodeInput(Controls(),seq:1).count,6)
    XCTAssertEqual(Wire.encodeInput(Controls(),seq:1,at:0).count,10)
    XCTAssertEqual(Wire.encodeInput(Controls(),seq:1,at:Double.nan).count,6)
  }
  @MainActor func testPacerKeepsQueuedTouchTimeAndRepeatedSnapshot() async throws {
    let pacer = InputPacer(); defer { pacer.stop() }
    pacer.timing = true
    pacer.pacing = InputPacer.Pacing(minInterval:0.08,repeats:[],refresh:0.12,ping:2,reliableEdges:false,settle:0.08)
    var packets: [Data] = [], times: [Double] = []
    pacer.send = { data,_,_ in packets.append(data); times.append(pacer.snapshotAt) }
    var controls = Controls(); controls.axes[0] = 0.25
    pacer.update(controls,at:100)
    controls.axes[0] = 0.75; pacer.update(controls,at:200)
    pacer.update(controls,at:9999)
    try await Task.sleep(for:.milliseconds(110))
    XCTAssertEqual(times.prefix(2),[100,200])
    try await Task.sleep(for:.milliseconds(130))
    XCTAssertEqual(packets.last,packets.dropLast().last)
    XCTAssertEqual(times.last,200)
    controls.buttons[0] = 1; pacer.update(controls,at:300)
    XCTAssertEqual(times.last,300)
  }
  @MainActor func testPatchKeepsEntryPaperHeldInputAndAccessibilityIdentity() throws {
    let surface = GameSurfaceView(frame:CGRect(x:0,y:0,width:874,height:402))
    defer { surface.stop() }
    XCTAssertTrue(surface.show(fixture()))
    let parts = try XCTUnwrap(surface.layout?.parts)
    let board = try XCTUnwrap(parts.first { $0.node.type == "keyboard" })
    let digit = try XCTUnwrap(surface.boardKeys(board).first { $0.key.kind == "char" })
    surface.activate(.init(kind:.board,node:board.node,rect:digit.rect,id:digit.key.id,board:digit.key))
    let typed = surface.text.value
    let paper = try XCTUnwrap(parts.first { $0.node.type == "canvas" })
    let start = CGPoint(x:paper.rect.midX,y:paper.rect.midY)
    let drawingTarget = GameSurfaceView.Target(kind:.draw,node:paper.node,rect:paper.rect,id:paper.path)
    surface.beginDrawing(start,drawingTarget); surface.moveDrawing([CGPoint(x:start.x+20,y:start.y+10)],drawingTarget)
    surface.finishDrawing(paper.node)
    let grid = try XCTUnwrap(parts.first { $0.node.type == "keys" })
    let hit = try XCTUnwrap(SurfaceModel.keyGrid(grid.node,grid.rect).first)
    let point = CGPoint(x:hit.rect.midX,y:hit.rect.midY)
    var held: [Bool] = []; surface.onButton = { _,down in held.append(down) }
    surface.beginTouch(1,at:point)
    let element = (surface.accessibilityElements as? [UIAccessibilityElement])?.first { $0.accessibilityIdentifier == "surface.key.hit" }
    let patch: [String: Any] = ["surface":"features","parts":["score":["title":"Score","text":String(repeating:"Q",count:512),"sub":"Keep going","meter":["label":"Combo","value":12],"flash":["text":"Perfect","id":"perfect-1"]]],
      "keys":["hit":["label":"Four slices for each friend","badge":"100","badgeTone":"good","disabled":true,"color":"#22aa55"],"pick":["selected":true]]]
    XCTAssertTrue(surface.patch(patch))
    XCTAssertEqual(surface.text.value,typed); XCTAssertEqual(surface.strokes.count,1)
    XCTAssertEqual(held,[true]); XCTAssertEqual(surface.toggles["choice"],"pick")
    XCTAssertEqual(surface.layout?.parts.map(\.rect),parts.map(\.rect))
    XCTAssertTrue(element === (surface.accessibilityElements as? [UIAccessibilityElement])?.first { $0.accessibilityIdentifier == "surface.key.hit" })
    XCTAssertEqual(element?.accessibilityLabel,"Four slices for each friend"); XCTAssertEqual(element?.accessibilityValue,"100")
    XCTAssertTrue(element?.accessibilityTraits.contains(.notEnabled) == true)
    XCTAssertEqual(surface.desc?.root.children[0].meter?.max,1)
    surface.endTouch(1,at:point); XCTAssertEqual(held,[true,false])
    XCTAssertTrue(surface.patch(["surface":"features","parts":["score":["sub":NSNull(),"meter":NSNull(),"flash":NSNull()]],"keys":["hit":["label":NSNull(),"disabled":NSNull(),"badge":NSNull(),"color":NSNull()],"pick":["selected":NSNull()]]]))
    XCTAssertEqual(surface.desc?.root.children[0].sub,""); XCTAssertNil(surface.desc?.root.children[0].meter)
    XCTAssertNil(surface.toggles["choice"]); XCTAssertNil(element?.accessibilityValue)
  }
  func testPatchesNearTheByteLimitCountBytesLikeTheSDK() throws {
    // An inline image's base64 is full of "/": the SDK's budget (JSON.stringify) counts one byte
    // each, JSONSerialization's default escaping two. A valid near-limit surface must still patch.
    let image = "data:image/png;base64," + String(repeating: "Ab/9", count: 3300)
    func surface(_ text: String) -> [String: Any] {
      ["v":1,"id":"badge-panel","root":["type":"column","children":[["type":"lcd","id":"score","text":text],["type":"keys","shape":"screen","keys":[["id":"hit","label":"Hit","button":0,"image":image]]]]]]
    }
    let size = { (o: [String: Any]) in (try? JSONSerialization.data(withJSONObject: o, options: .withoutEscapingSlashes).count) ?? 0 }
    let original = surface(String(repeating: "A", count: max(0, min(512, 13_950 - size(surface(""))))))
    XCTAssertLessThanOrEqual(size(original), 13_960)
    XCTAssertNotNil(SurfaceModel.normalize(original))
    let next = try XCTUnwrap(SurfaceModel.patched(original, ["surface":"badge-panel","keys":["hit":["badge":"100"]]]))
    let keys = ((next["root"] as? [String: Any])?["children"] as? [[String: Any]])?[1]["keys"] as? [[String: Any]]
    XCTAssertEqual(keys?.first?["badge"] as? String, "100")
  }
  func testInvalidPatchIsAtomicAndWrongSurfaceIgnored() throws {
    let original = fixture()
    for patch: [String: Any] in [
      ["surface":"other","parts":["score":["text":"Bad"]]],
      ["surface":"features","parts":["missing":["text":"Bad"]]],
      ["surface":"features","parts":["score":["text":"Changed"]],"keys":["hit":["button":3]]],
      ["surface":"features","keys":["hit":["label":String(repeating:"W",count:97)]]],
      ["surface":"features","parts":["score":["meter":["value":true]]]],
      ["surface":"features","parts":["score":["flash":["tone":"purple"]]]],
      ["surface":"features","keys":["__proto__":["label":"Bad"]]]
    ] { XCTAssertNil(SurfaceModel.patched(original,patch)) }
    var duplicate = original
    duplicate["root"] = ["type":"column","children":[["type":"lcd","id":"score"],["type":"lcd","id":"score"]]]
    XCTAssertNil(SurfaceModel.patched(duplicate,["surface":"features","parts":["score":["text":"Bad"]]]))
    XCTAssertEqual((try XCTUnwrap(SurfaceModel.normalize(original))).root.children[0].text,"Question")
  }
  @MainActor func testSettingsCancellationFinishesStrokeAndReleasesKey() throws {
    let surface = GameSurfaceView(frame:CGRect(x:0,y:0,width:874,height:402)); defer { surface.stop() }
    XCTAssertTrue(surface.show(fixture()))
    let paper = try XCTUnwrap(surface.layout?.parts.first { $0.node.type == "canvas" })
    let p = CGPoint(x:paper.rect.midX,y:paper.rect.midY)
    surface.beginTouch(1,at:p)
    surface.moveDrawing([CGPoint(x:p.x+30,y:p.y+20)],try XCTUnwrap(surface.target(p)))
    let grid = try XCTUnwrap(surface.layout?.parts.first { $0.node.type == "keys" })
    let key = try XCTUnwrap(SurfaceModel.keyGrid(grid.node,grid.rect).first)
    var held: [Bool] = [], strokes: [[String: Any]] = []
    surface.onButton = { _,down in held.append(down) }
    surface.onEvent = { name,payload in if name == "stroke" { strokes.append(payload) } }
    surface.beginTouch(2,at:CGPoint(x:key.rect.midX,y:key.rect.midY))
    surface.cancelTouches()
    XCTAssertEqual(held,[true,false]); XCTAssertEqual(surface.strokes.count,1); XCTAssertNil(surface.drawing)
    XCTAssertEqual((strokes.last?["points"] as? [[Double]])?.count,2)
  }
  @MainActor func testLiveAccessibleTipsFlashTimerAndSecretToggle() throws {
    let surface = GameSurfaceView(frame:CGRect(x:0,y:0,width:874,height:402)); defer { surface.stop() }
    XCTAssertTrue(surface.show(["v":1,"id":"live","root":["type":"lcd","id":"lcd","text":"Private role","tips":["Press blue now"],"timer":["left":30,"total":30],"secret":true]]))
    func elements() -> [UIAccessibilityElement] { surface.accessibilityElements as? [UIAccessibilityElement] ?? [] }
    var toggle = try XCTUnwrap(elements().first { $0.accessibilityIdentifier == "surface.secret-toggle" })
    XCTAssertEqual(toggle.accessibilityLabel,"Reveal secret")
    XCTAssertFalse(elements().contains { $0.accessibilityLabel?.contains("Private role") == true || $0.accessibilityIdentifier?.hasPrefix("surface.timer") == true })
    XCTAssertTrue(toggle.accessibilityActivate())
    toggle = try XCTUnwrap(elements().first { $0.accessibilityIdentifier == "surface.secret-toggle" })
    XCTAssertEqual(toggle.accessibilityLabel,"Hide secret")
    XCTAssertTrue(elements().contains { $0.accessibilityLabel?.contains("Press blue now") == true })
    surface.captureTime = 1.2; surface.resume()
    XCTAssertEqual(elements().first { $0.accessibilityIdentifier?.hasPrefix("surface.timer") == true }?.accessibilityValue,"29 seconds remaining")
    XCTAssertTrue(surface.patch(["surface":"live","parts":["lcd":["flash":["text":"Correct answer","id":"one"]]]]))
    XCTAssertTrue(elements().contains { $0.accessibilityLabel?.contains("Correct answer") == true })
    surface.suspend()
    XCTAssertFalse(elements().contains { $0.accessibilityLabel?.contains("Private role") == true || $0.accessibilityIdentifier?.hasPrefix("surface.timer") == true })
    XCTAssertEqual(elements().first { $0.accessibilityIdentifier == "surface.secret-toggle" }?.accessibilityLabel,"Reveal secret")
  }
  @MainActor func testCompactAutoAndPlayerOverrides() throws {
    let defaults = UserDefaults.standard, keys = ["controller.layout","controller-mode"]
    let saved = keys.map { defaults.object(forKey:$0) }
    defer { for (i,key) in keys.enumerated() { if let value = saved[i] { defaults.set(value,forKey:key) } else { defaults.removeObject(forKey:key) } } }
    PadStyle.saved = .auto; ControllerMode.saved = .gamepad
    let controller = GameViewController(); defer { controller.session.close() }
    controller.render(["kind":"gamepad","layout":"compact","buttons":[["id":"face.south","label":"Jump"]],"captions":["face.south":"Jump"]])
    XCTAssertEqual(controller.pad.compact?.labels,["face.south":"Jump"])
    let setting = try XCTUnwrap(controller.controllerSettings(proAvailable:false).first { $0.id == "layout" })
    XCTAssertTrue(setting.apply("full",fromComputer:true)); XCTAssertNil(controller.pad.compact); XCTAssertTrue(controller.pad.completeControls)
    XCTAssertTrue(setting.apply("classic",fromComputer:true)); XCTAssertNil(controller.pad.compact); XCTAssertFalse(controller.pad.completeControls)
    XCTAssertTrue(setting.apply("auto",fromComputer:true)); XCTAssertNotNil(controller.pad.compact)
  }
  @MainActor func testCompactVoiceOverUsesStandardButtonsAndWholeCaptions() throws {
    let pad = ControllerPad(frame:CGRect(x:0,y:0,width:667,height:375))
    pad.compact = CompactPad(move:"dpad",labels:["face.south":"Jump"],start:true)
    pad.captions = ["face.south":"Jump","dpad":"Move around the arena"]
    pad.layoutIfNeeded()
    var sent: [Controls] = []; pad.onInput = { sent.append($0) }
    defer { pad.reset() }
    let elements = try XCTUnwrap(pad.accessibilityElements).compactMap { $0 as? UIAccessibilityElement }
    let face = try XCTUnwrap(elements.first { $0.accessibilityIdentifier == "face.south" })
    XCTAssertEqual(face.accessibilityLabel,"Button Jump")
    XCTAssertTrue(face.accessibilityActivate()); XCTAssertEqual(sent.last?.buttons[0],1)
    let start = try XCTUnwrap(elements.first { $0.accessibilityIdentifier == "menu.start" })
    XCTAssertTrue(start.accessibilityActivate()); XCTAssertEqual(sent.last?.buttons[9],1)
    XCTAssertFalse(elements.contains { $0.accessibilityIdentifier == "menu.select" || $0.accessibilityIdentifier == "stick.right" })
    XCTAssertTrue(elements.first { $0.accessibilityIdentifier == "dpad.right" }?.accessibilityLabel?.contains("Move around the arena") == true)
  }

  /// Ink Heist's drawing screen: a strip LCD with a timer and a meter in its side column. The meter's label and cells sit
  /// under the timer's bar (gy + gh / 2) and stay on the glass, at every strip height up to the large LCD.
  func testStripLCDMeterRowSitsUnderTheTimerBar() {
    for gh in stride(from: CGFloat(40), through: 170, by: 2) {
      let gy: CGFloat = 22, pad = max(8, gh * 0.12), small = min(12, gh * 0.15), barBottom = gy + gh * 0.5 + max(3, min(6, gh * 0.06))
      let base = SurfacePaint.meterBaseline(gy: gy, gh: gh, pad: pad, stacked: false, side: 180, timer: true, statsTop: 0, timerBlock: 0, small: small)
      XCTAssertGreaterThanOrEqual(base - small * 0.9, barBottom, "glass \(gh): the meter row stays under the timer's bar")
      XCTAssertLessThanOrEqual(base, gy + gh, "glass \(gh): the meter row stays on the glass")
    }
  }
}
