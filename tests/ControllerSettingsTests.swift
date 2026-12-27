import XCTest
@testable import ControllerPlus

final class ControllerSettingsTests: XCTestCase {
  @MainActor func testGameReadoutsUpdateExistingScreensAndPreserveInput() {
    let controller = GameViewController()
    defer { controller.session.close() }
    let instruments: [String: Any] = ["lcd": ["SPD 240 ALT 1200", "RINGS 4/8", "RING ACCEPTED"], "attitude": ["roll": 35, "pitch": 12], "rpm": 0.8]
    controller.render(["kind": "gamepad", "hint": "Keep flying", "instruments": instruments])
    let pad = controller.pad, screen = pad.screen
    XCTAssertEqual(screen.gameLines, instruments["lcd"] as? [String])
    let flight = FlightView()
    defer { flight.removeFromSuperview() }
    flight.pose(roll: -0.5, pitch: 0.5, throttle: 0.6)
    var input: Controls?
    flight.onInput = { input = $0 }
    flight.instruments = GamepadInstruments(["kind": "gamepad", "instruments": instruments])
    XCTAssertEqual(flight.screen.gameLines, screen.gameLines)
    XCTAssertNil(input, "Game readouts must not emit controller input")
    controller.render(["kind": "gamepad", "hint": "Keep flying", "instruments": ["lcd": NSNull(), "attitude": NSNull()]])
    XCTAssertTrue(controller.pad === pad); XCTAssertTrue(controller.pad.screen === screen)
    XCTAssertNil(screen.gameLines)
    flight.instruments = GamepadInstruments()
    XCTAssertNil(flight.screen.gameLines)
  }
  private let keys = ["controller-mode", "controller.layout", "controller.triggers", "controller-skin", "controller-look", "controller-looks", "controller-effects", "controller-labels",
    "press.sound", "press.haptics", "feedback.sound", "feedback.vibration", "feedback.strength", "wheel.tilt", "wheel.range",
    "motion.smoothing.v2", "wheel.deadzone", "flight.tilt", "flight.invert", "flight.range", "flight.trigger", "stick.relative", "stick.tick", "trigger.drag"]
  private var saved: [String: Any] = [:]
  override func setUp() {
    super.setUp()
    for key in keys { saved[key] = UserDefaults.standard.object(forKey:key); UserDefaults.standard.removeObject(forKey:key) }
    // simctl's pre-install mute defaults can live outside the app container. Set the logical
    // factory values explicitly; --capture silences the simulator's actual audio output.
    UserDefaults.standard.set("click", forKey:"press.sound")
    UserDefaults.standard.set(true, forKey:"feedback.sound")
  }
  override func tearDown() {
    for key in keys {
      if let value = saved[key] { UserDefaults.standard.set(value,forKey:key) }
      else { UserDefaults.standard.removeObject(forKey:key) }
    }
    saved = [:]
    super.tearDown()
  }
  private func printable(_ value: String, max: Int) -> Bool {
    !value.isEmpty && value.utf16.count <= max && value.unicodeScalars.allSatisfy {
      ![.control,.format,.surrogate,.privateUse,.unassigned].contains($0.properties.generalCategory)
    }
  }
  @MainActor func testOptionalStickAndTriggerSettings() {
    let controller = GameViewController()
    defer { controller.session.close() }
    controller.applyControllerSettings(["stick-origin":"relative","stick-tick":"on","trigger-drag":"on"])
    XCTAssertTrue(MotionSettings.relativeStick && MotionSettings.centerTick && MotionSettings.analogTrigger)
    controller.applyControllerSettings(["mode":"flight","flight-trigger":"off"])
    XCTAssertFalse(MotionSettings.triggerThrottle)
    let flight = FlightView()
    var input = Controls()
    flight.onInput = { input = $0 }
    flight.restoreThrottle(0.7)
    XCTAssertEqual(input.axes[3],-0.7)
    XCTAssertEqual(input.buttons[7],0)
  }
  @MainActor func testDefaultRowsMatchMenuAndDesktopLimits() throws {
    let controller = GameViewController()
    defer { controller.session.close() }
    let choices = controller.controllerSettings(proAvailable:false), rows = choices.compactMap(\.report)
    let expected = ["mode":"gamepad", "layout":"auto", "finish":"classic", "effects":"on", "labels":"auto",
      "button-sound":"click", "button-haptics":"2", "game-rumble":"on", "game-sounds":"on", "steering":"off", "pixel-fx":"off", "stick-origin":"fixed", "stick-tick":"off", "trigger-drag":"off",
      "look-body":"classic", "look-buttons":"classic", "look-screen":"finish:classic", "look-effect":"none", "look-surprise":"random", "look-save":"save",
      // Your own colours and the surface (Pro): as designed and Glossy until chosen.
      "look-colours":"designed", "look-surface":"glossy",
      // Build your own controller: the parts the pad shows (Follow the game, no game: the D-pad layout).
      "part-left":"dpad", "part-right":"buttons-4", "part-shoulders":"lr"]
    XCTAssertEqual(Dictionary(uniqueKeysWithValues:rows.map { ($0["id"] as! String,$0["value"] as! String) }),expected)
    for choice in choices {
      let row = try XCTUnwrap(choice.report), options = try XCTUnwrap(row["options"] as? [[String]])
      XCTAssertEqual(choice.row.title,row["title"] as? String); XCTAssertEqual(choice.row.help,row["help"] as? String)
      // The LCD names parts with its short names (the browser controller's PART_SHORT and SHOULDER_SHORT).
      let short = choice.id.hasPrefix("part-") ? (PartsChoice.partShort[row["value"] as? String ?? ""] ?? PartsChoice.shoulderShort[row["value"] as? String ?? ""]) : nil
      XCTAssertEqual(choice.row.value?(),short ?? options.first(where:{ $0[0] == row["value"] as? String })?[1])
      XCTAssertNotNil(choice.id.range(of:"^[a-z][a-z0-9-]{0,31}$",options:.regularExpression))
      XCTAssertTrue(printable(choice.title,max:32)); XCTAssertTrue(printable(choice.help,max:160))
      XCTAssertLessThanOrEqual(options.count,96)
      for option in options { XCTAssertEqual(option.count,2); XCTAssertTrue(printable(option[0],max:32)); XCTAssertTrue(printable(option[1],max:48)) }
    }
    XCTAssertLessThanOrEqual(rows.count,32)
    let finish = try XCTUnwrap(choices.first(where:{ $0.id == "finish" }))
    XCTAssertEqual(finish.report?["options"] as? [[String]],PadTheme.all.filter { !$0.pro }.map { [$0.id,$0.name] } + [["mix","Mix"]])
    // Pro sound packs and Pixel FX are not offered to the computer without Pro.
    let sound = try XCTUnwrap(choices.first(where:{ $0.id == "button-sound" }))
    XCTAssertEqual((sound.report?["options"] as? [[String]])?.map { $0[0] },["off","click","retro"])
    let pixels = try XCTUnwrap(choices.first(where:{ $0.id == "pixel-fx" }))
    XCTAssertEqual((pixels.report?["options"] as? [[String]])?.map { $0[0] },["off"])
    XCTAssertFalse(finish.apply("neon",fromComputer:true))
    XCTAssertEqual(controller.pad.skinName,"classic")
    let pro = try XCTUnwrap(controller.controllerSettings(proAvailable:true).first(where:{ $0.id == "finish" }))
    XCTAssertEqual(pro.report?["options"] as? [[String]],PadTheme.all.map { [$0.id,$0.name] } + [["mix","Mix"]])
  }
  @MainActor func testSetsUseMenuSettersPersistAndIgnoreUnknownValues() throws {
    let controller = GameViewController()
    defer { controller.session.close() }
    controller.applyControllerSettings(["layout":"full", "triggers":"stacked", "labels":"standard", "effects":"off",
      "button-sound":"off", "button-haptics":"0", "game-rumble":"off", "game-sounds":"off", "unknown":"on"])
    XCTAssertEqual(PadStyle.saved,.full); XCTAssertTrue(controller.pad.completeControls)
    XCTAssertEqual(PadLayout.Triggers.saved,.stacked); XCTAssertTrue(controller.pad.standardLabels)
    XCTAssertFalse(controller.pad.animation); XCTAssertEqual(PressFeedback.sound,.off); XCTAssertEqual(PressFeedback.haptics,0)
    XCTAssertEqual(UserDefaults.standard.object(forKey:"controller-effects") as? Bool,false)
    XCTAssertEqual(UserDefaults.standard.object(forKey:"feedback.sound") as? Bool,false)
    XCTAssertEqual(UserDefaults.standard.object(forKey:"feedback.vibration") as? Bool,false)
    let layout = try XCTUnwrap(controller.controllerSettings().first(where:{ $0.id == "layout" }))
    layout.row.action(1)
    XCTAssertEqual(PadStyle.saved,.classic); XCTAssertFalse(controller.pad.completeControls)
    XCTAssertFalse(controller.controllerSettings().contains { $0.id == "triggers" })
    let hostile = [UInt32(0x202e),0x41,0x200b,0x0a,0x1f600].compactMap(UnicodeScalar.init).map(String.init).joined()
    controller.applyControllerSettings(["layout":hostile, "mode":"unknown", "labels":true, "effects":1, "triggers":"inner", hostile:"on"])
    XCTAssertEqual(PadStyle.saved,.classic); XCTAssertEqual(ControllerMode.saved,.gamepad)
    XCTAssertEqual(PadLayout.Triggers.saved,.stacked); XCTAssertTrue(controller.pad.standardLabels); XCTAssertFalse(controller.pad.animation)
    controller.applyControllerSettings(["mode":"wheel", "steering":"drag", "wheel-turn":"135", "smoothing":"3", "dead-zone":"0.05"])
    XCTAssertEqual(ControllerMode.saved,.wheel); XCTAssertFalse(MotionSettings.tiltSteering); XCTAssertEqual(MotionSettings.wheelRange,135)
    XCTAssertEqual(MotionSettings.smoothing,3); XCTAssertEqual(MotionSettings.deadzone,0.05)
    XCTAssertFalse(controller.controllerSettings().contains { ["layout","triggers","flying"].contains($0.id) })
    controller.applyControllerSettings(["mode":"flight", "flying":"drag", "pitch":"inverted", "sensitivity":"25", "smoothing":"1", "wheel-turn":"180"])
    XCTAssertEqual(ControllerMode.saved,.flight); XCTAssertFalse(MotionSettings.tiltFlight); XCTAssertTrue(MotionSettings.invertPitch)
    XCTAssertEqual(MotionSettings.flightRange,25); XCTAssertEqual(MotionSettings.smoothing,1); XCTAssertEqual(MotionSettings.wheelRange,135)
    XCTAssertFalse(controller.controllerSettings().contains { ["layout","triggers","steering","wheel-turn","dead-zone"].contains($0.id) })
  }
  @MainActor func testNegotiationDebounceReconnectionAndOldServers() async throws {
    let controller = GameViewController(), channel = controller.session.settings
    defer { controller.session.close() }
    var frames: [[String:Any]] = []
    channel.rows = { controller.controllerSettings().compactMap(\.report) }
    channel.apply = { controller.applyControllerSettings($0) }
    channel.send = { frames.append($0) }
    for offered in [nil,0,true,"1"] as [Any?] {
      channel.welcome(offered)
      channel.receive(["layout":"full"]); channel.changed()
      try await Task.sleep(for:.milliseconds(140))
      XCTAssertTrue(frames.isEmpty); XCTAssertEqual(PadStyle.saved,.auto)
    }
    channel.welcome(1,peer:"pc",trusted:true)
    XCTAssertEqual(frames.count,1); XCTAssertEqual(frames[0]["type"] as? String,"settings")
    channel.receive(["layout":"full", "unknown":"x"])
    channel.receive(["labels":"standard"])
    XCTAssertEqual(PadStyle.saved,.full); XCTAssertTrue(controller.pad.standardLabels)
    XCTAssertEqual(frames.count,1)
    try await Task.sleep(for:.milliseconds(180))
    XCTAssertEqual(frames.count,2)
    let rows = try XCTUnwrap(frames.last?["settings"] as? [[String:Any]])
    XCTAssertTrue(rows.contains { $0["id"] as? String == "layout" && $0["value"] as? String == "full" })
    channel.receive(["layout":"bad"])
    try await Task.sleep(for:.milliseconds(160))
    XCTAssertEqual(frames.count,3); XCTAssertEqual(PadStyle.saved,.full)
    channel.changed(); controller.session.close()
    try await Task.sleep(for:.milliseconds(140))
    XCTAssertEqual(frames.count,3); XCTAssertFalse(channel.enabled)
    channel.welcome(1,peer:"pc",trusted:true)
    XCTAssertEqual(frames.count,4)
    channel.welcome(nil); channel.receive(["layout":"classic"])
    try await Task.sleep(for:.milliseconds(140))
    XCTAssertEqual(frames.count,4); XCTAssertEqual(PadStyle.saved,.full)
  }
  @MainActor func testFaceLabelsFollowGameAndPlayerPreferenceOnEveryController() throws {
    let controller = GameViewController()
    defer { controller.session.close(); controller.pad.mirror?.removeFromSuperview() }
    let labels = ["face.south":"B", "face.east":"A", "face.west":"X1", "face.north":"Y"]
    controller.render(["kind":"gamepad", "labels":"standard", "faceLabels":labels])
    XCTAssertEqual((0..<4).map(controller.pad.letter),["B","A","X1","Y"])
    let wheel = WheelView(), flight = FlightView()
    controller.pad.mirror = wheel
    XCTAssertEqual((0..<4).map(wheel.letter),["B","A","X1","Y"])
    controller.pad.mirror = flight
    XCTAssertEqual((0..<4).map(flight.letter),["B","A","X1","Y"])
    // Game-provided letters describe the actual inputs and override the player's lettering.
    controller.applyControllerSettings(["labels":"classic"])
    XCTAssertEqual((0..<4).map(controller.pad.letter),["B","A","X1","Y"])
    XCTAssertEqual(flight.letter(2),"X1")
    controller.applyControllerSettings(["labels":"standard"])
    XCTAssertEqual(controller.pad.letter(0),"B")
    controller.applyControllerSettings(["labels":"auto"])
    XCTAssertEqual(controller.pad.letter(0),"B")
    // A game can also name the keys with words of up to eight characters, as in the browser.
    let words = ["face.south":"PRIZE", "face.east":"GO 2X", "face.west":"A", "face.north":"BACK-UPS"]
    controller.render(["kind":"gamepad", "labels":"standard", "faceLabels":words])
    XCTAssertEqual((0..<4).map(controller.pad.letter),["PRIZE","GO 2X","A","BACK-UPS"])
    XCTAssertEqual((0..<4).map(flight.letter),["PRIZE","GO 2X","A","BACK-UPS"])
    controller.applyControllerSettings(["labels":"playstation"])
    XCTAssertEqual((0..<4).map { controller.pad.legend($0) },[.text("PRIZE"),.text("GO 2X"),.shape(.cross),.text("BACK-UPS")],"With shapes shown, words stay words")
    let named = try XCTUnwrap(controller.pad.accessibilityElements).compactMap { $0 as? UIAccessibilityElement }
    XCTAssertEqual(named.first(where:{ $0.accessibilityIdentifier == "face.south" })?.accessibilityLabel,"Button PRIZE")
    controller.applyControllerSettings(["labels":"auto"])
    for bad in ["", "abc", "Prize", "NINE LONG", " GO", "-GO", "GO!", [UInt32(0x41),0x0a].compactMap(UnicodeScalar.init).map(String.init).joined(), [UInt32(0x41),0x202e].compactMap(UnicodeScalar.init).map(String.init).joined(),String(UnicodeScalar(0xff21)!)] {
      var invalid = labels; invalid["face.south"] = bad
      XCTAssertNil(FaceLabels.of(invalid))
    }
    XCTAssertNil(FaceLabels.of(["face.south":"A"]))
    controller.render(["kind":"gamepad", "labels":"standard", "faceLabels":["face.south":"B"]])
    XCTAssertEqual(controller.pad.letter(0),"A")
    let elements = try XCTUnwrap(controller.pad.accessibilityElements).compactMap { $0 as? UIAccessibilityElement }
    XCTAssertEqual(elements.first(where:{ $0.accessibilityIdentifier == "face.south" })?.accessibilityLabel,"Button A")
  }
  func testPlayerLabelFollowsOnlyTheCurrentControllerView() {
    XCTAssertEqual(GamepadInstruments.playerLabel(in: ["kind": "gamepad", "playerLabel": "P1 RED"]), "P1 RED")
    XCTAssertEqual(GamepadInstruments.playerLabel(in: ["kind": "remote", "playerLabel": "P2 BLUE"]), "P2 BLUE")
    XCTAssertNil(GamepadInstruments.playerLabel(in: ["kind": "waiting", "playerLabel": "P1 RED"]))
    XCTAssertNil(GamepadInstruments.playerLabel(in: ["kind": "remote", "playerLabel": "BAD\nLABEL"]))
    XCTAssertNil(GamepadInstruments.playerLabel(in: ["kind": "gamepad"]))
  }

