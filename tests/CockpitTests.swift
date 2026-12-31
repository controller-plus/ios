import UIKit
import XCTest
@testable import ControllerPlus

/// A game's own big buttons on the Wheel and the Flight stick, the larger keys of the regular ones, and
/// a game's own list on the menu pad. What a view may say, every pinned place and the drawing of the
/// keys are the browser controller's (src/cockpit.mjs, web/surface-layout.mjs, web/cockpit-paint.mjs),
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
    ControllerMode.saved = .gamepad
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
      (#"[{"button":"menu.select","label":"CAMERA"},{"button":"shoulder.right","label":"TENLETTERS"}]"#, ["8 CAMERA plain 0.0", "5 TENLETTERS plain 0.0"]),
      // Two on a side at most, and the wrong ones do not count.
      (#"[{"button":"face.east","label":"A"},{"button":"face.west","label":"B"},{"button":"face.north","label":"C"}]"#, ["1 A plain 0.0", "2 B plain 0.0"]),
      (#"[{"button":"face.east","label":""},7,null,{"button":"face.west","label":"B"},{"button":"face.west","label":"AGAIN"},{"button":"face.north","label":"C"}]"#, ["2 B plain 0.0", "3 C plain 0.0"]),
      // The triggers are the pedals, START has its own key, the arrows belong to menus and a stick's click has no key there.
      (#"{"button":"trigger.right","label":"GAS"}"#, []), (#"{"button":"trigger.left","label":"BRAKE"}"#, []),
      (#"{"button":"stick.left.press","label":"CROUCH"}"#, []), (#"[{"button":"stick.right.press","label":"ZOOM"},{"button":"face.west","label":"B"}]"#, ["2 B plain 0.0"]),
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
      #"{"face.south":0.5,"trigger.right":0.5}"#, #"{"face.south":0.5,"stick.left.press":0.5}"#, #"{"face.south":0,"face.east":0,"face.west":0,"face.north":0,"shoulder.left":0}"#, "[0.5]", "0.5", "null"] {
      XCTAssertNil(try read(wrong).charge, wrong)
      XCTAssertEqual(try read(wrong).lcd, ["128 KM/H"], wrong)
    }
  }
  /// Games keep sending the boost as text for older apps. Beside a ring that shows it, that line is left out.
  @MainActor func testAMeterOnAButtonsRingIsNotOnTheDisplayToo() throws {
    let bar = "BOOST [####------]", own = [0: 0.4]
    XCTAssertEqual(Self.car.lines(["128 KM/H", bar, "LAP 2/3"], charge: own), ["128 KM/H", "LAP 2/3"])
    XCTAssertEqual(Self.car.lines(["128 KM/H", " Boost [----------] "], charge: [0: 0]), ["128 KM/H"])
    // Only what the ring says now: another meter, more than a meter, a button without a charge or without a ring stays.
    for (line, charge) in [("NITRO [####------]", own), ("BOOST [####] 40%", own), ("BOOST 40%", own), ("BOOST []", own), ("BOOST[####]", own), ("BOOST [40%]", own), ("[####]", own),
      (bar, [:]), (bar, [2: 0.4]), ("DRIFT [####------]", [2: 0.4])] as [(String, [Int: Double])] {
      XCTAssertEqual(Self.car.lines(["128 KM/H", line], charge: charge), ["128 KM/H", line], line)
    }
    XCTAssertEqual(Self.car.lines(["128 KM/H", bar], charge: nil), ["128 KM/H", bar])
    XCTAssertNil(Self.car.lines([bar], charge: own), "with nothing left the display is the phone's own"); XCTAssertNil(Self.car.lines(nil, charge: own))
    // The wheel shows it that way, and all of it without the game's own buttons.
    let wheel = WheelView(frame: Self.small)
    wheel.instruments = GamepadInstruments(try view(#""instruments":{"lcd":["128 KM/H","BOOST [####------]"],"charge":{"face.south":0.4}}"#))
    XCTAssertEqual(wheel.screen.gameLines, ["128 KM/H", bar])
    lay(wheel, Self.car); XCTAssertEqual(wheel.screen.gameLines, ["128 KM/H"])
    lay(wheel, nil); XCTAssertEqual(wheel.screen.gameLines, ["128 KM/H", bar])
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
  /// `view` on a screen of its own with that safe area. The simulator's own counts too, so what the view
  /// really has is corrected to the screen under test.
  @MainActor private func stand(_ view: DrawnSurface, on size: CGSize, side: CGFloat, bottom: CGFloat, line: UInt = #line) -> UIWindow {
    let window = UIWindow(frame: CGRect(origin: .zero, size: size)), holder = UIViewController()
    window.rootViewController = holder; window.isHidden = false
    view.frame = holder.view.bounds; holder.view.addSubview(view)
    let wanted = UIEdgeInsets(top: 0, left: side, bottom: bottom, right: side)
    for _ in 0..<4 where view.safeAreaInsets != wanted {
      let now = view.safeAreaInsets, more = holder.additionalSafeAreaInsets
      holder.additionalSafeAreaInsets = UIEdgeInsets(top: more.top + wanted.top - now.top, left: more.left + wanted.left - now.left, bottom: more.bottom + wanted.bottom - now.bottom, right: more.right + wanted.right - now.right)
      view.frame = holder.view.bounds; holder.view.layoutIfNeeded(); view.setNeedsLayout(); view.layoutIfNeeded()
    }
    XCTAssertEqual(view.safeAreaInsets, wanted, line: line); XCTAssertEqual(view.bounds.size, size, line: line)
    return window
  }
  /// Phones with and without a notch, the closed Duo with its camera on either side, the opened one and
  /// iPads. A window of exactly the simulator's own size takes the way that simulator is held, so the
  /// phones here are a point wider.
  @MainActor func testTheButtonsAreLargeAndNothingTouchesOnAnyScreen() throws {
    let screens: [(size: CGSize, side: CGFloat, bottom: CGFloat, least: CGFloat)] = [
      (CGSize(width: 667, height: 375), 0, 0, 44), (CGSize(width: 853, height: 393), 59, 21, 155), (CGSize(width: 875, height: 402), 62, 21, 155), (CGSize(width: 957, height: 440), 62, 21, 155),
      (CGSize(width: 678, height: 466), 47, 21, 44), (CGSize(width: 678, height: 466), 84, 21, 44), (CGSize(width: 951, height: 669), 0, 21, 155), (CGSize(width: 1133, height: 744), 0, 21, 155), (CGSize(width: 1376, height: 1032), 0, 20, 155)]
    let slalom = Cockpit(left: [CockpitButton(button: 3, label: "BOOST", look: .boost)], right: [Self.fire, CockpitButton(button: 2, label: "STEADY")])
    for screen in screens { try autoreleasepool {
      for (view, name) in [(WheelView(frame: .zero) as DrawnSurface, "wheel"), (FlightView(frame: .zero), "flight")] {
        let window = stand(view, on: screen.size, side: screen.side, bottom: screen.bottom)
        defer { window.isHidden = true }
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
    } }
  }
  /// In a short window the bar at the bottom takes a large part of the height: the regular keys get smaller
  /// there, and two of them never touch.
  @MainActor func testTheRegularKeysNeverTouchInAShortWindow() throws {
    for (view, name, ids) in [(WheelView(frame: .zero) as DrawnSurface, "wheel", [0, 1, 2, 3]), (FlightView(frame: .zero), "flight", [1, 2, 3])] {
      for size in [CGSize(width: 560, height: 200), CGSize(width: 720, height: 240), CGSize(width: 1200, height: 240), CGSize(width: 900, height: 300), CGSize(width: 1200, height: 360)] { try autoreleasepool {
        let window = stand(view, on: size, side: 0, bottom: 21)
        defer { window.isHidden = true }
        lay(view, nil)
        let keys = try ids.map { try place("\(name).button\($0)", view) }
        for (i, key) in keys.enumerated() { for other in keys[(i + 1)...] {
          XCTAssertGreaterThanOrEqual((hypot(key.midX - other.midX, key.midY - other.midY) - (key.width + other.width) / 2) / view.scale, 3.99, "\(name) \(size)")
        } }
      } }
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

  @MainActor func testPracticeCockpitTapsAndKeysReachPocket() throws {
    for view in [WheelView(frame: Self.wide) as DrawnSurface, FlightView(frame: Self.wide)] {
      let game = try XCTUnwrap(PracticeGame(mode: view is WheelView ? .wheel : .flight, labels: .classic))
      view.screen.practice = game
      view.selectCloses = true
      view.onInput = { _ = game.input($0) }
      lay(view, game.cockpit)
      let controls = try XCTUnwrap(view.practiceLayout)
      game.advance(to: 0)
      let lcd = view.screen
      let tap = finger(on: lcd.bounds)
      lcd.touchesBegan([tap], with: nil); lcd.touchesEnded([tap], with: nil)
      game.advance(to: 0.02)
      XCTAssertEqual(game.phase, PK_PLAY)
      XCTAssertEqual(pk_pad().pointee.tap_x, 96)
      XCTAssertEqual(pk_pad().pointee.tap_y, 64)
      func press(_ p: CGPoint) {
        let thumb = Finger(); thumb.position = view.view(p)
        view.touchesBegan([thumb], with: nil)
        view.touchesEnded([thumb], with: nil)
      }
      for key in view.big.keys { press(key.center) }
      game.advance(to: 0.04)
      XCTAssertEqual(pk_pad().pointee.keys, UInt32(pk_key_code(0) | pk_key_code(1) | pk_key_code(2)))
      press(controls.start); game.advance(to: 0.06)
      XCTAssertEqual(game.phase, PK_PAUSED)
      press(controls.close)
      XCTAssertEqual(game.phase, PK_SHELF)
    }
  }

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
  /// Beside a large button a small one is nearer by its middle long before the thumb is on it. The edge counts.
  @MainActor func testEveryButtonOwnsItsWholeCap() throws {
    let rig = Rig(FlightView(frame: Self.wide)); lay(rig.view, Cockpit(right: [Self.boost, CockpitButton(button: 2, label: "FIRE", look: .fire)]))
    let keys = rig.view.big.keys, large = keys[0], small = keys[1]
    XCTAssertGreaterThan(large.radius, small.radius * 1.5)
    func held(_ x: CGFloat, _ y: CGFloat) -> [Int] { let thumb = finger(x, y); rig.press(thumb); defer { rig.lift(thumb) }; return rig.held }
    for key in keys { for i in 0..<36 {
      let turn = CGFloat(i) * .pi / 18
      XCTAssertEqual(held(key.center.x + cos(turn) * (key.radius - 1), key.center.y + sin(turn) * (key.radius - 1)), [key.button.button], "\(key.button.label) \(i * 10)")
    } }
    // Between the two the nearer edge has it.
    let dx = small.center.x - large.center.x, dy = small.center.y - large.center.y, far = hypot(dx, dy), gap = far - large.radius - small.radius
    XCTAssertGreaterThan(gap, 8)
    for step in stride(from: CGFloat(1), to: gap, by: 2) where abs(step - gap / 2) > 0.5 {
      let share = (large.radius + step) / far
      XCTAssertEqual(held(large.center.x + dx * share, large.center.y + dy * share), [step < gap / 2 ? 0 : 2], "\(step) of \(gap)")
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
  /// Without the game SELECT says DISCONNECT, and START does on a game's own dash, which has no SELECT. That is a
  /// key of its own: it acts as the finger lifts on it while the game is still away, and sends the game nothing.
  @MainActor func testDisconnectActsAsTheFingerLiftsOnIt() throws {
    for (view, name) in [(WheelView(frame: Self.wide) as DrawnSurface, "wheel"), (FlightView(frame: Self.wide), "flight")] {
      let rig = Rig(view)
      var left = 0
      view.onDisconnect = { left += 1 }
      for (cockpit, id, button, word) in [(Self.car, name + ".start", 9, "Start"), (nil, name + ".select", 8, "Select")] as [(Cockpit?, String, Int, String)] {
        lay(view, cockpit); left = 0
        func spoken() -> String? { (view.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }.first { $0.accessibilityIdentifier == id }?.accessibilityLabel }
        let spot = try place(id, view), key = finger(on: spot), on = key.position
        rig.press(key); XCTAssertEqual(rig.held, [button], id); XCTAssertEqual(spoken(), tr(word))
        // The game goes while a finger is on the key: that press was no DISCONNECT.
        view.disconnects = true
        XCTAssertEqual(rig.held, [], id); XCTAssertEqual(spoken(), tr("Disconnect")); rig.lift(key); XCTAssertEqual(left, 0, id)
        // Slid off, or taken away by a call.
        rig.press(key); XCTAssertEqual(rig.held, [], id); XCTAssertEqual(left, 0, "not on the press")
        key.position = CGPoint(x: spot.midX, y: spot.maxY + 60); rig.move(key); rig.lift(key); XCTAssertEqual(left, 0, id)
        key.position = on; rig.press(key); view.touchesCancelled([key], with: nil); XCTAssertEqual(left, 0, id)
        // The game is back before the finger lifts.
        rig.press(key); view.disconnects = false; rig.lift(key); XCTAssertEqual(left, 0, id); XCTAssertEqual(rig.held, [], id)
        view.disconnects = true; rig.press(key); rig.lift(key); XCTAssertEqual(left, 1, id); XCTAssertEqual(rig.held, [], id)
        view.disconnects = false
      }
    }
  }

  // MARK: What they look like

  func testTheChargeLineRetargetsWithoutJumpingAndComesToRest() {
    var line = ChargeLine(0.2)
    line.follow(1, reduceMotion: false)
    XCTAssertEqual(line.value, 0.2)
    line.step(0.045)
    XCTAssertEqual(line.value, 1 - 0.8 * exp(-0.5), accuracy: 1e-6)
    line.step(0.045)
    XCTAssertEqual(line.value, 1 - 0.8 * exp(-1.0), accuracy: 1e-6)
    let before = line.value
    line.follow(0.1, reduceMotion: false)
    XCTAssertEqual(line.value, before)
    line.step(0.03)
    XCTAssertTrue(line.moves)
    XCTAssertGreaterThan(line.value, 0.1)
    XCTAssertLessThan(line.value, before)
    line.follow(0.1, reduceMotion: false)
    line.step(0.54)
    XCTAssertTrue(line.moves)
    line.step(1.0 / 60)
    XCTAssertEqual(line.value, 0.1)
    XCTAssertFalse(line.moves)
    line.follow(0.9, reduceMotion: true)
    XCTAssertEqual(line.value, 0.9)
    XCTAssertFalse(line.moves)
  }

  @MainActor func testOnlyTheCapTravelsAndChargeLeavesItsPicturesAlone() throws {
    let wheel = WheelView(frame: Self.small)
    lay(wheel, Self.car)
    let boost = try XCTUnwrap(wheel.big.art.last)
    boost.set(down: false, charge: 0.74, reduceMotion: true)
    let layers = try XCTUnwrap(boost.root.sublayers)
    let rim = try XCTUnwrap(layers.first), cap = try XCTUnwrap(layers.last)
    layers.forEach { $0.displayIfNeeded() }
    let up = try XCTUnwrap(cap.contents as AnyObject?)
    XCTAssertEqual(rim.contentsScale, max(wheel.traitCollection.displayScale, wheel.contentScaleFactor))
    XCTAssertEqual(cap.contentsScale, rim.contentsScale)
    boost.set(down: true, charge: 0.74, reduceMotion: false)
    let held = try XCTUnwrap(cap.contents as AnyObject?)
    XCTAssertFalse(up === held)
    XCTAssertEqual(try XCTUnwrap(cap.animation(forKey: "press")).duration, 0.06, accuracy: 1e-6)
    XCTAssertNil(rim.animationKeys())
    layers.forEach { $0.displayIfNeeded() }
    boost.set(down: true, charge: 0.1, reduceMotion: false)
    for _ in 0..<36 {
      boost.step(1.0 / 60)
      XCTAssertFalse(rim.needsDisplay())
      XCTAssertTrue(held === (cap.contents as AnyObject?))
    }
    XCTAssertFalse(boost.line.moves)
    XCTAssertTrue(boost.burning)
    boost.set(down: false, charge: 0.74, reduceMotion: false)
    XCTAssertEqual(try XCTUnwrap(cap.animation(forKey: "press")).duration, 0.12, accuracy: 1e-6)
    XCTAssertTrue(up === (cap.contents as AnyObject?))
    boost.set(down: true, charge: 0.74, reduceMotion: true)
    XCTAssertNil(cap.animation(forKey: "press"))
    XCTAssertTrue(held === (cap.contents as AnyObject?))
    XCTAssertTrue(CATransform3DIsIdentity(cap.transform))
    XCTAssertTrue(CATransform3DIsIdentity(rim.transform))
  }

  @MainActor func testBoostIgnitesAtTheActualMarkAndBurnsToEmptyOrRelease() throws {
    let wheel = WheelView(frame: Self.small)
    lay(wheel, Self.car)
    let boost = try XCTUnwrap(wheel.big.art.last)
    func fill(_ charge: Double?) {
      var readings = [String: Any]()
      if let charge { readings["charge"] = ["face.south": charge] }
      wheel.instruments = GamepadInstruments(["kind": "gamepad", "instruments": readings])
    }
    for (charge, ready) in [(nil, true), (0.74, true), (0.3, true), (0.2, false), (0, false), (1, true)] as [(Double?, Bool)] {
      fill(charge)
      XCTAssertEqual(boost.line.target, charge ?? 1)
      XCTAssertEqual(boost.ready, ready, "\(String(describing: charge))")
    }
    fill(0.2)
    wheel.big.press(0)
    XCTAssertFalse(boost.burning)
    for (charge, burns) in [(0.3, true), (0.05, true), (0, false), (0.2, false), (nil, true), (0.2, true)] as [(Double?, Bool)] {
      fill(charge)
      XCTAssertEqual(boost.burning, burns, "\(String(describing: charge))")
    }
    wheel.refreshGeometry()
    wheel.layoutIfNeeded()
    let reflowed = try XCTUnwrap(wheel.big.art.last)
    XCTAssertTrue(reflowed.burning)
    wheel.big.release(0)
    XCTAssertFalse(reflowed.burning)
    wheel.big.press(0)
    XCTAssertFalse(reflowed.burning, "a fresh press needs the mark again")
    wheel.big.release(0)
  }

  @MainActor func testGaugeSweepThresholdAndIgnitionLight() {
    XCTAssertEqual(CockpitPaint.divisions, 50)
    let size = CGSize(width: 220, height: 220)
    func pixel(_ image: [UInt8], radius: CGFloat, degrees: CGFloat) -> (r: Int, g: Int, b: Int) {
      let a = degrees * CGFloat.pi / 180
      let x = Int(110 + radius * cos(a)), y = Int(108.5 + radius * sin(a))
      let i = (220 * y + x) * 4
      return (Int(image[i]), Int(image[i + 1]), Int(image[i + 2]))
    }
    func gauge(_ charge: Double, lit: Bool, held: Bool = false) -> [UInt8] {
      drawn(size) {
        CockpitPaint.chargeArc($0, charge: charge, on: lit, burning: lit && held)
        CockpitPaint.lamps($0, kind: .boost, down: held, lit: lit)
      }
    }
    let low = gauge(0.2, lit: false, held: true), ready = gauge(0.5, lit: true)
    let burning = gauge(0.2, lit: true, held: true), empty = gauge(0, lit: false)
    let grey = pixel(low, radius: 76.5, degrees: 160)
    XCTAssertEqual(grey.r, 174, accuracy: 2)
    XCTAssertEqual(grey.g, 179, accuracy: 2)
    XCTAssertEqual(grey.b, 187, accuracy: 2)
    XCTAssertEqual(pixel(low, radius: 76.5, degrees: 190).r, 0)
    XCTAssertEqual(pixel(empty, radius: 76.5, degrees: 160).r, 0)
    XCTAssertGreaterThan(pixel(ready, radius: 76.5, degrees: 260).r, 220)
    XCTAssertLessThan(pixel(ready, radius: 76.5, degrees: 280).r, 10)
    XCTAssertLessThan(pixel(ready, radius: 57.8, degrees: 0).r, 10)
    XCTAssertGreaterThan(pixel(burning, radius: 57.8, degrees: 0).r, 220)
    XCTAssertLessThan(pixel(low, radius: 57.8, degrees: 0).r, 160)
    XCTAssertGreaterThan(pixel(burning, radius: 76.5, degrees: 160).g, 160)
    XCTAssertGreaterThan(pixel(ready, radius: 72, degrees: 90).r, 220)
    XCTAssertLessThan(pixel(low, radius: 72, degrees: 90).r, 80)
    for mark in [0.3, 0.65, 1.0] {
      let picture = drawn(size) { CockpitPaint.collar($0, kind: .boost, radius: 95, needs: mark) }
      let index = pixel(picture, radius: 66, degrees: 130 + CGFloat(mark) * 280)
      XCTAssertGreaterThan(index.r, 150, "mark at \(mark)")
    }
  }
  /// What `paint` leaves on black, with its middle in the middle of the picture.
  @MainActor private func drawn(_ size: CGSize, _ paint: (CGContext) -> Void) -> [UInt8] {
    let format = UIGraphicsImageRendererFormat(); format.scale = 1
    let image = UIGraphicsImageRenderer(size: size, format: format).image { c in
      Paint.begin(c.cgContext)
      c.cgContext.setFillColor(UIColor.black.cgColor); c.cgContext.fill(CGRect(origin: .zero, size: size))
      c.cgContext.translateBy(x: size.width / 2, y: size.height / 2)
      paint(c.cgContext)
    }
    let width = Int(size.width), height = Int(size.height)
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    bytes.withUnsafeMutableBytes { b in
      let ctx = CGContext(data: b.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      ctx.draw(image.cgImage!, in: CGRect(origin: .zero, size: size))
    }
    return bytes
  }
  /// Use actual ink, including colour glyphs and fallback fonts. Both corners must clear the wall
  /// even on the small key, at the bottom of its travel.
  @MainActor func testLegendsFitTheBowlInEveryLanguageAndWithEmoji() throws {
    let side = 160
    func check(_ word: String, kind: CockpitPaint.Kind, radius: CGFloat) {
      let face = kind.size - 1.7
      let bytes = drawn(CGSize(width: side, height: side)) {
        CockpitPaint.legend($0, .text(word), size: kind.typeSize, radius: radius, face: face, ink: .white, lit: false)
      }
      var box = CGRect.null
      for y in 0..<side {
        for x in 0..<side {
          let i = (y * side + x) * 4
          if max(bytes[i], bytes[i + 1], bytes[i + 2]) > 50 {
            box = box.union(CGRect(x: x, y: y, width: 1, height: 1))
          }
        }
      }
      let tag = "\(word) on \(kind), radius \(radius)"
      XCTAssertFalse(box.isEmpty, tag)
      guard !box.isEmpty else { return }
      XCTAssertEqual(box.midX, 80, accuracy: 3, tag)
      XCTAssertEqual(box.midY, 80, accuracy: 3, tag)
      XCTAssertLessThanOrEqual(box.width, face * 1.55 + 2, tag)
      XCTAssertLessThanOrEqual(hypot(box.width, box.height) / 2, face * 0.805 + 2, tag)
      XCTAssertGreaterThan(box.height, 5, tag)
    }
    for tag in L10n.tags {
      let catalog = L10n.load(tag)
      XCTAssertEqual(catalog.tag, tag)
      check(catalog.text("FIRE"), kind: .fire, radius: 74)
      for label in ["START", "DISCONNECT"] { check(catalog.text(label), kind: .start, radius: 40) }
    }
    for word in ["HORN", "BINOCULARS", "WWWWWWWWWW", "தொலைநோக்கி", "مُحرّك", "加速", "🚀", "GO🚀", String(repeating: "🚀", count: 10)] {
      check(word, kind: .plain, radius: 100)
      check(word, kind: .boost, radius: 46)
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
  @MainActor func testEveryCapShowsAPressAndKeepsItsColourAcrossFinishes() throws {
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
          XCTAssertLessThan(coloured, 0.01, message)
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

  @MainActor func testDriftUsesTheFullPlainCapAndOnlyFireHasARedFace() {
    func face(_ kind: CockpitPaint.Kind, _ label: String = "") -> [UInt8] {
      drawn(CGSize(width: 200, height: 200)) {
        CockpitPaint.face($0, kind: kind, radius: 100, mark: .text(label), down: false, lit: false)
      }
    }
    let plain = face(.plain), drift = face(.init(.tire)), fire = face(.fire), start = face(.start)
    XCTAssertEqual(plain, drift)
    let rim = (94 * 200 + 171) * 4
    XCTAssertGreaterThan(drift[rim], 0)
    XCTAssertEqual(start[rim], 0)
    let centre = (94 * 200 + 100) * 4
    for dark in [plain, start, face(.boost)] {
      XCTAssertLessThan(dark[centre], 60)
      XCTAssertLessThan(abs(Int(dark[centre]) - Int(dark[centre + 2])), 15)
    }
    XCTAssertGreaterThan(fire[centre], 145)
    XCTAssertLessThan(fire[centre + 1], 55)
    let horn = face(.plain, "HORN")
    let letters = stride(from: 0, to: plain.count, by: 4).filter { Int(horn[$0]) - Int(plain[$0]) > 120 }
    // A black text outline eats into the pale strokes and leaves far too little visible ink.
    XCTAssertGreaterThan(letters.count, 300)
    XCTAssertLessThan(letters.count, 600)
  }

  @MainActor func testRegularFireAndBothEngineKeysUseTheMachinedButton() throws {
    let flight = FlightView(frame: Self.wide)
    lay(flight, nil)
    let fire = try place("flight.fire", flight)
    let idle = BodyGlowTests.picture(flight, scale: 1)
    let p = (Int(fire.midY + 15) * 1000 + Int(fire.midX)) * 4
    XCTAssertGreaterThan(idle[p], 150)
    XCTAssertLessThan(idle[p + 1], 70)
    flight.demoFire(true)
    XCTAssertGreaterThan(changed(idle, BodyGlowTests.picture(flight, scale: 1), fire, share: 0.8, width: 1000), 0.1)
    flight.demoFire(false)
    for view in [WheelView(frame: Self.wide) as DrawnSurface, flight] {
      lay(view, Self.car)
      let c = view.view(CockpitDash(bounds: view.hardware, width: view.canvas.width).start)
      let area = CGRect(x: c.x - 40, y: c.y - 40, width: 80, height: 80)
      let up = BodyGlowTests.picture(view, scale: 1)
      let i = (Int(c.y + 9) * 1000 + Int(c.x)) * 4
      XCTAssertLessThan(up[i], 80)
      let ring = (Int(c.y) * 1000 + Int(c.x + 29)) * 4
      XCTAssertGreaterThan(up[ring], 120)
      (view as? WheelView)?.demoPress(9, true)
      (view as? FlightView)?.demoPress(9, true)
      XCTAssertGreaterThan(changed(up, BodyGlowTests.picture(view, scale: 1), area, share: 0.8, width: 1000), 0.07)
      view.letGo()
      view.disconnects = true
      XCTAssertGreaterThan(changed(up, BodyGlowTests.picture(view, scale: 1), area, share: 0.4, width: 1000), 0.05)
    }
  }

  // MARK: A game's own list

  private let game = #""title":"Car Demo","modes":["wheel"],"cockpit":{"left":{"button":"face.west","label":"DRIFT","look":"tire"},"right":{"button":"face.south","label":"BOOST","look":"boost"}}"#
  private func paused(_ at: Int) -> String { game + #","menu":{"title":"PAUSED","rows":["RESUME","RESET CAR",{"label":"CHANGE VIEW","value":"BEHIND"}],"at":"# + "\(at)}" }

  /// A phone in a game, with what it sends.
  @MainActor private final class Phone {
    let controller = GameViewController()
    private(set) var sent = [[Double]](), axes = [[Double]](), rows = [Int]()
    init() {
      controller.loadViewIfNeeded()
      controller.view.frame = CGRect(x: 0, y: 0, width: 875, height: 402)
      controller.session.captureInputSink = { [weak self] in self?.sent.append($0["buttons"] as? [Double] ?? []); self?.axes.append($0["axes"] as? [Double] ?? []) }
      controller.session.captureEventSink = { [weak self] in
        guard $0["event"] as? String == "menu", let row = ($0["payload"] as? [String: Any])?["row"] as? Int else { return }
        self?.rows.append(row)
      }
    }
    var pad: ControllerPad { controller.pad }
    var wheel: WheelView? { pad.mirror as? WheelView }
    var flight: FlightView? { pad.mirror as? FlightView }
    /// How far the gas or the throttle was open, and where the sticks stood, in the last thing the game heard.
    var power: Double { sent.last?[7] ?? -1 }
    var sticks: [Double] { axes.last ?? [] }
    /// The numbers of the buttons the game was last told are held.
    var held: [Int] { (sent.last ?? []).enumerated().filter { $0.element > 0 }.map { $0.offset } }
    func show(_ view: [String: Any]) {
      controller.render(view)
      controller.view.setNeedsLayout(); controller.view.layoutIfNeeded()
      pad.layoutIfNeeded(); wheel?.layoutIfNeeded(); flight?.layoutIfNeeded()
    }
    /// What a gamepad connected to the phone reports.
    func gamepad(_ buttons: [Int] = [], _ axes: [Double] = [0, 0, 0, 0]) {
      var c = Controls()
      for i in buttons { c.buttons[i] = 1 }
      c.axes = axes
      controller.physicalInput(c)
    }
    /// In the phone's own menu another shape is chosen, one after the other, and the menu is closed.
    func choose(_ shapes: String...) {
      pad.onMenu?()
      for shape in shapes { controller.applyControllerSettings(["mode": shape]) }
      pad.screen.goBack()
      controller.view.layoutIfNeeded(); pad.layoutIfNeeded(); wheel?.layoutIfNeeded(); flight?.layoutIfNeeded()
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
  /// The game may move its list while a finger is on it. The finger chose the row it went down on, and only
  /// while that row is still under it.
  @MainActor func testATapOnARowThatMovedOrChangedChoosesNothing() throws {
    let names = (1...12).map { "ROW \($0)" }
    func list(_ at: Int, _ names: [String], value: String = "OFF", help: String = "One.") -> String {
      let rows = names.map { "{\"label\":\"\($0)\",\"value\":\"\(value)\",\"help\":\"\(help)\"}" }.joined(separator: ",")
      return "\"title\":\"Car Demo\",\"menu\":{\"title\":\"PAUSED\",\"rows\":[\(rows)],\"at\":\(at)}"
    }
    let other = names.enumerated().map { $0.offset == 0 ? "RESTART" : $0.element }
    let cases: [(what: String, start: Int, next: String, chosen: [Int])] = [
      ("the list scrolled a row further", 3, list(4, names), []), ("another row stands there now", 3, list(3, other), []), ("the list is short now", 3, list(0, Array(names.dropFirst(11))), []),
      ("the marked row moved", 1, list(2, names), [0]), ("a value and the help changed", 3, list(3, names, value: "ON", help: "Two."), [0])]
    for test in cases {
      let phone = Phone(); defer { phone.controller.session.close() }
      phone.show(try view(list(test.start, names)))
      let touch = finger(on: try XCTUnwrap(phone.read().dropFirst().first).accessibilityFrameInContainerSpace)
      phone.pad.screen.touchesBegan([touch], with: nil)
      phone.show(try view(test.next)); _ = phone.read()
      phone.pad.screen.touchesEnded([touch], with: nil)
      XCTAssertEqual(phone.rows, test.chosen, test.what)
    }
    // VoiceOver's row is the one it read, too.
    let phone = Phone(); defer { phone.controller.session.close() }
    phone.show(try view(list(3, names)))
    let read = phone.read()
    phone.show(try view(list(3, other)))
    _ = read[1].accessibilityActivate(); XCTAssertEqual(phone.rows, []); _ = read[2].accessibilityActivate(); XCTAssertEqual(phone.rows, [1])
  }
  /// A row's explanation is read with the row. And a list that does not change is not drawn again: only the
  /// phone's own menu keeps its values fresh.
  @MainActor func testAListIsReadWithItsHelpAndRestsWhileNothingChanges() async throws {
    let phone = Phone(); defer { phone.controller.session.close() }
    phone.show(try view(#""title":"Car Demo","menu":{"title":"PAUSED","rows":["RESUME",{"label":"RESTART","value":"LAP 2","help":"Erases this run."}],"at":0}"#))
    XCTAssertEqual(phone.read().map { $0.accessibilityHint }, [nil, nil, "Erases this run."])
    XCTAssertEqual(phone.pad.screen.menu?.spoken(1), "2. RESTART, LAP 2")
    let glass = phone.pad.screen.layer
    glass.displayIfNeeded(); XCTAssertFalse(glass.needsDisplay())
    try await Task.sleep(for: .milliseconds(1200))
    XCTAssertFalse(glass.needsDisplay(), "a game's list rests")
    phone.pad.onMenu?(); glass.displayIfNeeded()
    try await Task.sleep(for: .milliseconds(1200))
    XCTAssertTrue(glass.needsDisplay())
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

  // MARK: Nothing carries over

  private let party = #""title":"Couch Party""#, partyList = #""title":"Couch Party","menu":{"rows":["RESUME","RESTART"]}"#
  /// The gas is left on, or the throttle pushed up, and the finger is gone.
  @MainActor private func open(_ id: String, _ view: UIView, line: UInt = #line) throws {
    let pedal = try place(id, view, line: line), foot = finger(pedal.midX, pedal.minY + pedal.height * 0.2)
    view.touchesBegan([foot], with: nil); view.touchesEnded([foot], with: nil)
  }
  /// A new round or a waiting screen ends a gas that stays, or the next car drives off by itself. The flight
  /// stick's throttle is a lever and keeps its place.
  @MainActor func testAGasThatStaysEndsWithTheRoundAndAThrottleDoesNot() throws {
    let phone = Phone(); defer { phone.controller.session.close() }
    phone.show(try view(game))
    for (next, kind) in [(game + #","phase":"countdown""#, "gamepad"), (#""title":"Car Demo""#, "waiting")] {
      try open("wheel.gas", try XCTUnwrap(phone.wheel)); XCTAssertGreaterThan(phone.power, 0.5)
      let before = phone.sent.count
      phone.show(try view(next, kind: kind)); XCTAssertEqual(phone.power, 0, kind)
      phone.show(try view(next, kind: kind)); XCTAssertEqual(phone.power, 0, kind)
      XCTAssertGreaterThan(phone.sent.count, before)
      // On to the next game: not one frame of it has gas.
      let start = phone.sent.count
      phone.show(try view(game + #","phase":"next""#))
      XCTAssertTrue(phone.sent[start...].allSatisfy { $0[7] == 0 }, kind)
      phone.show(try view(game))
    }
    // Within a round it stays, whatever else a view changes.
    try open("wheel.gas", try XCTUnwrap(phone.wheel))
    let gas = phone.power
    phone.show(try view(#""title":"Car Demo","cockpit":{"right":{"button":"face.south","label":"HOP"}}"#)); XCTAssertEqual(phone.power, gas)

    ControllerMode.saved = .flight; ControllerMode.game = nil
    let pilot = Phone(); defer { pilot.controller.session.close() }
    pilot.show(try view(party)); try open("flight.throttle", try XCTUnwrap(pilot.flight))
    let level = pilot.power
    XCTAssertGreaterThan(level, 0.5)
    pilot.show(try view(party + #","phase":"next""#)); XCTAssertEqual(pilot.power, level)
    pilot.show(try view(partyList + #","phase":"next""#)); XCTAssertEqual(pilot.power, 0, "nothing flies on under the list")
    pilot.show(try view(party + #","phase":"next""#)); XCTAssertEqual(pilot.power, level, "the lever still stands there")
  }
  /// The lever's place belongs to the flight stick: another shape chosen over the list starts at rest.
  @MainActor func testNoOtherControllerInheritsTheThrottle() throws {
    ControllerMode.saved = .flight
    let phone = Phone(); defer { phone.controller.session.close() }
    phone.show(try view(party)); try open("flight.throttle", try XCTUnwrap(phone.flight)); XCTAssertGreaterThan(phone.power, 0.5)
    phone.show(try view(partyList)); phone.choose("gamepad")
    XCTAssertTrue(phone.pad.gameConsole, "the game's list is back on the screen")
    let start = phone.sent.count
    phone.show(try view(party))
    XCTAssertNil(phone.pad.mirror); XCTAssertFalse(phone.pad.console)
    XCTAssertGreaterThan(phone.sent.count, start)
    XCTAssertTrue(phone.sent[start...].allSatisfy { $0.allSatisfy { $0 == 0 } }); XCTAssertTrue(phone.axes[start...].allSatisfy { $0.allSatisfy { $0 == 0 } })
  }
  /// The Remote has no list of the game's. When another shape is chosen while the game has its list open, the
  /// Remote and its motion are gone before that list is there.
  @MainActor func testTheRemoteIsGoneOnceTheListOpens() throws {
    ControllerMode.saved = .remote
    let phone = Phone(); defer { phone.controller.session.close() }
    phone.show(try view(partyList))
    XCTAssertTrue(phone.pad.mirror is RemoteView); XCTAssertNil(phone.pad.screen.menu)
    phone.choose("wheel")
    XCTAssertTrue(phone.pad.gameConsole); XCTAssertEqual(phone.pad.screen.menu?.isGames, true); XCTAssertNil(phone.pad.mirror)
    XCTAssertNotNil(phone.pad.superview)
    phone.show(try view(party)); XCTAssertNotNil(phone.wheel); XCTAssertFalse(phone.pad.console)
    // There and back in the phone's menu: the list is there as the menu closes, not only with the next view.
    ControllerMode.saved = .gamepad
    let other = Phone(); defer { other.controller.session.close() }
    other.show(try view(partyList)); XCTAssertTrue(other.pad.gameConsole)
    other.choose("remote", "gamepad")
    XCTAssertTrue(other.pad.gameConsole); XCTAssertEqual(other.pad.screen.menu?.isGames, true)
  }
  /// The key of the list that closed it is let go later: by VoiceOver a tenth of a second after it, by a thumb
  /// when it likes. By then the flight stick stands there, and its throttle is not the pad's.
  @MainActor func testAKeyOfTheListLetGoLateLeavesTheThrottleAlone() async throws {
    ControllerMode.saved = .flight
    for spoken in [true, false] {
      let phone = Phone(); defer { phone.controller.session.close() }
      phone.show(try view(party)); try open("flight.throttle", try XCTUnwrap(phone.flight))
      let level = phone.power
      XCTAssertGreaterThan(level, 0.5)
      phone.show(try view(partyList)); XCTAssertEqual(phone.power, 0)
      let id = phone.pad.labelSet.confirmsAtBottom ? "face.south" : "face.east", thumb = finger(on: try place(id, phone.pad))
      if spoken { XCTAssertTrue(try XCTUnwrap((phone.pad.accessibilityElements ?? []).compactMap { $0 as? UIAccessibilityElement }.first { $0.accessibilityIdentifier == id }).accessibilityActivate()) }
      else { phone.pad.touchesBegan([thumb], with: nil) }
      XCTAssertEqual(phone.held, [0])
      phone.show(try view(party)); XCTAssertEqual(phone.power, level)
      if spoken { try await Task.sleep(for: .milliseconds(250)) } else { phone.pad.touchesMoved([thumb], with: nil); phone.pad.touchesEnded([thumb], with: nil) }
      XCTAssertEqual(phone.power, level, spoken ? "VoiceOver" : "a thumb")
    }
  }
  /// The same for the back key that closes the phone's own menu, on the glass and on a connected gamepad.
  @MainActor func testTheBackKeyOfTheSettingsLetGoLateLeavesTheThrottleAlone() throws {
    ControllerMode.saved = .flight
    for connected in [false, true] {
      let phone = Phone(); defer { phone.controller.session.close() }
      phone.show(try view(party)); try open("flight.throttle", try XCTUnwrap(phone.flight))
      let level = phone.power, back = phone.pad.labelSet.confirmsAtBottom ? 1 : 0, who = connected ? "a gamepad" : "a thumb"
      XCTAssertGreaterThan(level, 0.5)
      phone.pad.onMenu?(); phone.pad.layoutIfNeeded(); XCTAssertNotNil(phone.pad.screen.menu); XCTAssertEqual(phone.power, 0, who)
      let thumb = finger(on: try place(back == 1 ? "face.east" : "face.south", phone.pad))
      if connected { phone.gamepad([back]) } else { phone.pad.touchesBegan([thumb], with: nil) }
      XCTAssertNil(phone.pad.screen.menu, who); XCTAssertEqual(phone.power, level, who)
      let start = phone.sent.count
      if connected { phone.gamepad() } else { phone.pad.touchesMoved([thumb], with: nil); phone.pad.touchesEnded([thumb], with: nil) }
      XCTAssertTrue(phone.sent[start...].allSatisfy { $0[7] == level }, who); XCTAssertEqual(phone.sticks[3], -level, who)
    }
    // A connected gamepad has a throttle of its own. The one that is pushed further counts, and its buttons are free.
    let phone = Phone(); defer { phone.controller.session.close() }
    phone.show(try view(party))
    phone.gamepad([2], [0, 0, 0, 1]); XCTAssertEqual(phone.held, [2]); XCTAssertEqual(phone.sticks[3], 1, "a lever at zero has no say")
    try open("flight.throttle", try XCTUnwrap(phone.flight))
    let level = phone.power
    phone.gamepad([2]); XCTAssertEqual(phone.held, [2, 7]); XCTAssertEqual(phone.power, level)
    phone.gamepad([7], [0, 0, 0, -1]); XCTAssertEqual(phone.power, 1); XCTAssertEqual(phone.sticks[3], -1)
    phone.gamepad(); XCTAssertEqual(phone.power, level)
  }
  /// A thumb that still rests on the list as it closes has no say any more and stops no other: the next finger on
  /// the controller counts at once, on the gas of the wheel as on the keys of the Gamepad.
  @MainActor func testAThumbLeftOnTheListStopsNoOtherFinger() throws {
    for mode in [ControllerMode.wheel, .gamepad] {
      ControllerMode.saved = mode; ControllerMode.game = nil
      let phone = Phone(); defer { phone.controller.session.close() }
      phone.show(try view(partyList))
      let rest = finger(on: try place("dpad.left", phone.pad)), check = finger(on: try place(phone.pad.labelSet.confirmsAtBottom ? "face.south" : "face.east", phone.pad))
      phone.pad.touchesBegan([rest], with: nil); phone.pad.touchesBegan([check], with: nil); XCTAssertEqual(phone.held, [0, 14])
      phone.show(try view(party)); XCTAssertEqual(phone.held, [])
      let controller: UIView = phone.wheel ?? phone.pad, key = try place(mode == .wheel ? "wheel.gas" : "face.north", controller)
      XCTAssertEqual(phone.wheel == nil, mode == .gamepad)
      // The finger lands on the controller, not on the list that was there, and no view keeps the glass to itself.
      let at = CGPoint(x: key.midX, y: key.minY + key.height * 0.3)
      var under = phone.controller.view.hitTest(controller.convert(at, to: phone.controller.view), with: nil)
      XCTAssertTrue(under === controller, mode.rawValue); XCTAssertTrue(controller.isMultipleTouchEnabled)
      while let view = under { XCTAssertFalse(view.isExclusiveTouch); under = view.superview }
      XCTAssertFalse(phone.pad.isExclusiveTouch); XCTAssertFalse(phone.pad.screen.isExclusiveTouch)
      let next = finger(at.x, at.y)
      controller.touchesBegan([next], with: nil)
      let held = mode == .wheel ? [7] : [3]
      XCTAssertEqual(phone.held, held, mode.rawValue)
      for thumb in [rest, check] { phone.pad.touchesMoved([thumb], with: nil); phone.pad.touchesEnded([thumb], with: nil); XCTAssertEqual(phone.held, held, mode.rawValue) }
      controller.touchesEnded([next], with: nil)
    }
  }
  /// The Gamepad's tilt steering starts afresh after a list: the phone was held some other way meanwhile.
  @MainActor func testTheAngleFromBeforeAListNeverSteersAfterIt() throws {
    ControllerMode.saved = .gamepad
    let phone = Phone(); defer { phone.controller.session.close() }
    phone.show(try view(party))
    phone.controller.applyControllerSettings(["steering": "on"])
    func turned() { phone.controller.steer(0.8, at: nil); XCTAssertEqual(phone.sticks, [0.8, 0, 0, 0]) }
    turned()
    let start = phone.axes.count
    phone.show(try view(partyList)); phone.show(try view(party))
    XCTAssertGreaterThan(phone.axes.count, start + 1); XCTAssertTrue(phone.axes[start...].allSatisfy { $0[0] == 0 })
    turned()
    let own = phone.axes.count
    phone.pad.onMenu?(); phone.pad.screen.goBack()
    XCTAssertTrue(phone.axes[own...].allSatisfy { $0[0] == 0 }, "the phone's own menu")
  }
  /// A gamepad connected to the phone works the list as the menu pad does and sends the game nothing else. What
  /// is still held on it as the list opens or closes counts once it was let go.
  @MainActor func testAConnectedGamepadWorksTheListAndHoldsNothingAcrossIt() throws {
    let phone = Phone(); defer { phone.controller.session.close() }
    let rest = [0.0, 0, 0, 0]
    phone.show(try view(game)); phone.gamepad([9]); XCTAssertEqual(phone.held, [9])
    phone.show(try view(paused(0))); XCTAssertEqual(phone.held, [])
    // START is still down when the trigger follows. Another START would close the list again.
    phone.gamepad([9, 7], [0, 0, 1, 1]); XCTAssertEqual(phone.held, []); XCTAssertEqual(phone.sticks, rest)
    phone.gamepad([7]); phone.gamepad([9, 7]); XCTAssertEqual(phone.held, [9], "pressed afresh"); phone.gamepad()
    // The bottom button is the check and the right one is back on every phone.
    for button in 0..<16 {
      phone.gamepad([button], [0, 0, 0.9, 0.9]); XCTAssertEqual(phone.held, [0, 1, 9, 12, 13, 14, 15].contains(button) ? [button] : [], "\(button)"); XCTAssertEqual(phone.sticks, rest)
      phone.gamepad(); XCTAssertEqual(phone.held, [])
    }
    // The left stick is the arrows, the stronger direction only.
    for (x, y, held) in [(0, -0.55, []), (0, -0.62, [12]), (0.3, -0.45, [12]), (0, -0.35, []), (0.9, 0.7, [15]), (0.2, 0.3, []), (-0.7, 0.3, [14]), (0, 0, []), (0.1, 1, [13]), (0, 0, [])] as [(Double, Double, [Int])] {
      phone.gamepad([], [x, y, 0, 0]); XCTAssertEqual(phone.held, held, "\(x) \(y)"); XCTAssertEqual(phone.sticks, rest)
    }
    // The check closes the list, and the thumb is still on it in the game. Sticks and triggers are positions and count at once.
    phone.gamepad([0]); XCTAssertEqual(phone.held, [0]); phone.show(try view(game)); XCTAssertEqual(phone.held, [])
    phone.gamepad([0, 7], [0.8, 0, 0, 0]); XCTAssertEqual(phone.held, [7]); XCTAssertEqual(phone.sticks, [0.8, 0, 0, 0])
    phone.gamepad([7]); phone.gamepad([0, 7]); XCTAssertEqual(phone.held, [0, 7])
    // A stick that is pushed as the list opens moves nothing before it was back.
    phone.gamepad([], [0, 1, 0, 0]); phone.show(try view(paused(0))); phone.gamepad([], [0, 0.9, 0, 0]); XCTAssertEqual(phone.held, [])
    phone.gamepad([], [0, 0.2, 0, 0]); phone.gamepad([], [0, 0.9, 0, 0]); XCTAssertEqual(phone.held, [13]); phone.gamepad()
    // The phone's own menu in between: a button that is still down neither chooses there nor in the list after it.
    phone.gamepad([0, 1]); phone.pad.onMenu?()
    let menu = try XCTUnwrap(phone.pad.screen.menu)
    phone.gamepad([0, 1], [0.1, 0, 0, 0]); XCTAssertTrue(phone.pad.screen.menu === menu); XCTAssertTrue(menu.isMain)
    phone.pad.screen.goBack(); phone.gamepad([0, 1]); XCTAssertEqual(phone.pad.screen.menu?.isGames, true); XCTAssertEqual(phone.held, [])
  }
  /// Button 8 is only a number: a game's own button may send it, and a connected gamepad has it. Neither says
  /// DISCONNECT, so neither leaves.
  @MainActor func testOnlyTheKeyThatSaysDisconnectLeaves() throws {
    let phone = Phone(); defer { phone.controller.session.close() }
    let session = phone.controller.session
    session.closed = false; session.ready = true
    session.receiveRoomState(["room": ["host": true]])
    phone.show(try view(#""title":"Car Demo","modes":["wheel"],"cockpit":{"left":{"button":"menu.select","label":"CAMERA"}}"#))
    let wheel = try XCTUnwrap(phone.wheel), camera = finger(on: try place("wheel.button8", wheel)), key = finger(on: try place("wheel.start", wheel))
    wheel.touchesBegan([camera], with: nil); XCTAssertEqual(phone.held, [8]); wheel.touchesEnded([camera], with: nil)
    session.receiveRoomState(["room": ["host": false]]); XCTAssertTrue(wheel.disconnects)
    wheel.touchesBegan([camera], with: nil); wheel.touchesEnded([camera], with: nil); XCTAssertFalse(session.closed)
    phone.gamepad([8]); phone.gamepad(); XCTAssertFalse(session.closed)
    wheel.touchesBegan([key], with: nil); XCTAssertFalse(session.closed); XCTAssertEqual(phone.held, [])
    wheel.touchesEnded([key], with: nil); XCTAssertTrue(session.closed)
  }
}
