import UIKit
import XCTest
@testable import ControllerPlus

/// Build your own controller on the real pad: every part control presses what the developer kit
/// says it sends, buttons with no gamepad button travel as part-keys, the player's own choice is
/// three settings rows, and the painter's rules hold for the parts (effects stay off them, a held
/// control lights only itself, the glow follows the new silhouettes).
final class PartsTests: XCTestCase {
  static let combos: [PartsChoice] = PartsChoice.partIDs.flatMap { l in PartsChoice.partIDs.flatMap { r in PartsChoice.shoulderIDs.map { PartsChoice(left: l, right: r, shoulders: $0) } } }
  /// The browser controller's picture set (qa/parts/pictures) and the kit's pixel-test set.
  static let pictures: [(String, PartsChoice)] = [
    ("fighting", PartsChoice(left: "dpad", right: "buttons-6", shoulders: "none")),
    ("shortcuts", PartsChoice(left: "buttons-9", right: "buttons-9", shoulders: "lr-triggers")),
    ("left-handed", PartsChoice(left: "buttons-4", right: "dpad", shoulders: "lr")),
    ("mirrored", PartsChoice(left: "stick-buttons", right: "stick-dpad", shoulders: "lr-triggers")),
    ("stick-nine", PartsChoice(left: "stick", right: "buttons-9", shoulders: "lr")),
    ("one-hand", PartsChoice(left: "none", right: "buttons-2", shoulders: "none")),
    ("keypad-and-sticks", PartsChoice(left: "buttons-9-over-stick", right: "buttons-6-over-stick", shoulders: "lr-triggers")),
    ("dpad-over-stick", PartsChoice(left: "dpad-over-stick", right: "buttons-2-over-dpad", shoulders: "lr")),
  ]
  static let matrix: [PartsChoice] = [
    PartsChoice(left: "dpad", right: "buttons-6", shoulders: "none"), PartsChoice(left: "buttons-9", right: "buttons-9", shoulders: "lr-triggers"),
    PartsChoice(left: "stick-buttons", right: "stick-dpad", shoulders: "lr"), PartsChoice(left: "dpad", right: "dpad", shoulders: "none"),
    PartsChoice(left: "buttons-2", right: "buttons-4", shoulders: "lr"), PartsChoice(left: "stick", right: "buttons-9", shoulders: "none"),
    PartsChoice(left: "buttons-9-over-stick", right: "buttons-6-over-dpad", shoulders: "lr"), PartsChoice(left: "dpad-over-stick", right: "buttons-4-over-dpad", shoulders: "none"),
    PartsChoice(left: "buttons-2-over-dpad", right: "buttons-2-over-stick", shoulders: "lr-triggers"),
  ]
  @MainActor static func pad(_ parts: PartsChoice, size: CGSize = CGSize(width: 844, height: 390), compact: Bool = false, finish: String = "classic", triggers: PadLayout.Triggers = .inner) -> ControllerPad {
    PadLayout.Triggers.saved = triggers
    let p = ControllerPad(frame: CGRect(origin: .zero, size: size)); p.skinName = finish; p.animation = false
    p.parts = .init(choice: parts, compactBody: compact, start: true); p.layoutIfNeeded()
    return p
  }
  override func tearDown() { PadLayout.Triggers.saved = .inner; super.tearDown() }

  @MainActor func testAnalogTravelAndReleaseOnBothBodies() {
    for compact in [false, true] {
      let p = Self.pad(PartsChoice(left: "stick-buttons", right: "stick-dpad", shoulders: "lr"), compact: compact)
      guard let controls = p.layout.parts?.controls else { return XCTFail("Missing stick layout") }
      let sticks = controls.filter { $0.kind == .stick }
      XCTAssertEqual(sticks.count, 2)
      for c in sticks {
        let axis = c.control.sends == "stick.right" ? 2 : 0
        let points: [(CGFloat, Double)] = [(0.02, 0), (0.25, 0.193), (0.5, 0.45), (0.75, 0.737), (0.98, 1)]
        for (fraction, expected) in points {
          p.simulateTouches([CGPoint(x: c.center.x + c.radius! * fraction, y: c.center.y)])
          let state = p.pressedForTesting
          XCTAssertEqual(state.axes[axis], expected, accuracy: 0.002)
          XCTAssertEqual(state.axes[axis + 1], 0, accuracy: 0.001)
          XCTAssertEqual(state.axes[2 - axis], 0)
          if expected > 0 {
            let packet = Wire.encodeInput(state, seq: 1)
            XCTAssertEqual(packet[3] & 1, 1)
            if packet.count >= 10 { XCTAssertEqual(Double(packet[6 + axis]) / 127, expected, accuracy: 0.005) }
          }
        }
        p.simulateTouches([])
        XCTAssertTrue(p.pressedForTesting.axes.allSatisfy { $0 == 0 })
      }
    }
  }

  // MARK: Pressing

