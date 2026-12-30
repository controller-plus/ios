import UIKit
import XCTest
@testable import ControllerPlus

/// A game's own big buttons on the Wheel and the Flight stick, the larger keys of the regular ones, and
/// a game's own list on the menu pad. What a view may say, every pinned place and the speed of the
/// wheels are the browser controller's (src/cockpit.mjs, web/surface-layout.mjs, web/cockpit-paint.mjs),
/// and the cases of its own test (tests/cockpit.test.mjs) are among these.
final class CockpitTests: XCTestCase {
  private final class Finger: UITouch {
    var position = CGPoint.zero
    override var timestamp: TimeInterval { 1 }
    override func location(in view: UIView?) -> CGPoint { position }
  }
  private var hadMode = false, ownMode = ControllerMode.gamepad, stays = true
  override func setUp() {
    super.setUp()
    hadMode = ControllerMode.ownChosen; ownMode = ControllerMode.own; stays = MotionSettings.gasStays
    MotionSettings.gasStays = true
  }
  override func tearDown() {
    ControllerMode.game = nil
    if hadMode { ControllerMode.own = ownMode } else { UserDefaults.standard.removeObject(forKey: "controller-mode") }
    MotionSettings.gasStays = stays
    super.tearDown()
  }

  // MARK: What a view may say