  @MainActor func testInstrumentsNeverInventGameState() {
    let flight = FlightView(), wheel = WheelView()
    defer { flight.removeFromSuperview(); wheel.removeFromSuperview() }
    flight.pose(pitch:-1,throttle:0)
    XCTAssertFalse(flight.stallWarning)
    flight.pose(throttle:1)
    XCTAssertTrue(flight.afterburnerOn); XCTAssertFalse(flight.stallWarning)
    flight.instruments = GamepadInstruments(["kind":"gamepad", "instruments":["stall":true]])
    XCTAssertTrue(flight.stallWarning)
    flight.pose(pitch:0,throttle:0.5)
    XCTAssertTrue(flight.stallWarning)
    flight.instruments = GamepadInstruments(["kind":"gamepad"])
    XCTAssertFalse(flight.stallWarning)
    wheel.pose(gas:1)
    XCTAssertEqual(wheel.shiftLights,Array(repeating:true,count:10)); XCTAssertFalse(wheel.instruments.shift)
    wheel.instruments = GamepadInstruments(["kind":"gamepad", "instruments":["rpm":0.3]])
    XCTAssertEqual(wheel.shiftLights,Array(repeating:true,count:3) + Array(repeating:false,count:7))
    wheel.instruments = GamepadInstruments(["kind":"gamepad", "instruments":["rpm":0.3, "shift":true]])
    XCTAssertEqual(wheel.shiftLights,Array(repeating:true,count:10))
    XCTAssertEqual(wheel.instruments.wheelLights(gas:1,attract:false,chase:0,blink:false),Array(repeating:false,count:10))
    for value in [true,"0.3",Double.nan,Double.infinity,-0.1,1.1] as [Any] {
      XCTAssertNil(GamepadInstruments(["kind":"gamepad","instruments":["rpm":value]]).rpm)
    }
    for value in [1,"true",NSNull()] as [Any] {
      let instruments = GamepadInstruments(["kind":"gamepad", "instruments":["stall":value,"shift":value]])
      XCTAssertFalse(instruments.stall); XCTAssertFalse(instruments.shift)
    }
    wheel.instruments = GamepadInstruments(["kind":"surface", "instruments":["rpm":0.9,"shift":true]])
    wheel.pose(gas:0)
    XCTAssertEqual(wheel.instruments.wheelLights(gas:0,attract:true,chase:1,blink:false).filter { $0 }.count,2)
  }
}