  /// Where a finger presses a control: a cap's centre, a D-pad's up arm, a stick pushed right.
  static func spot(_ c: PlacedPartControl) -> CGPoint {
    switch c.kind {
    case .button: return c.center
    case .dpad: return CGPoint(x: c.center.x, y: c.center.y - c.arm * 0.66)
    case .stick: return CGPoint(x: c.center.x + c.radius! * 0.6, y: c.center.y)
    }
  }
  /// Every combination (1730), on the layout a pad builds for it: the pad's screen is the same for
  /// every combination, so `PadLayout.parts` for that screen is the pad's own layout, and a touch
  /// lands on the first target under it (`ControllerPad.target`). Each control's own target must be
  /// that first target. The layouts are pure geometry, worked out on every core (the kit refits a
  /// crowded layout many times). Real pads then press every control and check what it sends: every
  /// part on each side and every shoulder row, in both bodies, in turns (`TestMatrix`;
  /// FULL_MATRIX=1 builds all 1730 as real pads), and each pad's targets must be the ones checked.
  @MainActor func testEveryPartControlPressesWhatTheKitSaysItSends() {
    let fit = Self.pad(Self.combos[0]).layout.screen
    let all = [false, true].flatMap { compact in Self.combos.filter { compact || $0.namedLayout == nil }.map { ($0, compact) } }
    var found = [(spots: Int, wrong: [String], targets: [PartsTarget])](repeating: (0, [], []), count: all.count)
    found.withUnsafeMutableBufferPointer { buffer in
      let out = buffer
      DispatchQueue.concurrentPerform(iterations: all.count) { @Sendable i in
        let (parts, compact) = all[i], name = parts.key + (compact ? " compact" : "")
        guard let l = PadLayout.parts(parts, compactBody: compact, start: true, triggers: .inner, screen: fit), let g = l.parts else { out[i] = (0, [name + " has no parts layout"], []); return }
        var wrong = [String]()
        if g.controls.map(\.id).sorted() != PartsGeometry.controls(parts, compact: compact).map(\.id).sorted() { wrong.append(name + ": not the kit's controls") }
        for c in g.controls where l.partTargets.first(where: { $0.contains(Self.spot(c)) })?.control != c.id { wrong.append("\(name) \(c.id) is not the first target under its press") }
        out[i] = (g.controls.count, wrong, l.partTargets)
      }
    }
    let layouts = found.count, spots = found.reduce(0) { $0 + $1.spots }, wrong = found.flatMap(\.wrong)
    XCTAssertEqual(layouts, 1730)
    XCTAssertEqual(wrong.count, 0, wrong.prefix(20).joined(separator: "\n"))
    let checked = Dictionary(uniqueKeysWithValues: zip(all.map { $0.0.key + ($0.1 ? " compact" : "") }, found.map(\.targets)))
    let rows = PartsChoice.partIDs.flatMap { left in [false, true].map { (left, $0) } }
    let columns = PartsChoice.partIDs.flatMap { right in PartsChoice.shoulderIDs.map { (right, $0) } }
    var pads = 0, presses = 0, seen = Set<String>()
    for ((left, compact), (right, shoulders)) in TestMatrix.pairs(rows, columns, each: 2) { autoreleasepool {
      let parts = PartsChoice(left: left, right: right, shoulders: shoulders)
      guard compact || parts.namedLayout == nil else { return }
      let p = Self.pad(parts, compact: compact), name = parts.key + (compact ? " compact" : "")
      guard let l = p.layout.parts else { return XCTFail(name + " has no parts layout") }
      XCTAssertEqual(p.layout.screen, fit, name)
      XCTAssertEqual(p.layout.partTargets, checked[name], "\(name): the pad's targets are the ones checked above")
      seen.formUnion(["left " + left, "right " + right, "shoulders " + shoulders].map { $0 + (compact ? " compact" : "") })
      var last = Controls(), held = [String]()
      p.onInput = { last = $0 }; p.onParts = { held = $0 }
      let expected = PartsGeometry.controls(parts, compact: compact)
      XCTAssertEqual(l.controls.map(\.id).sorted(), expected.map(\.id).sorted(), name)
      for c in l.controls {
        p.simulateTouches([Self.spot(c)])
        let on = (0..<16).filter { last.buttons[$0] > 0.5 }
        switch c.kind {
        case .button:
          if let i = StandardControls.index(c.control.sends) { XCTAssertEqual(on, [i], "\(name) \(c.id)"); XCTAssertEqual(held, [], "\(name) \(c.id)") }
          else { XCTAssertEqual(on, [], "\(name) \(c.id) is an extra"); XCTAssertEqual(held, [c.id], "\(name) \(c.id)") }
        case .dpad:
          if c.control.sends == "dpad" { XCTAssertEqual(on, [12], "\(name) \(c.id)") } else { XCTAssertEqual(on, [], name); XCTAssertEqual(last.axes[3], -1, accuracy: 1e-9, "\(name) \(c.id) steers the right stick") }
        case .stick:
          XCTAssertEqual(on, [], name)
          XCTAssertGreaterThan(last.axes[c.control.sends == "stick.right" ? 2 : 0], 0.5, "\(name) \(c.id)")
        }
        p.simulateTouches([])
        XCTAssertTrue(last.buttons.allSatisfy { $0 == 0 } && last.axes.allSatisfy { $0 == 0 }, "\(name) \(c.id) lets go")
        XCTAssertEqual(held, [], "\(name) \(c.id) lets go")
        presses += 1
      }
      // Every control has a VoiceOver element, under the name its cap shows.
      let ids = Set((p.accessibilityElements ?? []).compactMap { ($0 as? UIAccessibilityElement)?.accessibilityIdentifier })
      for c in l.controls where c.kind != .dpad { XCTAssertTrue(ids.contains(c.target), "\(name) \(c.target) is accessible") }
      pads += 1
    } }
    XCTAssertEqual(seen.count, 2 * (2 * PartsChoice.partIDs.count + PartsChoice.shoulderIDs.count), "every part on each side and every shoulder row, in both bodies")
    print("PARTS_PRESS \(layouts) layouts, \(spots) press points; \(pads) pads, \(presses) part controls pressed and released")
  }
  /// A game may rename or recolour its buttons in the middle of play: what the player holds stays
  /// held. Other controls are another pad, and everything is let go.
  @MainActor func testNewNamesLeaveHeldControlsAlone() throws {
    let p = ControllerPad(frame: CGRect(x: 0, y: 0, width: 844, height: 390)); p.animation = false
    var states = [Controls](), held = [[String]]()
    p.onInput = { states.append($0) }; p.onParts = { held.append($0) }
    func compact(_ a: String, move: String = "stick") -> CompactPad { CompactPad(move: move, labels: ["face.south": a, "face.east": "Dash"]) }
    p.compact = compact("Jump"); p.layoutIfNeeded()
    let stick = try XCTUnwrap(p.layout.leftStick), jump = try XCTUnwrap(p.layout.facePositions[2])
    let pushed = CGPoint(x: stick.x + p.layout.stickWell * 0.9, y: stick.y)
    p.simulateTouches([pushed, jump])
    XCTAssertGreaterThan(try XCTUnwrap(states.last).axes[0], 0.7); XCTAssertEqual(states.last?.buttons[0], 1)
    states = []
    p.compact = compact("Open"); p.layoutIfNeeded()
    let spoken = (p.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }.first { $0.accessibilityIdentifier == "face.south" }?.accessibilityLabel
    XCTAssertEqual(spoken?.localizedCaseInsensitiveContains("open"), true, spoken ?? "no key")
    p.simulateTouches([pushed, jump])
    XCTAssertTrue(states.allSatisfy { $0.axes[0] > 0.7 && $0.buttons[0] == 1 }, "nothing was let go")
    p.compact = compact("Open", move: "dpad"); p.layoutIfNeeded()
    XCTAssertEqual(states.last.map { ($0.axes + $0.buttons).allSatisfy { $0 == 0 } }, true, "another pad lets everything go")
    p.simulateTouches([]); p.compact = nil
    // A button with no gamepad button of its own, renamed and recoloured while it is down.
    func nines(_ name: String?, _ color: Int) -> ControllerPad.PartsRequest {
      var c = PartsChoice(left: "buttons-9", right: "buttons-9", shoulders: "none")
      if let name { c.names = ["part.left.5": name]; c.colors = ["part.left.5": color] }
      return .init(choice: c)
    }
    p.parts = nines("AX", 1); p.layoutIfNeeded(); held = []
    p.simulateTouches([try XCTUnwrap(p.layout.partControl("part.left.5")).center])
    XCTAssertEqual(held, [["part.left.5"]])
    p.parts = nines("BOW", 2); p.layoutIfNeeded()
    XCTAssertEqual(held, [["part.left.5"]], "still held")
    p.simulateTouches([]); XCTAssertEqual(held.last, [])
  }