  /// A view as it arrives: in JSON a true and a null have classes of their own.
  private func view(_ parts: String, kind: String = "gamepad") throws -> [String: Any] {
    let json = try JSONSerialization.jsonObject(with: Data("{\"kind\":\"\(kind)\",\(parts)}".utf8))
    return try XCTUnwrap(json as? [String: Any], parts)
  }
  /// A view's left buttons as they are kept: number, name, look and charge needed.
  private func left(_ json: String) throws -> [String] {
    let read = Cockpit(try view("\"cockpit\":{\"left\":\(json)}"))
    return (read?.left ?? []).map { "\($0.button) \($0.label) \($0.look.rawValue) \($0.needs)" }
  }
  func testAUsableButtonIsKeptAndAWrongOneLeftOut() throws {
    let cases: [(String, [String])] = [
      (#"{"button":"face.west","label":" DRIFT ","look":"tire"}"#, ["2 DRIFT tire 0.0"]),
      (#"[{"button":"face.south","label":"BOOST","look":"boost","needs":0.3},{"button":"shoulder.left","label":"HORN","look":"fire"}]"#, ["0 BOOST boost 0.3", "4 HORN fire 0.0"]),
      (#"[{"button":"menu.select","label":"CAMERA"},{"button":"stick.right.press","label":"TENLETTERS"}]"#, ["8 CAMERA plain 0.0", "11 TENLETTERS plain 0.0"]),
      // Two on a side at most, and the wrong ones do not count.
      (#"[{"button":"face.east","label":"A"},{"button":"face.west","label":"B"},{"button":"face.north","label":"C"}]"#, ["1 A plain 0.0", "2 B plain 0.0"]),
      (#"[{"button":"face.east","label":""},7,null,{"button":"face.west","label":"B"},{"button":"face.west","label":"AGAIN"},{"button":"face.north","label":"C"}]"#, ["2 B plain 0.0", "3 C plain 0.0"]),
      // The triggers are the pedals, START has its own key and the arrows belong to menus.
      (#"{"button":"trigger.right","label":"GAS"}"#, []), (#"{"button":"trigger.left","label":"BRAKE"}"#, []),
      (#"{"button":"menu.start","label":"START"}"#, []), (#"{"button":"dpad.up","label":"UP"}"#, []),
      (#"{"button":"face.middle","label":"GO"}"#, []), (#"{"button":0,"label":"GO"}"#, []), (#"{"label":"GO"}"#, []),
      // A button without a usable name is no button.
      (#"{"button":"face.east"}"#, []), (#"{"button":"face.east","label":"   "}"#, []), (#"{"button":"face.east","label":"ELEVENCHARS"}"#, []),
      (#"{"button":"face.east","label":7}"#, []), (#"{"button":"face.east","label":true}"#, []), (#"{"button":"face.east","label":["GO"]}"#, []),
      (#"{"button":"face.east","label":null}"#, []), (#"{"button":"face.east","label":"GO\nON"}"#, []), (#"{"button":"face.east","label":"GO\tON"}"#, []),
      (#""face.east""#, []), ("7", []), ("true", []), ("null", []), ("[]", []), ("{}", []), (#"[[{"button":"face.east","label":"GO"}]]"#, []),
      // A look or a charge the phone does not know leaves the button.
      (#"{"button":"shoulder.left","label":" HORN ","look":"gold","needs":7}"#, ["4 HORN plain 0.0"]),
      (#"{"button":"face.east","label":"GO","look":"rocket"}"#, ["1 GO plain 0.0"]), (#"{"button":"face.east","label":"GO","look":3}"#, ["1 GO plain 0.0"]),
      (#"{"button":"face.east","label":"GO","needs":1}"#, ["1 GO plain 1.0"]), (#"{"button":"face.east","label":"GO","needs":1.5}"#, ["1 GO plain 0.0"]),
      (#"{"button":"face.east","label":"GO","needs":-0.1}"#, ["1 GO plain 0.0"]), (#"{"button":"face.east","label":"GO","needs":true}"#, ["1 GO plain 0.0"]),
      (#"{"button":"face.east","label":"GO","needs":"0.3"}"#, ["1 GO plain 0.0"]), (#"{"button":"face.east","label":"GO","needs":null}"#, ["1 GO plain 0.0"]),
    ]
    for (json, kept) in cases { XCTAssertEqual(try left(json), kept, json) }
    // Letters nobody sees could make two names look alike: a zero-width space, a turned reading direction.
    for hidden: Int in [0x200B, 0x202E, 0x00AD] {
      let letter = try XCTUnwrap(UnicodeScalar(hidden)), word = "GO" + String(letter)
      XCTAssertEqual(try left("{\"button\":\"face.east\",\"label\":\"\(word)\"}"), [], String(hidden, radix: 16))
    }
  }
  func testACockpitNeedsAUsableButtonAndAGamepadView() throws {
    let go = #"{"button":"face.east","label":"GO"}"#
    for json in ["null", "[]", "{}", "7", #""wheel""#, #"{"left":null,"right":[]}"#, #"{"left":{"button":"face.west"}}"#, "[\(go)]",
      #"{"left":[{"button":"trigger.left","label":"BRAKE"},{"button":"menu.start","label":"START"},{"button":"dpad.up","label":"UP"}]}"#] {
      XCTAssertNil(Cockpit(try view("\"cockpit\":\(json)")), json)
    }
    XCTAssertNil(Cockpit(try view("\"cockpit\":{\"left\":\(go)}", kind: "remote")))
    XCTAssertNil(Cockpit(try view(#""title":"Couch Party""#)))
    let drift = #"{"button":"face.west","label":"DRIFT","look":"tire"}"#, boost = #"{"button":"face.south","label":"BOOST","look":"boost","needs":0.3}"#
    let fire = #"{"button":"face.south","label":"FIRE","look":"fire"}"#, steady = #"{"button":"face.west","label":"STEADY"}"#
    XCTAssertEqual(Cockpit(try view("\"cockpit\":{\"left\":\(drift),\"right\":\(boost)}")), Self.car)
    XCTAssertEqual(Cockpit(try view("\"cockpit\":{\"right\":[\(fire),\(steady)]}")), Cockpit(right: [Self.fire, CockpitButton(button: 2, label: "STEADY")]))
    XCTAssertEqual(Cockpit(try view("\"cockpit\":{\"left\":\(drift),\"right\":[\(drift),\(boost),\(fire),\(steady)]}")), Self.car, "a button stands once")
    // The same button on both sides is the left one's. A third one that was left out is free.
    let three = #"[{"button":"face.north","label":"A"},{"button":"face.west","label":"B"},{"button":"face.east","label":"C"}]"#
    XCTAssertEqual(Cockpit(try view("\"cockpit\":{\"left\":\(go),\"right\":\(go)}"))?.right, [])
    XCTAssertEqual(Cockpit(try view("\"cockpit\":{\"left\":\(three),\"right\":\(go)}"))?.right, [CockpitButton(button: 1, label: "GO")])
  }
  func testChargesAreReadAllTogetherAndNeverSpoilTheRest() throws {
    func read(_ json: String) throws -> GamepadInstruments { GamepadInstruments(try view("\"instruments\":{\"lcd\":[\"128 KM/H\"],\"charge\":\(json)}")) }
    XCTAssertEqual(try read(#"{"face.south":0.74,"shoulder.left":1}"#).charge, [0: 0.74, 4: 1])
    XCTAssertEqual(try read(#"{"face.south":0}"#).charge, [0: 0]); XCTAssertEqual(try read("{}").charge, [:])
    for wrong in [#"{"face.south":1.01}"#, #"{"gas":0.5}"#, "[]", #"{"face.south":1.2}"#, #"{"face.south":-0.1}"#, #"{"face.south":true}"#, #"{"face.south":"0.5"}"#, #"{"face.south":0.5,"dpad.up":0.5}"#,
      #"{"face.south":0.5,"trigger.right":0.5}"#, #"{"face.south":0,"face.east":0,"face.west":0,"face.north":0,"shoulder.left":0}"#, "[0.5]", "0.5", "null"] {
      XCTAssertNil(try read(wrong).charge, wrong)
      XCTAssertEqual(try read(wrong).lcd, ["128 KM/H"], wrong)
    }
  }
  func testAGamesListIsReadWholeOrNotAtAll() throws {
    let whole = try XCTUnwrap(GameMenu(try view(#""menu":{"title":" PAUSED ","rows":["RESUME",{"label":"CHANGE VIEW","value":"BEHIND","help":"Where the camera is."}],"at":1}"#)))
    XCTAssertEqual(whole, GameMenu(title: "PAUSED", rows: [GameMenu.Row(label: "RESUME"), GameMenu.Row(label: "CHANGE VIEW", value: "BEHIND", help: "Where the camera is.")], at: 1))
    let reset = #"{"label":"RESET CAR","value":"+2 SEC","help":"Back on the track.","id":"reset"}"#
    XCTAssertEqual(GameMenu(try view("\"menu\":{\"rows\":[\(reset)]}")), GameMenu(title: nil, rows: [GameMenu.Row(label: "RESET CAR", value: "+2 SEC", help: "Back on the track.")]))
    // A tap names a row by its place, so a hole in the list would choose the wrong one.
    let long = String(repeating: "A", count: 29)
    for rows in ["[]", "null", "{}", #""RESUME""#, #"["RESUME",{"value":"X"},"QUIT"]"#, #"["RESUME",7]"#, #"["RESUME",null]"#, #"["RESUME",""]"#, "[\"\(long)\"]"] {
      XCTAssertNil(GameMenu(try view("\"menu\":{\"rows\":\(rows)}")), rows)
    }
    for menu in ["null", "[]", "7", #""PAUSED""#, "{}", #"{"title":"PAUSED"}"#] { XCTAssertNil(GameMenu(try view("\"menu\":\(menu)")), menu) }
    XCTAssertNil(GameMenu(try view(#""menu":{"rows":["RESUME"]}"#, kind: "remote")))
    // The chosen row is always one of the list.
    for (at, row) in [("2", 2), ("2.0", 2), ("-3", 0), ("99", 2), ("1e300", 2), ("1.5", 0), ("true", 0), (#""1""#, 0), ("null", 0)] {
      XCTAssertEqual(GameMenu(try view("\"menu\":{\"rows\":[\"A\",\"B\",\"C\"],\"at\":\(at)}"))?.at, row, at)
    }
    let many = (1...14).map { "\"ROW \($0)\"" }.joined(separator: ",")
    XCTAssertEqual(GameMenu(try view("\"menu\":{\"rows\":[\(many)],\"at\":13}")).map { [$0.rows.count, $0.at] }, [12, 11])
    // What does not fit beside a row, under it or over the list is left out; the list stays.
    let words = "\"menu\":{\"title\":\"\(long)\",\"rows\":[{\"label\":\"VIEW\",\"value\":\"FIFTEEN LETTERS\",\"help\":\"\(String(repeating: "A", count: 91))\"}]}"
    XCTAssertEqual(GameMenu(try view(words)), GameMenu(title: nil, rows: [GameMenu.Row(label: "VIEW")]))
  }

  // MARK: Where the buttons are

  private static let drift = CockpitButton(button: 2, label: "DRIFT", look: .tire), boost = CockpitButton(button: 0, label: "BOOST", look: .boost, needs: 0.3)
  private static let fire = CockpitButton(button: 0, label: "FIRE", look: .fire), horn = CockpitButton(button: 4, label: "HORN"), jump = CockpitButton(button: 3, label: "JUMP")
  /// One button on each side, and two.
  private static let car = Cockpit(left: [drift], right: [boost]), full = Cockpit(left: [drift, horn], right: [fire, jump])
  /// The screen of an iPhone SE, and one on which a point is a design unit.
  private static let small = CGRect(x: 0, y: 0, width: 667, height: 375), wide = CGRect(x: 0, y: 0, width: 1000, height: 460)

  /// A control's place, found by the name VoiceOver has for it.
  @MainActor private func place(_ id: String, _ view: UIView, line: UInt = #line) throws -> CGRect {
    let all = (view.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }
    return try XCTUnwrap(all.first { $0.accessibilityIdentifier == id }, id, line: line).accessibilityFrameInContainerSpace
  }
  @MainActor private func names(_ view: UIView) -> [String] { (view.accessibilityElements ?? []).compactMap { ($0 as? UIAccessibilityElement)?.accessibilityIdentifier } }
  @MainActor private func lay(_ view: DrawnSurface, _ cockpit: Cockpit?) {
    view.cockpit = cockpit; view.setNeedsLayout(); view.layoutIfNeeded()
  }
  @MainActor func testEveryButtonStandsWhereTheBrowserHasIt() throws {
    typealias Spot = (id: String, x: CGFloat, y: CGFloat, r: CGFloat)
    func check(_ view: DrawnSurface, _ cockpit: Cockpit?, _ spots: [Spot], line: UInt = #line) throws {
      lay(view, cockpit)
      for spot in spots {
        let found = try place(spot.id, view, line: line)
        XCTAssertEqual(found.midX, spot.x, accuracy: 0.3, spot.id, line: line)
        XCTAssertEqual(found.midY, spot.y, accuracy: 0.3, spot.id, line: line)
        XCTAssertEqual(found.width / 2, spot.r, accuracy: 0.3, spot.id, line: line)
      }
    }
    let wheel = WheelView(frame: Self.small), flight = FlightView(frame: Self.small)
    try check(wheel, Self.car, [("wheel.button2", 153.3, 232.9, 69.5), ("wheel.button0", 513.7, 232.9, 69.5)])
    try check(wheel, Self.full, [("wheel.button2", 174.1, 291.5, 48.7), ("wheel.button4", 132.4, 174.3, 48.7), ("wheel.button0", 492.9, 291.5, 48.7), ("wheel.button3", 534.6, 174.3, 48.7)])
    try check(flight, Self.car, [("flight.button2", 153.3, 232.9, 69.5), ("flight.button0", 555.6, 232.9, 79.5)])
    try check(flight, Self.full, [("flight.button2", 174.1, 291.5, 48.7), ("flight.button4", 132.4, 174.3, 48.7), ("flight.button0", 584.3, 283.9, 67.1), ("flight.button3", 498.1, 146, 38.3)])
    // Alone on its side a button is wider than two thumbs, also on the smallest phone.
    for view in [wheel as DrawnSurface, flight] { lay(view, Self.car); for key in view.big.keys { XCTAssertGreaterThanOrEqual(key.radius * 2 * view.scale, 130) } }
    // Without buttons of the game's own the wheel's four are larger than they were (21 points).
    try check(wheel, nil, [("wheel.button0", 519.4, 301.9, 28.7), ("wheel.button1", 550.3, 232.9, 28.7), ("wheel.button2", 488.5, 232.9, 28.7), ("wheel.button3", 519.4, 163.9, 28.7)])
    try check(flight, nil, [("flight.button3", 489.6, 166.2, 29.8), ("flight.button2", 471.2, 240, 29.8), ("flight.button1", 489.6, 313.8, 29.8), ("flight.fire", 591.1, 240, 41.2)])
    // The three keys of a game's own dash share its wings, and the display between them is wider.
    for (view, name, centre, height) in [(wheel as DrawnSurface, "wheel", "wheel.centre", CGFloat(49.7)), (flight, "flight", "flight.level", 46.8)] {
      lay(view, Self.car)
      for (id, x, w) in [("Controller options", CGFloat(0), CGFloat(97.3)), (centre, 97.3, 83.6), (name + ".start", 486.1, 180.9)] {
        let key = try place(id, view)
        XCTAssertEqual(key.minX, x, accuracy: 0.3, id); XCTAssertEqual(key.minY, 0, accuracy: 0.3, id)
        XCTAssertEqual(key.width, w, accuracy: 0.3, id); XCTAssertEqual(key.height, 92.2, accuracy: 0.3, id)
      }
      XCTAssertEqual(view.screen.frame.width, 262.5, accuracy: 2, name); XCTAssertEqual(view.screen.frame.height, height, accuracy: 2, name)
      XCTAssertEqual(view.screen.frame.midX, 333.5, accuracy: 1, name)
      // What the game does not use is not there.
      let shown = names(view)
      for gone in ["dpad", "l", "r", "select", "fire", "button1", "button3"] { XCTAssertFalse(shown.contains(name + "." + gone), gone) }
    }
  }
  /// Phones with and without a notch, the closed Duo with its camera on either side, the opened one and
  /// iPads. A window of exactly the simulator's own size takes the way that simulator is held, so the
  /// phones here are a point wider.
  @MainActor func testTheButtonsAreLargeAndNothingTouchesOnAnyScreen() throws {
    let screens: [(size: CGSize, side: CGFloat, bottom: CGFloat, least: CGFloat)] = [
      (CGSize(width: 667, height: 375), 0, 0, 44), (CGSize(width: 853, height: 393), 59, 21, 155), (CGSize(width: 875, height: 402), 62, 21, 155), (CGSize(width: 957, height: 440), 62, 21, 155),
      (CGSize(width: 678, height: 466), 47, 21, 44), (CGSize(width: 678, height: 466), 84, 21, 44), (CGSize(width: 951, height: 669), 0, 21, 155), (CGSize(width: 1133, height: 744), 0, 21, 155), (CGSize(width: 1376, height: 1032), 0, 20, 155)]
    let slalom = Cockpit(left: [CockpitButton(button: 3, label: "BOOST", look: .boost)], right: [Self.fire, CockpitButton(button: 2, label: "STEADY")])
    for screen in screens {
      for (view, name) in [(WheelView(frame: .zero) as DrawnSurface, "wheel"), (FlightView(frame: .zero), "flight")] {
        let window = UIWindow(frame: CGRect(origin: .zero, size: screen.size)), holder = UIViewController()
        window.rootViewController = holder; window.isHidden = false
        defer { window.isHidden = true }
        view.frame = holder.view.bounds; holder.view.addSubview(view)
        // The simulator's own safe area counts too: what the view really has is corrected to the screen under test.
        let wanted = UIEdgeInsets(top: 0, left: screen.side, bottom: screen.bottom, right: screen.side)
        for _ in 0..<4 where view.safeAreaInsets != wanted {
          let now = view.safeAreaInsets, more = holder.additionalSafeAreaInsets
          holder.additionalSafeAreaInsets = UIEdgeInsets(top: more.top + wanted.top - now.top, left: more.left + wanted.left - now.left, bottom: more.bottom + wanted.bottom - now.bottom, right: more.right + wanted.right - now.right)
          view.frame = holder.view.bounds; holder.view.layoutIfNeeded(); view.setNeedsLayout(); view.layoutIfNeeded()
        }
        XCTAssertEqual(view.safeAreaInsets, wanted, name); XCTAssertEqual(view.bounds.size, screen.size, name)
        for cockpit in [Self.car, Self.full, slalom, Cockpit(left: [Self.drift]), Cockpit(right: [Self.fire])] {
          lay(view, cockpit)
          let words = (cockpit.left + cockpit.right).map { $0.label }.joined(separator: " ")
          try check(view, name, cockpit, least: screen.least, "\(name) \(screen.size) \(screen.side) \(words)")
        }
        // The regular keys: a thumb wide on a phone that leaves them the room, and apart on every one.
        let wide = view.screen.frame.width
        lay(view, nil)
        let small = try (name == "wheel" ? [0, 1, 2, 3] : [1, 2, 3]).map { try place("\(name).button\($0)", view) }, message = "\(name) \(screen.size) \(screen.side)"
        for (i, key) in small.enumerated() {
          for other in small[(i + 1)...] { XCTAssertGreaterThan(hypot(key.midX - other.midX, key.midY - other.midY) - key.width / 2 - other.width / 2, 2, "\(message): two regular keys") }
          if screen.least > 100 { XCTAssertGreaterThanOrEqual(key.width, 60, message) }
        }
        XCTAssertGreaterThan(wide, view.screen.frame.width * 1.15, "\(message): a game's own display is wider")
      }
    }
  }
  @MainActor private func check(_ view: DrawnSurface, _ name: String, _ cockpit: Cockpit, least: CGFloat, _ message: String) throws {
    var insets = view.safeAreaInsets
    // A simulator that is held sideways brings a camera of its own, and the controls stand beside that one.
    if Island.rect(in: view) != nil { insets.left = min(insets.left, view.fit.side * view.scale); insets.right = insets.left }
    let safe = view.bounds.inset(by: insets).insetBy(dx: -0.5, dy: -0.5)
    let left = try cockpit.left.map { try place("\(name).button\($0.button)", view) }, right = try cockpit.right.map { try place("\(name).button\($0.button)", view) }
    let keys = left + right, pedals = try (name == "wheel" ? ["wheel.brake", "wheel.gas"] : ["flight.throttle"]).map { try place($0, view) }
    // Alone on its side a button is as large as its console allows; on the Flight's right side the first of two is still that large.
    for side in [left, right] where side.count == 1 { XCTAssertGreaterThanOrEqual(side[0].width, least, message) }
    if name == "flight", let main = right.first { XCTAssertGreaterThanOrEqual(main.width, least, message) }
    for rect in keys + pedals + [view.screen.frame] { XCTAssertTrue(safe.contains(rect), "\(message): \(rect) leaves \(safe)") }
    // Plastic all round every button: it never stands over the edge of its console.
    let consoles = view.bodyPaths.dropLast()
    for key in view.big.keys {
      let reach = key.radius + 2
      for i in 0..<24 {
        let turn = CGFloat(i) * CGFloat.pi / 12, at = CGPoint(x: key.center.x + cos(turn) * reach, y: key.center.y + sin(turn) * reach)
        XCTAssertTrue(consoles.contains { $0.contains(at) }, "\(message): \(key.button.label) and its console")
      }
    }
    // The wheel's rim is a ring that holds at every angle; the flight stick has its instrument's plate.
    let middle = try XCTUnwrap(view.glowPaths.last).boundingBoxOfPath.applying(view.mapping), dash = 128 * view.scale
    for (i, key) in keys.enumerated() {
      func toBox(_ r: CGRect) -> CGFloat { hypot(max(r.minX - key.midX, 0, key.midX - r.maxX), max(r.minY - key.midY, 0, key.midY - r.maxY)) - key.width / 2 }
      func toRound(_ r: CGRect) -> CGFloat { hypot(key.midX - r.midX, key.midY - r.midY) - key.width / 2 - r.width / 2 }
      XCTAssertGreaterThanOrEqual(key.width, 44, message); XCTAssertEqual(key.width, key.height, accuracy: 0.01, message)
      for other in keys[(i + 1)...] { XCTAssertGreaterThan(toRound(other), 10, "\(message): two buttons") }
      for pedal in pedals { XCTAssertGreaterThan(toBox(pedal), 10, "\(message): a button and a pedal") }
      XCTAssertGreaterThan(name == "wheel" ? toRound(middle) : toBox(middle), 10, "\(message): a button and what is in the middle")
      XCTAssertGreaterThan(key.minY - dash, 10, "\(message): a button and the dash")
    }
    // The three keys of the dash: a finger's width each, side by side, and START's round key stands between display and edge.
    let ids = ["Controller options", name == "wheel" ? "wheel.centre" : "flight.level", "\(name).start"], zones = try ids.map { try place($0, view) }
    for zone in zones { XCTAssertGreaterThanOrEqual(min(zone.width, zone.height), 44, message) }
    XCTAssertLessThanOrEqual(zones[0].maxX, zones[1].minX + 0.01, message); XCTAssertLessThan(zones[1].maxX, view.screen.frame.minX, message)
    XCTAssertGreaterThan(zones[2].minX, view.screen.frame.maxX, message)
    let own = CockpitDash(bounds: view.hardware, width: view.canvas.width), r = CockpitDash.startRadius
    XCTAssertGreaterThan(own.start.x - r, own.hood.maxX + 10, message); XCTAssertLessThan(own.start.x + r, view.hardware.maxX - 10, message)
  }

  // MARK: Fingers

  /// A car's wheel or flight stick on which a point is a design unit, and what it sends.
  @MainActor private final class Rig {
    let view: DrawnSurface
    private(set) var out = Controls()
    init(_ view: DrawnSurface) { self.view = view; view.onInput = { [weak self] in self?.out = $0 } }
    var held: [Int] { out.buttons.indices.filter { ![6, 7].contains($0) && out.buttons[$0] > 0.5 } }
    func press(_ finger: UITouch) { view.touchesBegan([finger], with: nil) }
    func move(_ finger: UITouch) { view.touchesMoved([finger], with: nil) }
    func lift(_ finger: UITouch) { view.touchesEnded([finger], with: nil) }
  }
  @MainActor private func finger(_ x: CGFloat, _ y: CGFloat) -> Finger { let f = Finger(); f.position = CGPoint(x: x, y: y); return f }
  @MainActor private func finger(on rect: CGRect, dx: CGFloat = 0) -> Finger { finger(rect.midX + dx, rect.midY) }

  @MainActor func testAThumbNeverHasToAimBesideAPedal() throws {
    for view in [WheelView(frame: Self.wide) as DrawnSurface, FlightView(frame: Self.wide)] {
      lay(view, Self.car)
      let rig = Rig(view), wheel = view is WheelView
      let pedals = try (wheel ? ["wheel.brake", "wheel.gas"] : ["flight.throttle"]).map { try place($0, view).insetBy(dx: -26, dy: -26) }
      let ring = try XCTUnwrap(view.glowPaths.last).boundingBoxOfPath, consoles = view.bodyPaths.prefix(2).map { $0.boundingBoxOfPath }
      for (console, button) in zip(consoles, [2, 0]) {
        var tried = 0
        for x in stride(from: console.minX + 6, to: console.maxX, by: 24) { for y in stride(from: console.minY + 6, to: console.maxY, by: 24) {
          let at = CGPoint(x: x, y: y), rim = wheel && hypot(x - ring.midX, y - ring.midY) < ring.width / 2 + 22
          if rim || pedals.contains(where: { $0.contains(at) }) { continue }
          let thumb = finger(x, y)
          rig.press(thumb); XCTAssertEqual(rig.held, [button], "\(at)")
          rig.lift(thumb); XCTAssertEqual(rig.held, [], "\(at)")
          tried += 1
        } }
        XCTAssertGreaterThan(tried, 40, "most of the console is the button's")
      }
    }
  }
  @MainActor func testAButtonIsHeldUntilItsLastFingerLifts() throws {
    let rig = Rig(WheelView(frame: Self.wide)); lay(rig.view, Self.car)
    let drift = try place("wheel.button2", rig.view), boost = try place("wheel.button0", rig.view)
    let one = finger(on: drift, dx: -20), two = finger(on: drift, dx: 20), right = finger(on: boost)
    rig.press(one); rig.press(two); XCTAssertEqual(rig.held, [2])
    rig.press(right); XCTAssertEqual(rig.held, [0, 2], "both thumbs at once")
    rig.lift(one); XCTAssertEqual(rig.held, [0, 2], "a finger is still on it")
    rig.view.touchesCancelled([two], with: nil); XCTAssertEqual(rig.held, [0], "a call or an alert takes the finger away")
    rig.lift(right); XCTAssertEqual(rig.held, [])
    // The pedals beside them are pedals.
    let brake = finger(on: try place("wheel.brake", rig.view)), gas = finger(on: try place("wheel.gas", rig.view))
    rig.press(gas); XCTAssertEqual(rig.out.buttons[7], 0.5, accuracy: 0.12); rig.press(one)
    rig.press(brake); XCTAssertEqual(rig.out.buttons[6], 0.5, accuracy: 0.12); XCTAssertEqual(rig.held, [2])
  }
  @MainActor func testOtherButtonsUnderTheThumbsLetGoOfEverything() throws {
    let rig = Rig(WheelView(frame: Self.wide)); lay(rig.view, Self.car)
    let thumb = finger(on: try place("wheel.button2", rig.view)), brake = finger(on: try place("wheel.brake", rig.view)), gas = finger(on: try place("wheel.gas", rig.view))
    rig.press(gas); rig.lift(gas)
    let kept = rig.out.buttons[7]
    XCTAssertGreaterThan(kept, 0.3); rig.press(thumb); rig.press(brake)
    // The same buttons again, twenty times a second with new readings, change nothing.
    rig.view.cockpit = Self.car; rig.view.instruments = GamepadInstruments(["kind": "gamepad", "instruments": ["charge": ["face.south": 0.5]]])
    XCTAssertEqual(rig.held, [2]); XCTAssertGreaterThan(rig.out.buttons[6], 0.3)
    lay(rig.view, Self.full)
    XCTAssertEqual(rig.held, []); XCTAssertEqual(rig.out.buttons[6], 0); XCTAssertEqual(rig.out.buttons[7], kept, "a gas that was left on stays")
    rig.move(thumb); rig.lift(thumb); rig.lift(brake)
    XCTAssertEqual(rig.held, [], "a finger from before holds nothing until it comes down again")
    lay(rig.view, nil)
    XCTAssertTrue(names(rig.view).contains("wheel.dpad")); XCTAssertFalse(names(rig.view).contains("wheel.button4"))
  }
  /// SELECT is not on a game's own dash, so without the game START is the way out: it sends what SELECT
  /// sends then. A finger that was on START as the game went never leaves by itself.
  @MainActor func testStartIsTheWayOutOnceTheGameIsGone() throws {
    for (view, name) in [(WheelView(frame: Self.wide) as DrawnSurface, "wheel"), (FlightView(frame: Self.wide), "flight")] {
      let rig = Rig(view); lay(view, Self.car)
      func spoken() -> String? { (view.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }.first { $0.accessibilityIdentifier == name + ".start" }?.accessibilityLabel }
      let key = finger(on: try place(name + ".start", view))
      rig.press(key); XCTAssertEqual(rig.held, [9]); XCTAssertEqual(spoken(), tr("Start"))
      view.disconnects = true
      XCTAssertEqual(rig.held, [], name); XCTAssertEqual(spoken(), tr("Disconnect"))
      rig.move(key); rig.lift(key); XCTAssertEqual(rig.held, [], name)
      rig.press(key); XCTAssertEqual(rig.held, [8], name)
      view.disconnects = false; XCTAssertEqual(rig.held, [], name)
    }
  }

  // MARK: What they look like

  @MainActor func testTheWheelsTurnAtOnceAndRunOut() {
    typealias Run = (look: CockpitButton.Look, charge: Double?, first: Double, sixth: Double, top: Double, later: Double, stops: Int)
    let runs: [Run] = [(.tire, nil, 90, 540, 900, 181.71, 90), (.boost, nil, 108, 648, 1080, 218.05, 93), (.boost, 0.5, 108, 648, 1080, 218.05, 93)]
    for run in runs {
      var speeds = [Double](), speed = 0.0
      func turn(_ down: Bool) { speed = CockpitPaint.spin(run.look, speed, down: down, charge: run.charge, dt: 1.0 / 60); speeds.append(speed) }
      for _ in 0..<12 { turn(true) }
      XCTAssertEqual(speeds[0], run.first, accuracy: 0.01); XCTAssertEqual(speeds[5], run.sixth, accuracy: 0.01); XCTAssertEqual(speed, run.top, accuracy: 0.01)
      speeds = []
      while speed > 0, speeds.count < 1000 { turn(false) }
      XCTAssertEqual(speeds[29], run.later, accuracy: 0.01); XCTAssertEqual(speeds.count, run.stops)
    }
    // An empty turbine does not start, and the other looks have no wheel.
    XCTAssertEqual(CockpitPaint.spin(.boost, 0, down: true, charge: 0, dt: 0.1), 0)
    for look in [CockpitButton.Look.plain, .fire] { XCTAssertEqual(CockpitPaint.spin(look, 0, down: true, charge: nil, dt: 0.1), 0) }
  }
  @MainActor func testTheRingShowsTheChargeAndWhenItIsEnough() throws {
    let wheel = WheelView(frame: Self.small); lay(wheel, Self.car)
    let turbine = try XCTUnwrap(wheel.big.art.last)
    for (charge, lit, ready) in [(nil, 24, true), (0.74, 18, true), (0.3, 7, true), (0.2, 5, false), (0, 0, false), (1, 24, true)] as [(Double?, Int, Bool)] {
      var readings = [String: Any]()
      if let charge { readings["charge"] = ["face.south": charge] }
      wheel.instruments = GamepadInstruments(["kind": "gamepad", "instruments": readings])
      XCTAssertEqual(turbine.lit, lit, "\(String(describing: charge))"); XCTAssertEqual(turbine.ready, ready, "\(String(describing: charge))")
    }
  }
  /// How many of the pixels in the middle of a button (`share` of its radius to each side) are not the same.
  private func changed(_ a: [UInt8], _ b: [UInt8], _ key: CGRect, share: CGFloat, width: Int) -> Double {
    let half = key.width / 2 * share
    var count = 0, all = 0
    for y in Int(key.midY - half)...Int(key.midY + half) { for x in Int(key.midX - half)...Int(key.midX + half) {
      let i = (y * width + x) * 4
      all += 1
      if (0..<3).contains(where: { abs(Int(a[i + $0]) - Int(b[i + $0])) > 6 }) { count += 1 }
    } }
    return Double(count) / Double(all)
  }
  @MainActor func testAHeldButtonLooksHeldAndAFinishColoursOnlyThePlainOnes() throws {
    let finish = try XCTUnwrap(PadTheme.all.first { $0.id == "flamingo" })
    for (view, name) in [(WheelView(frame: Self.small) as DrawnSurface, "wheel"), (FlightView(frame: Self.small), "flight")] {
      for cockpit in [Self.car, Self.full] {
        view.theme = .classic; lay(view, cockpit)
        let up = BodyGlowTests.picture(view, scale: 1)
        for key in view.big.keys {
          let place = try place("\(name).button\(key.button.button)", view), message = "\(name) \(key.button.label)"
          view.big.press(key.button.button)
          XCTAssertGreaterThan(changed(up, BodyGlowTests.picture(view, scale: 1), place, share: 0.9, width: 667), 0.05, message)
          view.big.release(key.button.button)
          view.theme = finish
          let coloured = changed(up, BodyGlowTests.picture(view, scale: 1), place, share: 0.4, width: 667)
          if key.button.look == .plain { XCTAssertGreaterThan(coloured, 0.3, message) } else { XCTAssertLessThan(coloured, 0.01, message) }
          view.theme = .classic
        }
      }
      // The regular controls and the way out paint too.
      lay(view, Self.car); view.disconnects = true; XCTAssertEqual(BodyGlowTests.picture(view, scale: 1).count, 667 * 375 * 4)
      lay(view, nil); XCTAssertEqual(BodyGlowTests.picture(view, scale: 1).count, 667 * 375 * 4)
    }
  }

  /// BRAKE, GAS and THROTTLE stand on the shell itself: light print keeps its full colour there, dark print
  /// is darkened as on Classic, and a pattern leaves a plain plate behind each name.
  @MainActor func testTheNamesUnderThePedalsReadOnEveryLook() throws {
    for (view, count) in [(WheelView(frame: Self.small) as DrawnSurface, 2), (FlightView(frame: Self.small), 1)] {
      for cockpit in [nil, Self.car] as [Cockpit?] {
        lay(view, cockpit)
        for theme in PadTheme.all {
          view.theme = theme
          let shell = theme.split.map { $0[0].mix($0[1], 0.5) } ?? theme.bodyBottom
          XCTAssertGreaterThanOrEqual(LookContrast.ratio(view.edgePrint, shell), LookContrast.ratio(theme.print, shell), theme.id)
          XCTAssertEqual(view.edgeNames.count, count)
          XCTAssertEqual(view.namePlates.count, [.camo, .digital, .carbon].contains(theme.texture) ? count : 0, theme.id)
          for plate in view.namePlates.map(\.boundingBoxOfPath) {
            XCTAssertTrue(view.bodyPaths.dropLast().contains { $0.boundingBoxOfPath.insetBy(dx: 2, dy: 2).contains(plate) }, theme.id)
            for key in view.big.keys { XCTAssertFalse(plate.intersects(CGRect(x: key.center.x - key.radius, y: key.center.y - key.radius, width: key.radius * 2, height: key.radius * 2)), theme.id) }
          }
        }
        view.theme = .classic
        XCTAssertFalse(view.printsLight); XCTAssertEqual(view.edgePrint, PadTheme.classic.print.shade(-0.3)); XCTAssertEqual(view.namePlates.count, 0)
        for id in ["pixel-camo", "camo"] {
          let pattern = PadTheme.named(id)
          XCTAssertEqual(pattern.id, id)
          view.theme = pattern
          let plates = view.namePlates.map { path -> CGRect in
            let box = path.boundingBoxOfPath, a = view.view(CGPoint(x: box.minX, y: box.minY)), b = view.view(CGPoint(x: box.maxX, y: box.maxY))
            return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
          }
          let worn = BodyGlowTests.picture(view, scale: 1)
          var plain = pattern; plain.texture = .none
          view.theme = plain
          let bare = BodyGlowTests.picture(view, scale: 1)
          for plate in plates {
            XCTAssertLessThan(changed(worn, bare, CGRect(x: plate.midX - 6, y: plate.midY - 6, width: 12, height: 12), share: 0.9, width: 667), 0.02, id)
          }
          XCTAssertGreaterThan(changed(worn, bare, CGRect(x: 0, y: 0, width: 375, height: 375), share: 0.9, width: 667), 0.1, id)
        }
        view.theme = .classic
      }
    }
  }

  /// The text system prints a word with a picture in it, and its letters stand on the edge that is drawn
  /// from their outline: white inside dark, on both sides of every letter.
  @MainActor func testAWordWithAPictureKeepsItsEdge() throws {
    let rocket = String(try XCTUnwrap(UnicodeScalar(0x1F680)))
    XCTAssertTrue(CockpitPaint.pictures("GO" + rocket)); XCTAssertFalse(CockpitPaint.pictures("DRIFT 2"))
    func row(_ word: String) -> [UInt8] {
      let size = CGSize(width: 240, height: 120), format = UIGraphicsImageRendererFormat(); format.scale = 1
      let image = UIGraphicsImageRenderer(size: size, format: format).image { c in
        c.cgContext.setFillColor(UIColor.hex("#38b6ff").cgColor); c.cgContext.fill(CGRect(origin: .zero, size: size))
        c.cgContext.translateBy(x: 120, y: 60)
        CockpitPaint.sticker(c.cgContext, word, room: 168)
      }
      var bytes = [UInt8](repeating: 0, count: 240 * 120 * 4)
      bytes.withUnsafeMutableBytes { b in
        let ctx = CGContext(data: b.baseAddress, width: 240, height: 120, bitsPerComponent: 8, bytesPerRow: 960, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image.cgImage!, in: CGRect(origin: .zero, size: size))
      }
      return bytes
    }
    // White never lies on the blue ground itself: there is always the dark edge between them.
    for word in ["GO", "GO" + rocket] {
      let bytes = row(word)
      func pixel(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) { let i = (y * 240 + x) * 4; return (Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2])) }
      var white = 0, bare = 0
      // The letters' half of the word; the picture is on the right of them.
      for y in 3..<117 { for x in 3..<110 {
        let p = pixel(x, y)
        guard min(p.r, p.g, p.b) > 240 else { continue }
        white += 1
        if [(-3, 0), (3, 0), (0, -3), (0, 3)].contains(where: { let n = pixel(x + $0.0, y + $0.1); return abs(n.r - 0x38) < 12 && abs(n.g - 0xb6) < 12 && abs(n.b - 0xff) < 12 }) { bare += 1 }
      } }
      XCTAssertGreaterThan(white, 200, word); XCTAssertEqual(bare, 0, word)
    }
  }

  // MARK: A game's own list

  private let game = #""title":"Car Demo","modes":["wheel"],"cockpit":{"left":{"button":"face.west","label":"DRIFT","look":"tire"},"right":{"button":"face.south","label":"BOOST","look":"boost"}}"#
  private func paused(_ at: Int) -> String { game + #","menu":{"title":"PAUSED","rows":["RESUME","RESET CAR",{"label":"CHANGE VIEW","value":"BEHIND"}],"at":"# + "\(at)}" }

  /// A phone in a game, with what it sends.
  @MainActor private final class Phone {
    let controller = GameViewController()
    private(set) var sent = [[Double]](), rows = [Int]()
    init() {
      controller.loadViewIfNeeded()
      controller.view.frame = CGRect(x: 0, y: 0, width: 875, height: 402)
      controller.session.captureInputSink = { [weak self] in self?.sent.append($0["buttons"] as? [Double] ?? []) }
      controller.session.captureEventSink = { [weak self] in
        guard $0["event"] as? String == "menu", let row = ($0["payload"] as? [String: Any])?["row"] as? Int else { return }
        self?.rows.append(row)
      }
    }
    var pad: ControllerPad { controller.pad }
    var wheel: WheelView? { pad.mirror as? WheelView }
    /// The numbers of the buttons the game was last told are held.
    var held: [Int] { (sent.last ?? []).enumerated().filter { $0.element > 0 }.map { $0.offset } }
    func show(_ view: [String: Any]) {
      controller.render(view)
      controller.view.setNeedsLayout(); controller.view.layoutIfNeeded()
      pad.layoutIfNeeded(); wheel?.layoutIfNeeded()
    }
    /// What a finger there holds; it lifts again.
    func press(_ at: CGPoint) -> [Int] { pad.simulateTouches([at]); defer { pad.simulateTouches([]) }; return held }
    /// What VoiceOver reads on the glass, which exists once it is drawn.
    func read() -> [UIAccessibilityElement] {
      _ = UIGraphicsImageRenderer(size: pad.screen.bounds.size).image { pad.screen.layer.render(in: $0.cgContext) }
      return (pad.screen.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }
    }
  }

  @MainActor func testTheMenuPadSendsItsOwnKeysAndNothingElse() {
    var all = Controls()
    for i in all.buttons.indices { all.buttons[i] = Double(i + 1) / 100 }
    for i in all.axes.indices { all.axes[i] = 0.5 }
    // The check is button 0 and the arrow back button 1, wherever this phone has them.
    for (atBottom, check, back) in [(true, 0.01, 0.02), (false, 0.02, 0.01)] {
      let out = GameViewController.gameMenuKeys(all, checkAtBottom: atBottom)
      XCTAssertEqual(out.buttons, [check, back, 0, 0, 0, 0, 0, 0, 0, 0.1, 0, 0, 0.13, 0.14, 0.15, 0.16])
      XCTAssertEqual(out.axes, [0, 0, 0, 0])
    }
  }
  @MainActor func testAGamesListStandsOnTheMenuPadWhileItIsOpen() throws {
    let phone = Phone(); defer { phone.controller.session.close() }
    phone.show(try view(game))
    let pad = phone.pad, wheel = try XCTUnwrap(phone.wheel)
    XCTAssertFalse(pad.console); XCTAssertEqual(wheel.cockpit?.left.map(\.label), ["DRIFT"])
    // A thumb is on DRIFT and the gas is on as the game pauses: nothing is held into the list.
    let gas = finger(on: try place("wheel.gas", wheel)); wheel.touchesBegan([gas], with: nil); wheel.touchesEnded([gas], with: nil)
    let thumb = finger(on: try place("wheel.button2", wheel)); wheel.touchesBegan([thumb], with: nil)
    XCTAssertEqual(phone.held, [2, 7])
    phone.show(try view(paused(1)))
    XCTAssertTrue(pad.console); XCTAssertTrue(pad.gameConsole); XCTAssertTrue(wheel.isHidden); XCTAssertEqual(phone.held, [])
    let before = phone.sent.count
    wheel.touchesEnded([thumb], with: nil); XCTAssertEqual(phone.sent.count, before, "the wheel under the list is silent")

    // Arrows, a check, a way back and START; the round key is the phone's MENU and there is no SELECT.
    let layout = pad.layout, check = pad.labelSet.confirmsAtBottom ? 2 : 1, reach = layout.dpadArm * 0.7
    XCTAssertTrue(layout.hasMenuKey); XCTAssertTrue(layout.hasStart); XCTAssertFalse(layout.hasSelect)
    XCTAssertNil(layout.languageKey); XCTAssertNil(layout.proKey); XCTAssertNil(layout.websiteKey); XCTAssertNil(layout.shareKey)
    XCTAssertEqual(phone.press(try XCTUnwrap(layout.facePositions[check])), [0]); XCTAssertEqual(phone.press(try XCTUnwrap(layout.facePositions[3 - check])), [1])
    XCTAssertEqual(phone.press(layout.start), [9]); XCTAssertEqual(phone.press(layout.select), [])
    for (dx, dy, button) in [(0, -1, 12), (0, 1, 13), (-1, 0, 14), (1, 0, 15)] as [(CGFloat, CGFloat, Int)] {
      XCTAssertEqual(phone.press(CGPoint(x: layout.dpad.x + dx * reach, y: layout.dpad.y + dy * reach)), [button])
    }
    XCTAssertEqual(pad.screen.menu?.cursor, 1, "the arrows are the game's: it says which row is chosen")

    // The list closes under a held key: the game never hears of it again.
    pad.simulateTouches([layout.start]); XCTAssertEqual(phone.held, [9])
    phone.show(try view(game))
    XCTAssertEqual(phone.held, []); XCTAssertFalse(pad.console); XCTAssertFalse(pad.gameConsole); XCTAssertNil(pad.screen.menu)
    XCTAssertTrue(phone.wheel === wheel); XCTAssertFalse(wheel.isHidden)
  }
  @MainActor func testTheRowsAreReadAloudAndATapNamesItsRow() throws {
    let phone = Phone(); defer { phone.controller.session.close() }
    phone.show(try view(paused(1)))
    let screen = phone.pad.screen
    XCTAssertEqual(phone.read().map { $0.accessibilityLabel }, ["PAUSED", "1. RESUME", "2. RESET CAR", "3. CHANGE VIEW, BEHIND"])
    XCTAssertEqual(phone.read().map { $0.accessibilityTraits.contains(.selected) }, [false, false, true, false])
    XCTAssertTrue(phone.read()[0].accessibilityTraits.contains(.header))
    func tap(from: Int, to: Int) {
      let rows = phone.read().map { $0.accessibilityFrameInContainerSpace }, touch = finger(on: rows[from + 1])
      screen.touchesBegan([touch], with: nil); touch.position = CGPoint(x: rows[to + 1].midX, y: rows[to + 1].midY); screen.touchesEnded([touch], with: nil)
    }
    tap(from: 2, to: 2)
    XCTAssertEqual(phone.rows, [2]); XCTAssertEqual(screen.menu?.cursor, 2, "shown as chosen at once")
    tap(from: 2, to: 0); XCTAssertEqual(phone.rows, [2], "a finger that slid to another row chose none")
    tap(from: 2, to: 2); XCTAssertEqual(phone.rows, [2, 2], "the chosen row can be tapped again")
    XCTAssertTrue(phone.read()[1].accessibilityActivate()); XCTAssertEqual(phone.rows, [2, 2, 0])
    // The game has the last word.
    phone.show(try view(paused(1))); XCTAssertEqual(screen.menu?.cursor, 1)
    XCTAssertTrue(phone.sent.allSatisfy { $0.allSatisfy { $0 == 0 } }, "a tap presses no key")
  }
  @MainActor func testThePhonesOwnMenuGoesOverTheListAndBack() throws {
    let phone = Phone(); defer { phone.controller.session.close() }
    phone.show(try view(paused(1)))
    let pad = phone.pad
    pad.simulateTouches([pad.layout.start]); XCTAssertEqual(phone.held, [9])
    pad.onMenu?()
    XCTAssertEqual(phone.held, []); XCTAssertEqual(pad.screen.menu?.isMain, true); XCTAssertTrue(pad.console); XCTAssertFalse(pad.gameConsole)
    let count = phone.sent.count
    phone.show(try view(paused(2)))
    XCTAssertEqual(pad.screen.menu?.isMain, true, "the game moves on behind it")
    XCTAssertEqual(phone.press(CGPoint(x: pad.layout.dpad.x, y: pad.layout.dpad.y + pad.layout.dpadArm * 0.7)), []); XCTAssertEqual(phone.sent.count, count, "and hears nothing from it")
    pad.screen.goBack()
    XCTAssertEqual(pad.screen.menu?.isGames, true); XCTAssertEqual(pad.screen.menu?.cursor, 2); XCTAssertTrue(pad.gameConsole)
    // The list closed while the phone's menu was over it.
    pad.onMenu?(); phone.show(try view(game)); pad.screen.goBack()
    XCTAssertNil(pad.screen.menu); XCTAssertFalse(pad.console); XCTAssertEqual(phone.wheel?.isHidden, false)
  }
  @MainActor func testTheListGoesWithTheGameAndTheRemoteNeverHasIt() throws {
    let phone = Phone(); defer { phone.controller.session.close() }
    let session = phone.controller.session, pad = phone.pad
    session.closed = false; session.ready = true
    session.receiveRoomState(["room": ["host": true]])
    phone.show(try view(paused(1))); XCTAssertTrue(pad.gameConsole)
    pad.simulateTouches([pad.layout.start]); XCTAssertEqual(phone.held, [9])
    session.receiveRoomState(["room": ["host": false]])
    XCTAssertFalse(pad.console); XCTAssertNil(pad.screen.menu); XCTAssertEqual(phone.held, []); XCTAssertEqual(phone.wheel?.disconnects, true)
    session.receiveRoomState(["room": ["host": true]])
    XCTAssertTrue(pad.gameConsole, "the game is back with its list open")
    // Leaving from the phone's own menu lands on the home screen, not on the list.
    pad.onMenu?()
    try XCTUnwrap(pad.screen.menu?.rows.first { $0.title.hasPrefix("Disconnect") }).action(0)
    XCTAssertNil(pad.screen.menu); XCTAssertFalse(pad.console)

    ControllerMode.saved = .remote
    let pointer = Phone(); defer { pointer.controller.session.close() }
    pointer.show(try view(#""title":"Couch Party","menu":{"rows":["RESUME"]}"#))
    XCTAssertFalse(pointer.pad.console); XCTAssertNil(pointer.pad.screen.menu)
    ControllerMode.saved = .gamepad
    let gamepad = Phone(); defer { gamepad.controller.session.close() }
    gamepad.show(try view(#""title":"Couch Party","menu":{"rows":["RESUME"]}"#)); XCTAssertTrue(gamepad.pad.gameConsole)
    gamepad.show(try view(#""title":"Couch Party""#)); XCTAssertFalse(gamepad.pad.console)
  }
}