  @MainActor func testTwoExtrasTravelInControlOrderAndTheSecondDpadSteersTheRightStick() {
    let p = Self.pad(PartsChoice(left: "buttons-9", right: "buttons-9", shoulders: "lr-triggers"))
    var held = [[String]](); p.onParts = { held.append($0) }
    let extras = PartsGeometry.extras(PartsChoice(left: "buttons-9", right: "buttons-9", shoulders: "lr-triggers"))
    XCTAssertEqual(extras, (1...9).map { "part.left.\($0)" } + (7...9).map { "part.right.\($0)" })
    let at = { (id: String) in p.layout.partControl(id)!.center }
    p.simulateTouches([at(extras[5])]); p.simulateTouches([at(extras[5]), at(extras[3])])
    XCTAssertEqual(held, [[extras[5]], [extras[3], extras[5]]], "in control order, whichever was pressed first")
    p.simulateTouches([]); XCTAssertEqual(held.last, [])
    // Rolling a thumb across the nine moves the press to the next button.
    let d = Self.pad(PartsChoice(left: "dpad", right: "dpad", shoulders: "none"))
    var last = Controls(); d.onInput = { last = $0 }
    let right = d.layout.partControl("part.right.dpad")!
    XCTAssertEqual(right.control.sends, "stick.right"); XCTAssertEqual(right.target, "part.right.dpad")
    d.simulateTouches([CGPoint(x: right.center.x + right.arm * 0.66, y: right.center.y - right.arm * 0.66)])
    XCTAssertEqual(last.axes[2], 0.7071, accuracy: 0.001); XCTAssertEqual(last.axes[3], -0.7071, accuracy: 0.001, "diagonals normalised")
    XCTAssertTrue(last.buttons.allSatisfy { $0 == 0 })
  }
  @MainActor func testANamedCombinationWithNamesKeepsTheBuiltInNumbers() throws {
    let vectors = PartsVectorTests.vectors, screen = PartsVectorTests.screen("phone")
    var fit = ScreenFit(); fit.size = CGSize(width: screen.width, height: screen.height); fit.scale = screen.scale; fit.side = screen.side; fit.bottom = screen.bottom
    var checked = 0
    for case let v as [String: Any] in vectors["layouts"] as! [Any] where v["named"] != nil {
      var choice = PartsVectorTests.choice(v["parts"] as! String); choice.names = ["part.right.1": "OK"]; choice.colors = ["part.right.2": 0]
      let style = v["triggerStyle"] as! String
      let l = try XCTUnwrap(PadLayout.parts(choice, compactBody: false, start: false, triggers: style == "stacked" ? .stacked : .inner, screen: fit))
      let g = try XCTUnwrap(l.parts)
      XCTAssertTrue(g.builtIn)
      let list = v["controls"] as! [[Any]]
      XCTAssertEqual(g.controls.map(\.id), list.map { $0[0] as! String }, choice.key)
      for (c, w) in zip(g.controls, list) {
        XCTAssertEqual(c.target, w[1] as? String)
        XCTAssertEqual(c.center.x, CGFloat((w[2] as! NSNumber).doubleValue), accuracy: 0.002, "\(choice.key) \(c.id)")
        XCTAssertEqual(c.center.y, CGFloat((w[3] as! NSNumber).doubleValue), accuracy: 0.002, "\(choice.key) \(c.id)")
        if let r = w[4] as? NSNumber { XCTAssertEqual(c.radius ?? -1, CGFloat(r.doubleValue), accuracy: 0.002, "\(choice.key) \(c.id) radius") }
      }
      XCTAssertEqual(g.controls.first { $0.id == "part.right.1" }?.control.name, "OK")
      XCTAssertEqual(g.controls.first { $0.id == "part.right.2" }?.control.color, 0)
      if let s = v["select"] as? [NSNumber] { XCTAssertEqual(l.select.x, CGFloat(s[0].doubleValue), accuracy: 0.002) }
      checked += 1
    }
    XCTAssertEqual(checked, 8)
  }

  // MARK: The game, the player and the computer

  @MainActor func testGamesAskForPartsAndTheButtonsWithNoGamepadButtonTravelAsPartKeys() async throws {
    let savedStyle = PadStyle.saved, savedOwn = OwnParts.saved
    defer { PadStyle.saved = savedStyle; OwnParts.saved = savedOwn }
    PadStyle.saved = .auto
    let controller = GameViewController(); controller.loadViewIfNeeded()
    defer { controller.session.close() }
    controller.view.frame = CGRect(x: 0, y: 0, width: 844, height: 390)
    let nines: [String: Any] = ["left": "buttons-9", "right": "buttons-9", "shoulders": "lr-triggers"]
    controller.render(["kind": "gamepad", "parts": nines, "completeControls": true]); controller.view.layoutIfNeeded()
    XCTAssertEqual(controller.pad.parts?.choice.key, "buttons-9+buttons-9+lr-triggers")
    var frames = [[String: Any]](), inputs = 0
    controller.session.captureEventSink = { frames.append($0) }
    controller.session.captureInputSink = { _ in inputs += 1 }
    let pad = controller.pad, extra = try XCTUnwrap(pad.layout.partControl("part.left.5"))
    func keys() -> [[String]] { frames.filter { $0["event"] as? String == "part-keys" }.compactMap { ($0["payload"] as? [String: Any])?["held"] as? [String] } }
    pad.simulateTouches([extra.center])
    XCTAssertEqual(keys(), [["part.left.5"]])
    let before = inputs
    try await Task.sleep(for: .milliseconds(950))
    XCTAssertGreaterThanOrEqual(keys().count, 3, "repeated every 400 ms while held")
    XCTAssertTrue(keys().allSatisfy { $0 == ["part.left.5"] })
    XCTAssertGreaterThanOrEqual(inputs - before, 2, "the input frame is kept alive with it")
    pad.simulateTouches([])
    XCTAssertEqual(keys().last, [], "released")
    let count = keys().count
    try await Task.sleep(for: .milliseconds(500))
    XCTAssertEqual(keys().count, count, "nothing more once let go")
    // Opening the menu lets go of everything once.
    pad.simulateTouches([extra.center]); XCTAssertEqual(keys().last, ["part.left.5"])
    controller.pad.onMenu?()
    XCTAssertEqual(keys().last, [], "the menu lets go")
    controller.pad.onMenu?()
    // An unknown request is ignored as a whole: the view's other fields apply.
    controller.render(["kind": "gamepad", "completeControls": true, "parts": ["left": "wheel", "right": "buttons-6", "shoulders": "lr"]])
    XCTAssertNil(controller.pad.parts); XCTAssertTrue(controller.pad.completeControls)
    // A built-in combination is today's layout on today's path.
    controller.render(["kind": "gamepad", "parts": ["left": "dpad", "right": "buttons-2", "shoulders": "lr"]])
    XCTAssertNil(controller.pad.parts); XCTAssertTrue(controller.pad.twoButtons); XCTAssertFalse(controller.pad.completeControls)
    // A compact view's parts go on the compact body, with START when it asks for it.
    controller.render(["kind": "gamepad", "layout": "compact", "start": true, "move": "dpad", "buttons": [["id": "face.south", "label": "A"]],
      "parts": ["left": "dpad", "right": "buttons-6", "shoulders": "lr"]]); controller.view.layoutIfNeeded()
    XCTAssertEqual(controller.pad.parts?.compactBody, true); XCTAssertEqual(controller.pad.layout.kind, .compact)
    XCTAssertTrue(controller.pad.layout.hasStart); XCTAssertFalse(controller.pad.layout.hasSelect)
    XCTAssertEqual(controller.effectiveParts().shoulders, "none")
  }
  @MainActor func testThePlayersOwnChoiceIsThreeRowsAndTheComputerHearsTheNearestLayout() throws {
    let savedStyle = PadStyle.saved, savedOwn = OwnParts.saved, savedMode = ControllerMode.saved
    defer { PadStyle.saved = savedStyle; OwnParts.saved = savedOwn; ControllerMode.saved = savedMode }
    PadStyle.saved = .auto; OwnParts.saved = nil; ControllerMode.saved = .gamepad
    let controller = GameViewController()
    defer { controller.session.close() }
    let six: [String: Any] = ["left": "dpad", "right": "buttons-6", "shoulders": "none"], nines: [String: Any] = ["left": "buttons-9", "right": "buttons-9", "shoulders": "lr-triggers"]
    controller.render(["kind": "gamepad", "parts": six])
    func rows() -> [[String: Any]] { controller.controllerSettings().compactMap(\.report) }
    func value(_ id: String) -> String? { rows().first { $0["id"] as? String == id }?["value"] as? String }
    let ids = rows().map { $0["id"] as! String }
    let at = try XCTUnwrap(ids.firstIndex(of: "layout"))
    XCTAssertEqual(Array(ids[at...(at + 3)]), ["layout", "part-left", "part-right", "part-shoulders"], "right after Layout")
    XCTAssertLessThanOrEqual(ids.count, 32, "every row fits the settings report")
    XCTAssertEqual([value("part-left"), value("part-right"), value("part-shoulders")], ["dpad", "buttons-6", "none"])
    let left = try XCTUnwrap(rows().first { $0["id"] as? String == "part-left" })
    XCTAssertEqual((left["options"] as? [[String]])?.map { $0[0] }, PartsChoice.partIDs)
    XCTAssertEqual(left["title"] as? String, "Left side"); XCTAssertEqual(left["help"] as? String, "What sits under your left thumb.")
    XCTAssertEqual(value("layout"), "auto")
    XCTAssertFalse((rows().first { $0["id"] as? String == "layout" }?["options"] as? [[String]] ?? []).contains { $0[0] == "parts" }, "Layout keeps its five values")
    XCTAssertNil(value("triggers"), "no Trigger position without L2 and R2")
    // The LCD names the parts with its short names.
    let lcd = { (id: String) in controller.controllerSettings().first { $0.id == id }!.row.value?() }
    XCTAssertEqual([lcd("part-left"), lcd("part-right"), lcd("part-shoulders")], ["D-pad", "6 buttons", "None"])
    // Setting one row keeps the rest of what is shown and makes it the player's own.
    controller.applyControllerSettings(["part-left": "buttons-4"])
    XCTAssertEqual([value("part-left"), value("part-right"), value("part-shoulders")], ["buttons-4", "buttons-6", "none"])
    XCTAssertEqual(PadStyle.saved, .parts); XCTAssertEqual(value("layout"), "full", "a computer that does not know parts hears the nearest built-in layout")
    XCTAssertEqual(lcd("layout"), "Your own")
    XCTAssertEqual(controller.pad.parts?.choice.key, "buttons-4+buttons-6+none")
    // A game's request no longer changes it: the player's choice wins.
    controller.render(["kind": "gamepad", "parts": nines])
    XCTAssertEqual(value("part-right"), "buttons-6")
    // A named combination is that layout; Follow the game returns to the game's parts.
    controller.applyControllerSettings(["part-left": "dpad", "part-right": "buttons-4", "part-shoulders": "lr"])
    XCTAssertEqual(PadStyle.saved, .classic); XCTAssertEqual(value("layout"), "classic"); XCTAssertNil(controller.pad.parts)
    controller.applyControllerSettings(["layout": "auto"])
    XCTAssertEqual(value("part-left"), "buttons-9"); XCTAssertEqual(value("triggers"), PadLayout.Triggers.saved.rawValue, "L2 and R2 are back")
    // A computer may only set a value the row offers, and setting what is shown changes nothing.
    controller.applyControllerSettings(["part-left": "wheel"]); XCTAssertEqual(PadStyle.saved, .auto)
    controller.applyControllerSettings(["part-left": "buttons-9", "part-shoulders": "lr-triggers"]); XCTAssertEqual(PadStyle.saved, .auto, "still Follow the game")
    // Other shapes have no part rows.
    ControllerMode.saved = .wheel
    XCTAssertFalse(controller.controllerSettings().contains { $0.id.hasPrefix("part-") })
  }

  /// Two parts on a side: the report has the side as one part, the phone's menu as a first part and
  /// the one under it.
  @MainActor func testASideIsChosenAsItsFirstPartAndTheOneUnderIt() throws {
    let saved = (PadStyle.saved, OwnParts.saved, ControllerMode.saved)
    defer { PadStyle.saved = saved.0; OwnParts.saved = saved.1; ControllerMode.saved = saved.2 }
    ControllerMode.saved = .gamepad; PadStyle.saved = .auto
    let controller = GameViewController()
    defer { controller.session.close() }
    controller.loadViewIfNeeded()
    controller.render(["kind": "gamepad", "parts": ["left": "buttons-9-over-stick", "right": "buttons-6-over-stick", "shoulders": "lr"]])
    func value(_ id: String) -> String? { controller.controllerSettings().compactMap(\.report).first { $0["id"] as? String == id }?["value"] as? String }
    func menu(_ id: String) -> [LCDMenu.Row] { controller.sideRows(controller.controllerSettings().first { $0.id == id }!) }
    func shown(_ id: String) -> [[String]] { menu(id).map { [$0.title, $0.value?() ?? ""] } }
    XCTAssertEqual([value("part-left"), value("part-right"), value("part-shoulders")], ["buttons-9-over-stick", "buttons-6-over-stick", "lr"])
    XCTAssertEqual(shown("part-left"), [["Left side", "9 buttons"], ["Left second part", "Stick"]])
    XCTAssertEqual(shown("part-right"), [["Right side", "6 buttons"], ["Right second part", "Stick"]])
    // The pad draws both parts of each side: two sticks that click, nine and six buttons.
    let controls = try XCTUnwrap(controller.pad.layout.parts).controls
    XCTAssertEqual(controls.filter { $0.kind == .stick }.map { [$0.target, $0.control.press ?? ""] }, [["stick.left", "stick.left.press"], ["stick.right", "stick.right.press"]])
    XCTAssertEqual(controls.filter { $0.kind == .button }.count, 15)
    // The second row turns the stick under the nine into a D-pad, then into nothing.
    menu("part-left")[1].action(1); XCTAssertEqual(value("part-left"), "buttons-9-over-dpad"); XCTAssertEqual(PadStyle.saved, .parts)
    // A new first part keeps what is under it.
    menu("part-left")[0].action(-1); XCTAssertEqual(value("part-left"), "buttons-6-over-dpad")
    menu("part-left")[1].action(1); XCTAssertEqual(value("part-left"), "buttons-6"); XCTAssertEqual(shown("part-left"), [["Left side", "6 buttons"], ["Left second part", "Nothing"]])
    // Nothing goes under nothing.
    menu("part-left")[0].action(1); menu("part-left")[0].action(1); XCTAssertEqual(value("part-left"), "none"); XCTAssertEqual(shown("part-left"), [["Left side", "Nothing"]])
    // A stick over a D-pad and four buttons over a stick are the two parts every phone has always had.
    menu("part-left")[0].action(1); menu("part-left")[0].action(1); menu("part-left")[1].action(1)
    XCTAssertEqual(value("part-left"), "stick-dpad"); XCTAssertEqual(shown("part-left"), [["Left side", "Stick"], ["Left second part", "D-pad"]])
    menu("part-right")[0].action(-1); XCTAssertEqual(value("part-right"), "stick-buttons"); XCTAssertEqual(shown("part-right"), [["Right side", "4 buttons"], ["Right second part", "Stick"]])
    XCTAssertEqual(value("layout"), "full")
    // A computer sets a side to one of the new parts by its id; one the row does not offer changes nothing.
    controller.applyControllerSettings(["part-left": "dpad-over-stick"]); XCTAssertEqual(value("part-left"), "dpad-over-stick")
    controller.applyControllerSettings(["part-left": "buttons-9-over-buttons-2"]); XCTAssertEqual(value("part-left"), "dpad-over-stick")
    XCTAssertEqual(controller.pad.parts?.choice.key, "dpad-over-stick+stick-buttons+lr")
  }

  // MARK: Pictures

  /// The browser controller's set: six combinations in three finishes at 844 x 390 points, one
  /// pixel per point (to compare pixel for pixel with qa/parts/pictures) and three (to look at).
  /// PARTS_OUT names a host folder.
  @MainActor func testCapturePartsPictures() throws {
    guard let out = ProcessInfo.processInfo.environment["PARTS_OUT"] else { throw XCTSkip("PARTS_OUT is not set") }
    let dir = URL(fileURLWithPath: out); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for finish in ["classic", "graphite", "crystal"] { for (name, parts) in Self.pictures { try autoreleasepool {
      let p = Self.pad(parts, finish: finish)
      p.player = "ADA"; p.connectionText = "Game server · 30 ms"; p.hint = ""
      p.linkStatus = ControllerLinkStatus(state: .connected, roundTrip: 30)
      for scale in [1, 3] as [CGFloat] {
        let px = BodyGlowTests.picture(p, scale: scale), w = Int(p.bounds.width * scale), h = Int(p.bounds.height * scale)
        let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(px) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        try UIImage(cgImage: image).pngData()!.write(to: dir.appendingPathComponent("phone-\(name)-\(finish)-844x390\(scale == 1 ? "" : "-3x").png"))
      }
    } } }
    // The compact body a game can ask for, with its parts drawn at 0.9 of their size.
    for (name, parts) in [Self.pictures[0], Self.pictures[4], Self.pictures[3]] {
      let p = Self.pad(parts, compact: true, finish: "graphite"); p.player = "ADA"; p.connectionText = "Game server · 30 ms"
      p.linkStatus = ControllerLinkStatus(state: .connected, roundTrip: 30)
      let px = BodyGlowTests.picture(p, scale: 3), w = Int(p.bounds.width * 3), h = Int(p.bounds.height * 3)
      let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(px) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
      try UIImage(cgImage: image).pngData()!.write(to: dir.appendingPathComponent("compact-\(name)-graphite-3x.png"))
    }
    // Held: every control of the fighting and the shortcuts layouts lit, for the report.
    for (name, parts) in Self.pictures.prefix(2) {
      let p = Self.pad(parts, finish: "classic"); p.player = "ADA"; p.connectionText = "Game server · 30 ms"
      p.showPartsHeld(p.layout.parts!.controls.filter { $0.kind == .button }.map(\.id))
      let px = BodyGlowTests.picture(p, scale: 3), w = Int(p.bounds.width * 3), h = Int(p.bounds.height * 3)
      let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(px) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
      try UIImage(cgImage: image).pngData()!.write(to: dir.appendingPathComponent("held-\(name)-classic-3x.png"))
    }
  }

  // MARK: The painter's rules on the parts (as the looks and glow runners check them)

  @MainActor static func rgba(_ p: ControllerPad, scale: CGFloat = 1) -> [UInt8] { BodyGlowTests.picture(p, scale: scale) }
  static func most(_ a: [UInt8], _ b: [UInt8], _ width: Int, at p: CGPoint) -> Int {
    var most = 0
    for dy in -2...2 { for dx in -2...2 {
      let i = ((Int(p.y.rounded()) + dy) * width + Int(p.x.rounded()) + dx) * 4
      for k in 0..<3 { most = max(most, abs(Int(a[i + k]) - Int(b[i + k]))) }
    } }
    return most
  }
  /// Every control of every part, held alone, lights where it is and nowhere else: every
  /// combination of the matrix in one of four finishes, each finish on two or three of them
  /// (FULL_MATRIX=1 paints every pair).
  @MainActor func testEveryPartControlLightsOnlyItselfWhenHeld() {
    var cases = 0, controls = 0, expected = 0, failures = [String](), seen = Set<String>()
    for (parts, finish) in TestMatrix.pairs(Self.matrix, ["classic", "graphite", "crystal", "synthwave"], each: 1) { autoreleasepool {
      seen.insert(parts.key); seen.insert(finish); expected += PartsGeometry.controls(parts, compact: false).count
      let p = Self.pad(parts, size: CGSize(width: 920, height: 460), finish: finish), l = p.layout.parts!, w = 920
      let idle = Self.rgba(p)
      // Where to look: a cap's centre, a D-pad's up arm, a stick's cap.
      func look(_ c: PlacedPartControl) -> CGPoint { (c.kind == .dpad ? CGPoint(x: c.center.x, y: c.center.y - c.arm * 0.6) : c.center).applying(CGAffineTransform(scaleX: p.layout.screen.scale, y: p.layout.screen.scale)) }
      for c in l.controls {
        p.showPartsHeld([c.id]); let held = Self.rgba(p)
        let r = c.kind == .button ? c.cap * 0.72 : 0
        let around = [c.center] + (r > 0 ? [CGPoint(x: c.center.x - r, y: c.center.y), CGPoint(x: c.center.x + r, y: c.center.y), CGPoint(x: c.center.x, y: c.center.y - r)] : [])
        let spots = c.kind == .button ? around.map { $0.applying(CGAffineTransform(scaleX: p.layout.screen.scale, y: p.layout.screen.scale)) } : [look(c)]
        let where_ = "\(finish) \(parts.key) \(c.id)"
        if spots.map({ Self.most(idle, held, w, at: $0) }).max()! < 24 { failures.append(where_ + ": no visible press") }
        for other in l.controls where other.id != c.id {
          // A button that sends a stick's click holds that click: the stick shows it, as it should.
          if other.kind == .stick && c.control.sends == (other.control.sends ?? "") + ".press" { continue }
          if Self.most(idle, held, w, at: look(other)) > 3 { failures.append(where_ + ": the press shows on " + other.id) }
        }
        p.showPartsHeld([]); controls += 1
      }
      cases += 1
    } }
    print("PARTS_PRESSED \(cases) cases, \(controls) controls, \(failures.count) failures")
    XCTAssertTrue(failures.isEmpty, failures.prefix(30).joined(separator: "\n"))
    XCTAssertEqual(seen, Set(Self.matrix.map(\.key) + ["classic", "graphite", "crystal", "synthwave"]), "every combination and every finish")
    // Every control the kit lists for those combinations was held.
    XCTAssertEqual(controls, expected); XCTAssertGreaterThanOrEqual(controls, 50)
  }
  /// The body's finish effects never change a part control's pixels, idle or held: every effect
  /// finish on combinations of the matrix, every combination idle and held in three of them
  /// (FULL_MATRIX=1 paints every finish on every combination).
  @MainActor func testFinishEffectsStayOffEveryPart() throws {
    func layers(_ layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(layers) }
    var pairs = 0, samples = 0, failures = [String](), seen = Set<String>()
    let effects = PadTheme.all.filter { $0.fx != .none }
    let cases = Self.matrix.flatMap { parts in [false, true].map { (parts, $0) } }
    for ((parts, held), finish) in TestMatrix.pairs(cases, effects, each: 3) { autoreleasepool {
      seen.insert(finish.id)
      let p = Self.pad(parts, size: CGSize(width: 1000, height: 450), finish: finish.id); p.animation = true; p.layoutIfNeeded()
      if held { p.showPartsHeld(p.layout.parts!.controls.map(\.id)) }
      let k = p.layout.screen.scale, l = p.layout.parts!
      var points = l.controls.flatMap { c -> [CGPoint] in
        switch c.kind {
        case .button: return [CGPoint(x: c.center.x - c.cap * 0.28, y: c.center.y - c.cap * 0.2)]
        case .dpad: return [c.center, CGPoint(x: c.center.x + l.pods[c.element].recess * 0.85, y: c.center.y)]
        case .stick: return [c.center, CGPoint(x: c.center.x + l.pods[c.element].well * 0.88, y: c.center.y)]
        }
      }
      // The dishes, plates and grooves between the caps.
      for e in l.pods where e.type == .buttons { points.append(e.shape == .nine ? CGPoint(x: e.center.x + e.pitch / 2, y: e.center.y) : CGPoint(x: e.center.x, y: e.center.y - e.cap * 0.1)) }
      points = points.map { $0.applying(CGAffineTransform(scaleX: k, y: k)) }
      for time in [0.3, 0.6] {
        for l in layers(p.bodyEffectLayer) { for key in l.animationKeys() ?? [] {
          if let a = l.animation(forKey: key) as? CABasicAnimation, a.keyPath == "locations", let from = a.fromValue as? [Double], let to = a.toValue as? [Double] { l.setValue(zip(from, to).map { $0 + ($1 - $0) * time }, forKey: "locations") }
        } }
        p.bodyEffectLayer.isHidden = false; let on = Self.rgba(p)
        p.bodyEffectLayer.isHidden = true; let off = Self.rgba(p)
        p.bodyEffectLayer.isHidden = false
        for at in points where Self.most(on, off, 1000, at: at) > 0 { failures.append("\(finish.id) \(parts.key) held=\(held) t=\(time) at \(Int(at.x)),\(Int(at.y))") }
        pairs += 1; samples += points.count * 25
      }
    } }
    print("PARTS_LOOKS \(pairs) image pairs, \(samples) control pixel samples, \(failures.count) failures")
    XCTAssertTrue(failures.isEmpty, failures.prefix(30).joined(separator: "\n"))
    XCTAssertEqual(seen, Set(effects.map(\.id)), "every effect finish")
  }
  /// The glow behind the body against its contract on the parts' silhouettes (a shoulder-less one
  /// has no flaps), in dark, light and clear finishes; holding the shoulders changes no screen pixel.
  @MainActor func testTheGlowFollowsThePartsSilhouettes() {
    var failures = [String](), cases = 0, worst = BodyGlowTests.Measure(), seen = Set<String>()
    worst.near = 255
    // Every combination in two of the finishes, every finish on several combinations; the
    // geometry is the combination's, whatever the finish (FULL_MATRIX=1 paints every pair).
    var geometry: (key: BodyGlowTests.Outline, geometry: BodyGlowTests.Geometry)?
    let finishes = ["classic", "graphite", "snow", "crystal", "smoke", "neon", "carbon"]
    for (parts, finish) in TestMatrix.pairs(Self.matrix + Self.pictures.map(\.1), finishes, each: 2) { autoreleasepool {
      seen.insert(finish)
      let p = Self.pad(parts, size: CGSize(width: 874, height: 402), finish: finish)
      XCTAssertEqual(p.glow.silhouette.count, parts.shoulders == "none" ? 1 : 3, parts.key + " silhouette")
      let key = BodyGlowTests.outline(p)
      if geometry?.key != key { geometry = (key, BodyGlowTests.geometry(p, scale: 2)) }
      let g = geometry!.geometry, m = BodyGlowTests.measure(g, BodyGlowTests.picture(p, scale: 2), color: BodyGlowTests.rgb(BodyGlow.color(PadTheme.named(finish))))
      worst.near = min(worst.near, m.near); worst.far = max(worst.far, m.far); worst.profileWorst = max(worst.profileWorst, m.profileWorst); worst.lowShare = max(worst.lowShare, m.lowShare); worst.longestLow = max(worst.longestLow, m.longestLow)
      var why = [String]()
      if m.near < 30 { why.append(String(format: "8 points %.1f", m.near)) }
      if m.far >= 6 { why.append(String(format: "60 points %.1f", m.far)) }
      if m.profileWorst > 4 { why.append(String(format: "profile %.1f", m.profileWorst)) }
      if m.lowShare > 0.08 || m.longestLow > 48 { why.append(String(format: "body against glow %.1f%%, %.0f points", m.lowShare * 100, m.longestLow)) }
      if parts.shoulders != "none" {
        let idle = BodyGlowTests.picture(p, scale: 2); p.showPressed([4, 5, 6, 7]); let pressed = BodyGlowTests.picture(p, scale: 2); p.showReleased([4, 5, 6, 7])
        var changed = 0
        for i in 0..<(g.width * g.height) where g.points[i] >= 0 && g.clear[i] && (idle[i * 4] != pressed[i * 4] || idle[i * 4 + 1] != pressed[i * 4 + 1] || idle[i * 4 + 2] != pressed[i * 4 + 2]) { changed += 1 }
        if changed > 0 { why.append("\(changed) screen pixels change with the shoulders held") }
      }
      if !why.isEmpty { failures.append("\(finish) \(parts.key): " + why.joined(separator: ", ")) }
      cases += 1
    } }
    XCTAssertEqual(seen, Set(finishes), "every finish")
    print(String(format: "PARTS_GLOW %d cases at 2x: least 8-point luminance %.1f, most 60-point %.1f, worst profile %.1f, body against glow most %.1f%%, longest %.0f points; %d failures", cases, worst.near, worst.far, worst.profileWorst, worst.lowShare * 100, worst.longestLow, failures.count))
    XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
  }
}
