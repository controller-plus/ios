import CoreGraphics
import Foundation

// Build your own controller: a left part, a right part and a shoulder row on the pad's body.
// A side can hold two parts: a stick or a D-pad under its buttons, or one of those two under the
// other. Such a side is a part of its own ("buttons-9-over-stick").
// A port of the developer kit's web/gamepad-parts.mjs (and the pieces of gamepad-layout.mjs it
// uses), number for number, so a game or computer that asks for parts gets the same controller
// here as in the browser (tests/parts-vectors.json holds the kit's own results). Pure numbers,
// no UIKit: the drawing and the touch handling are in ControllerPad.

/// The standard controls, in input-frame order.
enum StandardControls {
  static let buttons = ["face.south", "face.east", "face.west", "face.north", "shoulder.left", "shoulder.right", "trigger.left", "trigger.right",
    "menu.select", "menu.start", "stick.left.press", "stick.right.press", "dpad.up", "dpad.down", "dpad.left", "dpad.right"]
  static func index(_ id: String?) -> Int? { id.flatMap { buttons.firstIndex(of: $0) } }
}

/// A combination of parts, as a game, a computer or the player asks for it.
struct PartsChoice: Equatable {
  /// The first nine are the parts every phone that knows parts has; the rest are two parts on a side.
  static let partIDs = ["dpad", "stick", "stick-dpad", "buttons-2", "buttons-4", "buttons-6", "buttons-9", "stick-buttons", "none",
    "dpad-over-stick", "buttons-2-over-stick", "buttons-2-over-dpad", "buttons-4-over-dpad", "buttons-6-over-stick", "buttons-6-over-dpad", "buttons-9-over-stick", "buttons-9-over-dpad"]
  static let shoulderIDs = ["none", "lr", "lr-triggers"]
  /// The parts a picker offers first: one part each. Every other part is one of these with a second under it.
  static let firstIDs = ["dpad", "stick", "buttons-2", "buttons-4", "buttons-6", "buttons-9", "none"]
  /// What a side's second part can be.
  static let secondIDs = ["stick", "dpad"]
  /// The two parts of a side that has two: the upper one, then the one under it.
  static let pairs: [String: [String]] = [
    "stick-dpad": ["stick", "dpad"], "stick-buttons": ["buttons-4", "stick"], "dpad-over-stick": ["dpad", "stick"],
    "buttons-2-over-stick": ["buttons-2", "stick"], "buttons-2-over-dpad": ["buttons-2", "dpad"], "buttons-4-over-dpad": ["buttons-4", "dpad"],
    "buttons-6-over-stick": ["buttons-6", "stick"], "buttons-6-over-dpad": ["buttons-6", "dpad"], "buttons-9-over-stick": ["buttons-9", "stick"], "buttons-9-over-dpad": ["buttons-9", "dpad"],
  ]
  static let partNames = ["dpad": "D-pad", "stick": "Stick", "stick-dpad": "Stick over D-pad", "buttons-2": "Two buttons", "buttons-4": "Four buttons",
    "buttons-6": "Six buttons", "buttons-9": "Nine buttons", "stick-buttons": "Stick with four buttons", "none": "Nothing",
    "dpad-over-stick": "D-pad over stick", "buttons-2-over-stick": "Two buttons over stick", "buttons-2-over-dpad": "Two buttons over D-pad", "buttons-4-over-dpad": "Four buttons over D-pad",
    "buttons-6-over-stick": "Six buttons over stick", "buttons-6-over-dpad": "Six buttons over D-pad", "buttons-9-over-stick": "Nine buttons over stick", "buttons-9-over-dpad": "Nine buttons over D-pad"]
  /// Short enough for one LCD row's value.
  static let partShort = ["dpad": "D-pad", "stick": "Stick", "stick-dpad": "Stick+Dpad", "buttons-2": "2 buttons", "buttons-4": "4 buttons",
    "buttons-6": "6 buttons", "buttons-9": "9 buttons", "stick-buttons": "Stick+4", "none": "Nothing",
    "dpad-over-stick": "Dpad+Stick", "buttons-2-over-stick": "2+Stick", "buttons-2-over-dpad": "2+D-pad", "buttons-4-over-dpad": "4+D-pad",
    "buttons-6-over-stick": "6+Stick", "buttons-6-over-dpad": "6+D-pad", "buttons-9-over-stick": "9+Stick", "buttons-9-over-dpad": "9+D-pad"]
  static let shoulderNames = ["none": "No shoulder keys", "lr": "L and R", "lr-triggers": "L and R with triggers"]
  static let shoulderShort = ["none": "None", "lr": "L R", "lr-triggers": "L R L2 R2"]
  static let help = ["part-left": "What sits under your left thumb.", "part-right": "What sits under your right thumb.",
    "part-shoulders": "The keys on top: none, L and R, or with L2 and R2.",
    "part-left-2": "A stick or a D-pad under the left part, further in.", "part-right-2": "A stick or a D-pad under the right part, further in."]
  /// What can go under a part: a stick or a D-pad under buttons, a D-pad under a stick, a stick under a D-pad.
  static func under(_ first: String) -> [String] { PartsGeometry.buttonParts[first] != nil ? secondIDs : first == "stick" ? ["dpad"] : first == "dpad" ? ["stick"] : [] }
  /// The part that is `first` with `second` under it ("buttons-9" and "stick" give
  /// "buttons-9-over-stick"), `first` itself when nothing can or does go under it, nil for an
  /// unknown first part. Buttons always sit on top: a stick or a D-pad named first goes under them.
  static func pairPart(_ first: String, _ second: String? = nil) -> String? {
    var first = first, second = second
    if let below = second, PartsGeometry.buttonParts[below] != nil, secondIDs.contains(first) { second = first; first = below }
    guard firstIDs.contains(first) else { return nil }
    return partIDs.first { id in pairs[id].map { $0[0] == first && $0[1] == second } ?? false } ?? first
  }
  /// The one or two parts a part id is, the upper one first; none for "none".
  static func sideParts(_ id: String) -> [String] { pairs[id] ?? (id == "none" ? [] : [id]) }
  /// A side as a picker shows it: its first part and the one under it, "none" where there is none.
  func sideChoice(_ side: String) -> (first: String, second: String) {
    let stack = Self.sideParts(part(side))
    return (stack.first ?? "none", stack.count > 1 ? stack[1] : "none")
  }
  /// Whether a side of this combination is two parts beyond the two every phone has always had.
  var needsTwoParts: Bool { [left, right].contains { (Self.partIDs.firstIndex(of: $0) ?? 0) > 8 } }
  /// Today's layouts are named combinations.
  static let named: [String: PartsChoice] = [
    "classic": PartsChoice(left: "dpad", right: "buttons-4", shoulders: "lr"),
    "full": PartsChoice(left: "stick-dpad", right: "stick-buttons", shoulders: "lr-triggers"),
    "stick": PartsChoice(left: "stick", right: "buttons-4", shoulders: "lr"),
    "two": PartsChoice(left: "dpad", right: "buttons-2", shoulders: "lr"),
  ]
  static let namedOrder = ["classic", "full", "stick", "two"]

  var left: String, right: String, shoulders: String
  var names: [String: String]? = nil
  var colors: [String: Int]? = nil

  func part(_ side: String) -> String { side == "left" ? left : right }
  var key: String { "\(left)+\(right)+\(shoulders)" }
  /// The combination without its own names and colours.
  var bare: PartsChoice { PartsChoice(left: left, right: right, shoulders: shoulders) }
  /// The built-in layout this combination is, or nil. Names and colours do not matter here.
  var namedLayout: String? { Self.namedOrder.first { Self.named[$0]!.left == left && Self.named[$0]!.right == right && Self.named[$0]!.shoulders == shoulders } }
  static func of(layout id: String) -> PartsChoice? { named[id] }

  /// The button ids a combination has (names and colours may only name these).
  var buttonIDs: Set<String> {
    Set(["left", "right"].flatMap { side in (PartsGeometry.buttonsSpec(part(side))?.natural ?? []).indices.map { "part.\(side).\($0 + 1)" } })
  }
  /// A checked copy of a request, or nil when it names anything unknown (it is then ignored as a
  /// whole). `shoulders` may be left out (L and R). Malformed names and colours, or ones for a
  /// button this combination does not have, are dropped one by one.
  static func normalize(_ value: Any?) -> PartsChoice? {
    guard let v = value as? [String: Any] else { return nil }
    let shoulders = v["shoulders"] == nil ? "lr" : v["shoulders"]
    guard let left = v["left"] as? String, let right = v["right"] as? String, let row = shoulders as? String,
      partIDs.contains(left), partIDs.contains(right), shoulderIDs.contains(row) else { return nil }
    var out = PartsChoice(left: left, right: right, shoulders: row)
    let ids = out.buttonIDs
    func pick<T>(_ source: Any?, _ valid: (Any) -> T?) -> [String: T]? {
      guard let source = source as? [String: Any] else { return nil }
      // The kit keeps the first 18 valid entries in the object's own order; JSON objects reach
      // here unordered, so the ids are taken in sorted order (a real request has far fewer).
      var kept = [String: T]()
      for id in source.keys.sorted() where ids.contains(id) && kept.count < 18 { if let ok = valid(source[id]!) { kept[id] = ok } }
      return kept.isEmpty ? nil : kept
    }
    out.names = pick(v["names"]) { value in
      guard let s = value as? String, (1...3).contains(s.unicodeScalars.count), s.unicodeScalars.allSatisfy({ (0x21...0x7e).contains($0.value) }) else { return nil }
      return s
    }
    out.colors = pick(v["colors"]) { value in
      guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue == n.doubleValue.rounded(), (0...3).contains(n.intValue) else { return nil }
      return n.intValue
    }
    return out
  }
  /// As a view or a saved choice carries it.
  var json: [String: Any] {
    var out: [String: Any] = ["left": left, "right": right, "shoulders": shoulders]
    if let names { out["names"] = names }
    if let colors { out["colors"] = colors }
    return out
  }
  /// The built-in layout to show where parts are not known: its own name when it is a built-in
  /// one, else classic when everything it sends exists on the D-pad layout, else full.
  var nearestLayout: String {
    if let named = namedLayout { return named }
    let classic: Set<String> = ["face.south", "face.east", "face.west", "face.north", "dpad", "shoulder.left", "shoulder.right"]
    var used = PartsGeometry.controls(self).flatMap { [$0.sends, $0.press] }.compactMap { $0 }
    if shoulders == "lr-triggers" { used.append("trigger.left") }
    return used.allSatisfy { classic.contains($0) } ? "classic" : "full"
  }
}

/// One control a part adds: its id, what it sends before anyone maps it (a standard control id,
/// or nil for an extra button that travels in part-keys), its own name and colour.
struct PartControl: Equatable {
  enum Kind: String { case stick, dpad, button }
  var id: String, side: String, part: String, kind: Kind
  var slot = 0
  var sends: String?
  var press: String?
  var name: String?
  var color: Int?
  /// What its cap shows: its own name, else the letter of what it sends, else the short name.
  func capName(_ labels: [String: String]) -> String {
    if let name { return name }
    guard let sends else { return "" }
    return labels[sends] ?? PartsGeometry.targetNames[sends] ?? ""
  }
}

/// A rectangle as the kit's arrays carry it: no standardising of negative sizes.
struct PartsBox: Equatable {
  var x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat
  var cg: CGRect { CGRect(x: x, y: y, width: w, height: h) }
  func contains(_ p: CGPoint) -> Bool { p.x >= x && p.x <= x + w && p.y >= y && p.y <= y + h }
}

/// The screen a parts layout fills, in design units.
struct PartsScreen: Equatable {
  var width: CGFloat, height: CGFloat
  /// Points per design unit.
  var scale: CGFloat
  /// Room the controls leave at the sides and the bottom.
  var side: CGFloat, bottom: CGFloat
  /// Where hardware may go (left, top, right, bottom edges).
  var bounds: (left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat)
  static func == (a: PartsScreen, b: PartsScreen) -> Bool {
    a.width == b.width && a.height == b.height && a.scale == b.scale && a.side == b.side && a.bottom == b.bottom
      && a.bounds.left == b.bounds.left && a.bounds.top == b.bounds.top && a.bounds.right == b.bounds.right && a.bounds.bottom == b.bounds.bottom
  }
}

/// One element of a part, drawn by the pad's own painter: a D-pad, a stick or a group of buttons.
struct PartElement {
  enum Kind: String { case dpad, stick, buttons }
  enum Shape: String { case diamond, two, six, nine }
  struct Row { var pivot: CGPoint, radius: CGFloat, from: CGFloat, to: CGFloat, half: CGFloat }
  var side: String, part: String, type: Kind, role: String
  var shape: Shape?
  var center: CGPoint, radius: CGFloat
  var outer: CGFloat?
  var dish: CGFloat = 0, cap: CGFloat = 0, spread: CGFloat = 0
  var recess: CGFloat = 0, arm: CGFloat = 0, well: CGFloat = 0
  var plate: (half: CGFloat, corner: CGFloat)?
  var pitch: CGFloat = 0
  var caps: [(slot: Int, center: CGPoint)] = []
  var rows: [Row] = []
  func moved(_ dx: CGFloat) -> PartElement {
    var e = self
    e.center.x += dx
    e.caps = caps.map { ($0.slot, CGPoint(x: $0.center.x + dx, y: $0.center.y)) }
    e.rows = rows.map { Row(pivot: CGPoint(x: $0.pivot.x + dx, y: $0.pivot.y), radius: $0.radius, from: $0.from, to: $0.to, half: $0.half) }
    return e
  }
}

/// A part control where it is: the list the painter, the touch handling and the reports share.
struct PlacedPartControl {
  struct Direction { var id: String, button: Int, center: CGPoint, size: CGFloat }
  var control: PartControl
  /// The standard id it presses (or its own id for an extra, or a second D-pad's own id).
  var target: String
  var center: CGPoint
  /// A round target's radius, or nil for the nine's square cells (`width`).
  var radius: CGFloat?
  var width: CGFloat?
  var cap: CGFloat = 0, arm: CGFloat = 0, travel: CGFloat = 0
  var element: Int
  var directions: [Direction] = []
  var id: String { control.id }
  var kind: PartControl.Kind { control.kind }
}

/// A touch target, in the order the kit hit-tests them.
struct PartsTarget: Equatable {
  enum Shape: Equatable { case circle(CGFloat), rect(PartsBox), box(width: CGFloat, height: CGFloat, angle: CGFloat) }
  var id: String, kind: String, center: CGPoint, shape: Shape
  /// The part control this target belongs to, if any.
  var control: String?
  func contains(_ p: CGPoint) -> Bool {
    switch shape {
    case .circle(let r): return hypot(p.x - center.x, p.y - center.y) <= r
    case .rect(let b): return b.contains(p)
    case .box(let w, let h, let angle):
      let a = -angle * .pi / 180, x = p.x - center.x, y = p.y - center.y
      let u = x * cos(a) - y * sin(a), v = x * sin(a) + y * cos(a)
      return abs(u) <= w / 2 && abs(v) <= h / 2
    }
  }
}

/// The numbers of a built-in layout, for a named combination that carries names or colours of its
/// own: it keeps the built-in numbers and gains parts.
struct BuiltInNumbers {
  var kind: String, twoButtons: Bool
  var dpad: CGPoint, recess: CGFloat, arm: CGFloat
  var face: CGPoint, dish: CGFloat, faceRadius: CGFloat, spread: CGFloat
  /// Top, right, bottom, left.
  var faces: [CGPoint?]
  var leftStick: CGPoint?, rightStick: CGPoint?, well: CGFloat, cap: CGFloat
  var lcd: PartsBox, brand: CGPoint, brandSize: CGFloat
  var select: CGPoint, start: CGPoint, menu: CGPoint, menuRadius: CGFloat, pillLength: CGFloat, pillThickness: CGFloat
  var grips: [PartsGeometry.Grip], topDip: CGFloat, waist: CGFloat
  var triggers: Bool, triggerStyle: String
  /// L2 and R2 beside the screen (left, right), when they are there.
  var innerTriggers: [CGPoint]?
}

/// The layout of a combination on a screen, as the kit's partsLayout returns it.
struct PartsGeometry {
  struct Grip: Equatable { var peak: CGPoint, side: CGPoint, base: CGPoint }
  struct Trigger { var center: CGPoint, length: CGFloat, thickness: CGFloat, angle: CGFloat }
  /// `dropped`: the sides whose second part is not drawn on this screen (no room for it).
  struct Fit: Equatable { var left: CGFloat = 1, right: CGFloat = 1, scaled = false, tight = false, why: [String: String] = [:], dropped: [String] = [] }
  enum Kind: String { case classic, complete, compact }

  var parts: PartsChoice
  var compact: Bool
  var kind: Kind
  var screen: PartsScreen
  var width: CGFloat { screen.width }
  var height: CGFloat { screen.height }
  var bounds: (left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat)
  var pods: [PartElement]
  var lcd = PartsBox(x: 0, y: 0, w: 0, h: 0)
  var brand = CGPoint.zero, brandSize: CGFloat = 26
  var select: CGPoint?, start: CGPoint?, menu = CGPoint.zero
  var menuRadius: CGFloat = 20, pillLength: CGFloat = 74, pillThickness: CGFloat = 26
  var grips: [Grip] = []
  var topDip: CGFloat = 0, waist: CGFloat = 0
  /// L2 and R2 are on the body (shoulders with triggers, not hidden).
  var triggers = false
  /// "inner" beside the screen, or "stacked" (also where there are none).
  var triggerStyle = "stacked"
  var shoulderRow: String
  var partTriggers: [Trigger]?
  var triggersPlaced: Bool?
  var keysBlocked: [Int] = []
  /// How far below SELECT's and START's edge their names are printed: the pad's gap (12 on the
  /// complete layout, 14 otherwise), closed in half steps where the keys' closest spot needs it,
  /// never under 9 (placeSmallKeys; the kit's l.nameGap).
  var nameGap: CGFloat = 14
  /// The design's gap from a small key's edge to its printed name's centre (the kit's centreNameGap).
  static func centreNameGap(complete: Bool) -> CGFloat { complete ? 12 : 14 }
  /// The closest a name may come to its key: where it sat before the keys had wells (MIN_NAME_GAP).
  static let minNameGap: CGFloat = 9
  var builtIn = false
  var controls: [PlacedPartControl] = []
  var fit = Fit()

  static let pillAngle: CGFloat = -22
  static let plasticClearance: CGFloat = 6
  static let bodyMargin: CGFloat = 8
  static let targetNames = ["shoulder.left": "L", "shoulder.right": "R", "trigger.left": "L2", "trigger.right": "R2", "stick.left.press": "L3", "stick.right.press": "R3"]
  static let sides = ["left", "right"]
  static let diamond = ["face.south", "face.east", "face.west", "face.north"]
  struct ButtonPart { var natural: [String?], names: [String]? = nil, colors: [Int]? = nil }
  static let buttonParts: [String: ButtonPart] = [
    "buttons-2": ButtonPart(natural: ["face.south", "face.east"]),
    "buttons-4": ButtonPart(natural: diamond),
    "buttons-6": ButtonPart(natural: ["face.south", "face.east", nil, "face.west", "face.north", nil], names: ["A", "B", "C", "X", "Y", "Z"], colors: [1, 2, 4, 0, 3, 4]),
    "buttons-9": ButtonPart(natural: diamond + [nil, nil, nil, nil, nil], names: (1...9).map(String.init), colors: Array(repeating: 4, count: 9)),
  ]
  /// The buttons of a side's part (a side has at most one buttons part), or nil.
  static func buttonsSpec(_ part: String) -> ButtonPart? { PartsChoice.sideParts(part).lazy.compactMap { buttonParts[$0] }.first }
  /// A finish lists its four button colours top, right, bottom, left.
  static let faceColor = ["face.north": 0, "face.east": 1, "face.south": 2, "face.west": 3]

  // MARK: Controls and default targets

  /// Every control the two parts add, left side first, with what it sends before anyone maps it.
  static func controls(_ parts: PartsChoice, compact: Bool = false) -> [PartControl] {
    let shoulders = compact ? "none" : parts.shoulders
    // The first stick is the left stick wherever it sits; a second one is the right stick.
    let on = ["left": PartsChoice.sideParts(parts.left), "right": PartsChoice.sideParts(parts.right)]
    var sticks = [String: String](), count = 0
    for side in sides where on[side]!.contains("stick") { sticks[side] = count == 0 ? "left" : "right"; count += 1 }
    // The first D-pad is the D-pad; a second one is the right stick when nothing else is.
    var dpads = [String: String](), crosses = 0
    for side in sides where on[side]!.contains("dpad") { dpads[side] = crosses == 0 || count > 1 ? "dpad" : "stick.right"; crosses += 1 }
    var free = diamond
    if shoulders == "none" { free += ["shoulder.left", "shoulder.right"] }
    if shoulders != "lr-triggers" { free += ["trigger.left", "trigger.right"] }
    // A stick that shares its side is the small one of a two-stick gamepad: it clicks (L3, R3).
    func clicking(_ side: String) -> Bool { on[side]!.count == 2 && on[side]!.contains("stick") }
    let clicked = Set(sides.filter(clicking).map { "stick.\(sticks[$0]!).press" })
    for id in ["stick.left.press", "stick.right.press"] where !clicked.contains(id) { free.append(id) }
    // Buttons: the right side chooses first. Natural targets, then the next free one, then nothing.
    var sends = [String: String?]()
    for side in ["right", "left"] {
      var waiting = [Int]()
      for (i, target) in (buttonsSpec(parts.part(side))?.natural ?? []).enumerated() {
        if let target, let at = free.firstIndex(of: target) { free.remove(at: at); sends[side + "\(i)"] = .some(target) } else { waiting.append(i) }
      }
      for i in waiting { sends[side + "\(i)"] = free.isEmpty ? .some(nil) : .some(free.removeFirst()) }
    }
    var out = [PartControl]()
    for side in sides {
      let part = parts.part(side), spec = buttonsSpec(part)
      if on[side]!.contains("stick") {
        let stick = sticks[side]!
        out.append(PartControl(id: "part.\(side).stick", side: side, part: part, kind: .stick, sends: "stick.\(stick)", press: clicking(side) ? "stick.\(stick).press" : nil))
      }
      if on[side]!.contains("dpad") { out.append(PartControl(id: "part.\(side).dpad", side: side, part: part, kind: .dpad, sends: dpads[side])) }
      for (i, natural) in (spec?.natural ?? []).enumerated() {
        let id = "part.\(side).\(i + 1)"
        out.append(PartControl(id: id, side: side, part: part, kind: .button, slot: i + 1, sends: sends[side + "\(i)"] ?? nil,
          name: parts.names?[id] ?? spec?.names?[i], color: parts.colors?[id] ?? spec?.colors?[i] ?? natural.flatMap { faceColor[$0] }))
      }
    }
    return out
  }
  /// The buttons with no gamepad button to send: they travel in part-keys.
  static func extras(_ parts: PartsChoice, compact: Bool = false) -> [String] {
    controls(parts, compact: compact).filter { $0.kind == .button && $0.sends == nil }.map(\.id)
  }

  // MARK: Geometry (sizes at scale 1 in design units)

  static let six = (pivot: CGFloat(300), lean: CGFloat(18), rows: CGFloat(90), chord: CGFloat(92), cap: CGFloat(38), dish: CGFloat(152))
  static let nine = (pitch: CGFloat(84), cap: CGFloat(33), half: CGFloat(128), corner: CGFloat(54), well: CGFloat(38.5))
  static let reach: [String: CGFloat] = ["dpad": 140, "stick": 140, "buttons-2": 150, "buttons-4": 150, "buttons-6": 152, "buttons-9": 150, "none": 140]
  // Two parts on a side sit where the two-stick layout has its own: the upper one's centre this far
  // from the screen's edge (its half, and 4), the lower one this much further in. Sticks, D-pads and
  // the diamond have that layout's sizes. The pair, the six and the nine are drawn at `paired` of
  // their own size, which sets each inside the circle the diamond's dish fills there (132 units).
  static let paired: [String: CGFloat] = ["buttons-2": 0.88, "buttons-6": 0.868, "buttons-9": 0.832]
  static let pairReach: [String: CGFloat] = ["stick": 88, "dpad": 84, "buttons-2": 136, "buttons-4": 136, "buttons-6": 136, "buttons-9": 136]
  static let pairInward: [String: CGFloat] = ["stick": 160, "dpad": 160, "buttons-2": 174, "buttons-4": 174, "buttons-6": 174, "buttons-9": 174]
  /// The smallest target a part has at scale 1: the scale floor keeps it at 44 points.
  static let targetSize: [String: CGFloat] = ["buttons-2": 121.58, "buttons-4": 103.04, "buttons-6": 85.12, "buttons-9": 84]
  static let pairTargetSize: [String: CGFloat] = ["buttons-2": 121.58 * 0.88, "buttons-4": 94.08, "buttons-6": 85.12 * 0.868, "buttons-9": 84 * 0.832]
  static let lcdMin: CGFloat = 150, step: CGFloat = 0.02, floorScale: CGFloat = 0.5, compactScale: CGFloat = 0.9

  /// The six's caps at scale 1 around the origin, right side: top row then bottom row, left to right.
  static let sixShape: (caps: [CGPoint], pivot: CGPoint, rows: [CGFloat]) = {
    let a = six.lean * .pi / 180, u = CGPoint(x: -sin(a), y: -cos(a)), v = CGPoint(x: cos(a), y: -sin(a))
    let pivot = CGPoint(x: six.pivot * sin(a), y: six.pivot * cos(a))
    var caps = [CGPoint](), rows = [CGFloat]()
    for radius in [six.pivot + six.rows / 2, six.pivot - six.rows / 2] {
      let step = 2 * asin(six.chord / 2 / radius)
      for d in [-step, 0, step] { caps.append(CGPoint(x: pivot.x + radius * (cos(d) * u.x + sin(d) * v.x), y: pivot.y + radius * (cos(d) * u.y + sin(d) * v.y))) }
      rows.append(radius)
    }
    // Centre the six caps on the dish.
    let centre = CGPoint(x: caps.map(\.x).reduce(0, +) / CGFloat(caps.count), y: caps.map(\.y).reduce(0, +) / CGFloat(caps.count))
    return (caps.map { CGPoint(x: $0.x - centre.x, y: $0.y - centre.y) }, CGPoint(x: pivot.x - centre.x, y: pivot.y - centre.y), rows)
  }()

  private struct Frame { var w: CGFloat, edge: CGFloat, cy: CGFloat, top: CGFloat, low: CGFloat }
  /// One part's element: full size when it has its side to itself, the two-stick size beside another.
  private static func element(_ id: String, role: String, at c: CGPoint, s: CGFloat, side: String, part: String, out: CGFloat) -> PartElement? {
    let x = c.x, y = c.y, small = role != "single"
    // The diamond's grooves end 1.25 caps past each cap's centre: a little beyond the small dish.
    func diamond(_ dish: CGFloat, _ spread: CGFloat, _ cap: CGFloat) -> PartElement {
      var e = PartElement(side: side, part: part, type: .buttons, role: role, shape: .diamond, center: c, radius: dish * s)
      e.outer = max(dish, spread + cap * 1.25) * s; e.dish = dish * s; e.cap = cap * s; e.spread = spread * s
      e.caps = [(0, 1), (1, 0), (-1, 0), (0, -1)].enumerated().map { i, d in (i + 1, CGPoint(x: x + CGFloat(d.0) * spread * s, y: y + CGFloat(d.1) * spread * s)) }
      return e
    }
    func stick(_ well: CGFloat, _ cap: CGFloat) -> PartElement {
      var e = PartElement(side: side, part: part, type: .stick, role: role, center: c, radius: well * s); e.well = well * s; e.cap = cap * s; return e
    }
    func cross(_ recess: CGFloat, _ arm: CGFloat) -> PartElement {
      var e = PartElement(side: side, part: part, type: .dpad, role: role, center: c, radius: recess * s); e.recess = recess * s; e.arm = arm * s; return e
    }
    switch id {
    case "dpad": return small ? cross(80, 62) : cross(140, 112)
    case "stick": return small ? stick(84, 52) : stick(122, 74)
    case "buttons-4": return small ? diamond(132, 84, 42) : diamond(150, 92, 46)
    case "buttons-2":
      let k = small ? paired[id]! * s : s
      var e = PartElement(side: side, part: part, type: .buttons, role: role, shape: .two, center: c, radius: 150 * k)
      e.dish = 150 * k; e.cap = 54.28 * k
      e.caps = [(1, CGPoint(x: x - out * 62 * k, y: y + 40 * k)), (2, CGPoint(x: x + out * 62 * k, y: y - 40 * k))]
      return e
    case "buttons-6":
      let k = small ? paired[id]! * s : s
      // Mirrored on the left so the rows follow that thumb; names stay in reading order.
      let place = { (p: CGPoint) in CGPoint(x: x + out * p.x * k, y: y + p.y * k) }
      let order = out > 0 ? [0, 1, 2, 3, 4, 5] : [2, 1, 0, 5, 4, 3]
      var e = PartElement(side: side, part: part, type: .buttons, role: role, shape: .six, center: c, radius: six.dish * k)
      e.dish = six.dish * k; e.cap = six.cap * k
      e.caps = order.enumerated().map { i, from in (i + 1, place(sixShape.caps[from])) }
      let pivot = place(sixShape.pivot), angle = { (p: CGPoint) in atan2(p.y - pivot.y, p.x - pivot.x) }
      e.rows = sixShape.rows.enumerated().map { r, radius in
        PartElement.Row(pivot: pivot, radius: radius * k, from: angle(e.caps[r * 3].center), to: angle(e.caps[r * 3 + 2].center), half: (six.cap + 5) * k)
      }
      return e
    case "buttons-9":
      let k = small ? paired[id]! * s : s
      let half = nine.half * k, corner = nine.corner * k
      var e = PartElement(side: side, part: part, type: .buttons, role: role, shape: .nine, center: c, radius: (half - corner) * 2.squareRoot() + corner)
      e.plate = (half, corner); e.cap = nine.cap * k; e.pitch = nine.pitch * k; e.well = nine.well * k
      let pitch: CGFloat = nine.pitch * k
      e.caps = (0..<9).map { (i: Int) -> (slot: Int, center: CGPoint) in
        let column = CGFloat(i % 3 - 1), row = CGFloat(i / 3 - 1)
        return (i + 1, CGPoint(x: x + column * pitch, y: y + row * pitch))
      }
      return e
    default: return nil
    }
  }
  /// A side's elements: one part at the side's middle, or two set diagonally (upper and out, lower
  /// and in). `alone`: only the first part is drawn (no room for the second on this screen).
  private static func elements(_ parts: PartsChoice, side: String, s: CGFloat, f: Frame, alone: Bool = false) -> [PartElement] {
    var stack = PartsChoice.sideParts(parts.part(side))
    if stack.isEmpty { return [] }
    if alone { stack = [stack[0]] }
    let out: CGFloat = side == "right" ? 1 : -1, edgeX = side == "right" ? f.w - f.edge : f.edge, part = parts.part(side)
    if stack.count == 1 {
      return [element(stack[0], role: "single", at: CGPoint(x: edgeX - out * reach[stack[0]]! * s, y: f.cy), s: s, side: side, part: part, out: out)].compactMap { $0 }
    }
    let x = edgeX - out * pairReach[stack[0]]! * s, inward = max(pairInward[stack[0]]!, pairInward[stack[1]]!)
    return [element(stack[0], role: "upper", at: CGPoint(x: x, y: f.top), s: s, side: side, part: part, out: out),
      element(stack[1], role: "lower", at: CGPoint(x: x - out * inward * s, y: f.low), s: s, side: side, part: part, out: out)].compactMap { $0 }
  }

  // MARK: Gaps (the kit's exact shape tests)

  /// How far a part reaches toward the middle from its element's centre.
  static func inwardHalf(_ e: PartElement) -> CGFloat { e.plate?.half ?? e.radius }
  /// Points on an element's outline, pushed out by `margin`.
  static func outline(_ e: PartElement, margin: CGFloat = 0, steps: Int = 48) -> [CGPoint] {
    let radius = (e.outer ?? e.radius) + margin
    guard let plate = e.plate else {
      return (0..<steps).map { i in let a = CGFloat(i) * .pi * 2 / CGFloat(steps); return CGPoint(x: e.center.x + cos(a) * radius, y: e.center.y + sin(a) * radius) }
    }
    let inner = plate.half - plate.corner
    var points = [CGPoint]()
    for q in 0..<4 {
      let sx: CGFloat = q == 0 || q == 3 ? 1 : -1, sy: CGFloat = q < 2 ? 1 : -1
      for i in 0...8 { let a = CGFloat(q) * .pi / 2 + CGFloat(i) * .pi / 16; points.append(CGPoint(x: e.center.x + sx * inner + cos(a) * (plate.corner + margin), y: e.center.y + sy * inner + sin(a) * (plate.corner + margin))) }
    }
    // Straight edges between the corners.
    for t in [-0.5, 0, 0.5] as [CGFloat] {
      points += [CGPoint(x: e.center.x + t * inner * 2, y: e.center.y + plate.half + margin), CGPoint(x: e.center.x + t * inner * 2, y: e.center.y - plate.half - margin),
        CGPoint(x: e.center.x + plate.half + margin, y: e.center.y + t * inner * 2), CGPoint(x: e.center.x - plate.half - margin, y: e.center.y + t * inner * 2)]
    }
    return points
  }
  static func inside(_ points: [CGPoint], _ p: CGPoint) -> Bool {
    var yes = false, j = points.count - 1
    for i in points.indices {
      let a = points[i], b = points[j]
      if (a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { yes.toggle() }
      j = i
    }
    return yes
  }
  /// How far a point is outside an element's outline (negative inside).
  static func away(_ e: PartElement, _ p: CGPoint) -> CGFloat {
    let dx = abs(p.x - e.center.x), dy = abs(p.y - e.center.y)
    guard let plate = e.plate else { return hypot(dx, dy) - e.radius }
    let inner = plate.half - plate.corner, qx = dx - inner, qy = dy - inner
    return hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - plate.corner
  }
  /// The gap between an element and an upright box (negative when they overlap, by the depth).
  static func boxGap(_ e: PartElement, _ b: PartsBox) -> CGFloat {
    let inner = e.plate.map { $0.half - $0.corner } ?? 0, round = e.plate?.corner ?? e.radius
    let dx = max(b.x - e.center.x - inner, e.center.x - inner - b.x - b.w), dy = max(b.y - e.center.y - inner, e.center.y - inner - b.y - b.h)
    return (dx < 0 && dy < 0 ? max(dx, dy) : hypot(max(dx, 0), max(dy, 0))) - round
  }
  /// The corners of a box centred on c with half sizes hw and hh, turned by `angle` degrees.
  static func boxPolygon(_ c: CGPoint, _ hw: CGFloat, _ hh: CGFloat, _ angle: CGFloat = 0) -> [CGPoint] {
    let a = angle * .pi / 180, cs = cos(a), sn = sin(a)
    return [(-hw, -hh), (hw, -hh), (hw, hh), (-hw, hh)].map { u, v in CGPoint(x: c.x + u * cs - v * sn, y: c.y + u * sn + v * cs) }
  }
  static func plateCore(_ e: PartElement) -> [CGPoint] { let i = e.plate!.half - e.plate!.corner; return boxPolygon(e.center, i, i) }
  static func segmentDistance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
    let dx = b.x - a.x, dy = b.y - a.y, length = dx * dx + dy * dy
    let f = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / (length == 0 ? 1 : length)))
    return hypot(p.x - a.x - f * dx, p.y - a.y - f * dy)
  }
  /// The exact gap between two convex polygons (a segment counts as one); negative, how deep they
  /// overlap (separating axes).
  static func polygonGap(_ a: [CGPoint], _ b: [CGPoint]) -> CGFloat {
    var least = CGFloat.infinity, apart = false
    for poly in [a, b] { for i in poly.indices {
      let p = poly[i], q = poly[(i + 1) % poly.count], length = hypot(q.x - p.x, q.y - p.y)
      if length == 0 { continue }
      let n = CGPoint(x: (q.y - p.y) / length, y: (p.x - q.x) / length)
      func span(_ pts: [CGPoint]) -> (CGFloat, CGFloat) { let d = pts.map { $0.x * n.x + $0.y * n.y }; return (d.min()!, d.max()!) }
      let (a0, a1) = span(a), (b0, b1) = span(b), depth = min(a1, b1) - max(a0, b0)
      if depth < 0 { apart = true }
      least = min(least, depth)
    } }
    if !apart { return -least }
    var gap = CGFloat.infinity
    for (from, to) in [(a, b), (b, a)] { for p in from { for i in to.indices { gap = min(gap, segmentDistance(p, to[i], to[(i + 1) % to.count])) } } }
    return gap
  }
  /// The gap between an element and a leaning pill (a segment with round ends).
  static func pillGap(_ e: PartElement, _ c: CGPoint, _ length: CGFloat, _ thickness: CGFloat, _ angle: CGFloat) -> CGFloat {
    let a = angle * .pi / 180, r = max(0, (length - thickness) / 2)
    let ends = [CGPoint(x: c.x - cos(a) * r, y: c.y - sin(a) * r), CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)]
    guard let plate = e.plate else { return segmentDistance(e.center, ends[0], ends[1]) - e.radius - thickness / 2 }
    return polygonGap(plateCore(e), ends) - plate.corner - thickness / 2
  }
  static func circleGap(_ e: PartElement, _ c: CGPoint, _ r: CGFloat) -> CGFloat { away(e, c) - r }
  /// The gap between an element and a leaning box (a trigger's touch target).
  static func leaningBoxGap(_ e: PartElement, _ c: CGPoint, _ width: CGFloat, _ height: CGFloat, _ angle: CGFloat) -> CGFloat {
    guard let plate = e.plate else {
      let a = angle * .pi / 180, cs = cos(a), sn = sin(a)
      let dx = e.center.x - c.x, dy = e.center.y - c.y, u = dx * cs + dy * sn, v = -dx * sn + dy * cs
      return hypot(max(abs(u) - width / 2, 0), max(abs(v) - height / 2, 0)) - e.radius
    }
    return polygonGap(plateCore(e), boxPolygon(c, width / 2, height / 2, angle)) - plate.corner
  }
  static func elementGap(_ a: PartElement, _ b: PartElement) -> CGFloat {
    guard let pa = a.plate, let pb = b.plate else { return a.plate != nil ? away(a, b.center) - b.radius : away(b, a.center) - a.radius }
    let inner = pa.half - pa.corner + pb.half - pb.corner
    return hypot(max(abs(a.center.x - b.center.x) - inner, 0), max(abs(a.center.y - b.center.y) - inner, 0)) - pa.corner - pb.corner
  }

  // MARK: The shell and the middle (the kit's gamepad-layout.mjs)

  /// The centre of a key's printed name: straight below it along its lean.
  func labelCenter(_ c: CGPoint, gap: CGFloat) -> CGPoint {
    let a = Self.pillAngle * .pi / 180, d = pillThickness / 2 + gap
    return CGPoint(x: c.x - sin(a) * d, y: c.y + cos(a) * d)
  }
  /// How far a small key's printed name (about 32 x 7.5 units along its lean) stays from an element,
  /// the name printed `nameGap` below its key (the kit's keyNameGap).
  func nameGap(_ key: CGPoint, _ e: PartElement) -> CGFloat {
    let a = Self.pillAngle * .pi / 180, at = labelCenter(key, gap: nameGap)
    var gap = CGFloat.infinity
    for i in stride(from: CGFloat(-16), through: 16, by: 0.5) { for j in [CGFloat(-3.75), 3.75] {
      gap = min(gap, Self.away(e, CGPoint(x: at.x + i * cos(a) - j * sin(a), y: at.y + i * sin(a) + j * cos(a))))
    } }
    return gap
  }
  /// The shell's top edge from a grip's peak (u = 0) to the dip in the middle (u = 1).
  func bridgePoint(left: Bool, u: CGFloat) -> CGPoint {
    let peak = grips[left ? 0 : 1].peak, mid = width / 2, s = mid - peak.x, v = 1 - u
    let p = [peak, CGPoint(x: peak.x + s * 0.35, y: peak.y), CGPoint(x: mid - s * 0.25, y: topDip), CGPoint(x: mid, y: topDip)]
    let a = v * v * v, b = 3 * v * v * u, c = 3 * v * u * u, d = u * u * u
    return CGPoint(x: a * p[0].x + b * p[1].x + c * p[2].x + d * p[3].x, y: a * p[0].y + b * p[1].y + c * p[2].y + d * p[3].y)
  }
  func bridgeY(left: Bool, x: CGFloat) -> CGFloat {
    var lo: CGFloat = 0, hi: CGFloat = 1
    let toward: CGFloat = (width / 2 - grips[left ? 0 : 1].peak.x) < 0 ? -1 : (width / 2 - grips[left ? 0 : 1].peak.x) > 0 ? 1 : 0
    for _ in 0..<40 { let m = (lo + hi) / 2; if (bridgePoint(left: left, u: m).x - x) * toward < 0 { lo = m } else { hi = m } }
    return bridgePoint(left: left, u: (lo + hi) / 2).y
  }
  struct Flap { var T: CGFloat, end: CGPoint, te: CGFloat, cap: CGFloat, innerX: CGFloat, labelDx: CGFloat, top: CGFloat }
  func shoulderFlap(left: Bool, trigger: Bool) -> Flap {
    let g = grips[left ? 0 : 1], py = g.peak.y, stacked = triggers && triggerStyle == "stacked"
    let T = trigger ? py - 10 : stacked ? py - 30 : min(42, py - 18)
    let end = bridgePoint(left: left, u: trigger ? 0.44 : 0.5), te = T * (trigger ? 0.6 : 0.7), sign: CGFloat = left ? 1 : -1, cap = te * 0.9
    return Flap(T: T, end: end, te: te, cap: cap, innerX: end.x + sign * cap, labelDx: abs(end.x - g.peak.x) * (trigger ? 0.06 : 0.22), top: py - T)
  }
  func flapDepth(_ f: Flap) -> CGFloat { min(15, f.T * 0.36) }
  func innerTrigger(left: Bool) -> Trigger {
    partTriggers?[left ? 0 : 1] ?? Trigger(center: .zero, length: 90, thickness: 36, angle: left ? 8 : -8)
  }
  func shoulderLabel(left: Bool, trigger: Bool = false) -> CGPoint {
    if trigger && triggerStyle == "inner" { return innerTrigger(left: left).center }
    let f = shoulderFlap(left: left, trigger: trigger), g = grips[left ? 0 : 1], sign: CGFloat = left ? 1 : -1
    let x = g.peak.x + sign * f.labelDx, along = f.labelDx / max(1, abs(f.end.x - g.peak.x))
    let thick = f.T + (f.te - f.T) * along, edge = bridgeY(left: left, x: x)
    return CGPoint(x: x, y: trigger ? edge - thick + flapDepth(f) / 2 : edge - (thick - flapDepth(f)) / 2)
  }
  /// Generous shoulder hit strips at the screen edges, clear of every part's well.
  func shoulderHit(left: Bool, trigger: Bool = false) -> PartsBox {
    let edge = shoulderFlap(left: left, trigger: false).innerX
    let x = left ? -20 : edge, w = left ? edge + 20 : width - edge + 20
    var bottom = grips[left ? 0 : 1].peak.y + 36
    for e in pods {
      let p = e.center, r = e.radius, dx = max(x - p.x, p.x - (x + w), 0)
      if dx < r { bottom = min(bottom, p.y - (r * r - dx * dx).squareRoot() - 2) }
    }
    if triggers && triggerStyle == "inner" {
      let t = innerTrigger(left: left), a = abs(t.angle) * .pi / 180, h = max(t.thickness + 14, 44 / (screen.scale > 0 ? screen.scale : 1))
      bottom = min(bottom, t.center.y - (sin(a) * (t.length + 14) + cos(a) * h) / 2 - 2)
    }
    if triggers && triggerStyle == "stacked" { return trigger ? PartsBox(x: x, y: -20, w: w, h: 52) : PartsBox(x: x, y: 32, w: w, h: bottom - 32) }
    return PartsBox(x: x, y: -20, w: w, h: bottom + 20)
  }
  /// The body's outline as points: each curve sampled at 64 points, arcs every 2 degrees, as the
  /// kit's bodyPolygon samples them.
  func bodyPolygon() -> [CGPoint] {
    var pts = [CGPoint](), at = CGPoint.zero
    func move(_ p: CGPoint) { at = p; pts.append(p) }
    func line(_ p: CGPoint) { at = p; pts.append(p) }
    func curve(_ a: CGPoint, _ b: CGPoint, _ p: CGPoint) {
      let s = at
      for i in 1...64 {
        let t = CGFloat(i) / 64, u = 1 - t
        at = CGPoint(x: u * u * u * s.x + 3 * u * u * t * a.x + 3 * u * t * t * b.x + t * t * t * p.x, y: u * u * u * s.y + 3 * u * u * t * a.y + 3 * u * t * t * b.y + t * t * t * p.y)
        pts.append(at)
      }
    }
    func arc(_ c: CGPoint, _ r: CGFloat, _ a: CGFloat, _ b0: CGFloat) {
      var b = b0; if b < a { b += .pi * 2 }
      let n = max(1, Int(((b - a) / (.pi / 90)).rounded(.up)))
      for i in 1...n { let t = a + (b - a) * CGFloat(i) / CGFloat(n); at = CGPoint(x: c.x + r * cos(t), y: c.y + r * sin(t)); pts.append(at) }
    }
    let b = bounds
    if compact {
      let x = b.left, y = b.top, w = b.right - b.left, h = b.bottom - b.top, r = min(84, w / 2, h / 2)
      move(CGPoint(x: x + r, y: y)); line(CGPoint(x: x + w - r, y: y))
      arc(CGPoint(x: x + w - r, y: y + r), r, -.pi / 2, 0); line(CGPoint(x: x + w, y: y + h - r))
      arc(CGPoint(x: x + w - r, y: y + h - r), r, 0, .pi / 2); line(CGPoint(x: x + r, y: y + h))
      arc(CGPoint(x: x + r, y: y + h - r), r, .pi / 2, .pi); line(CGPoint(x: x, y: y + r))
      arc(CGPoint(x: x + r, y: y + r), r, .pi, .pi * 1.5)
      return pts
    }
    let left = grips[0], right = grips[1], k: CGFloat = 0.5522847498307936, mid = width / 2
    move(left.peak)
    var span = mid - left.peak.x
    curve(CGPoint(x: left.peak.x + span * 0.35, y: left.peak.y), CGPoint(x: mid - span * 0.25, y: topDip), CGPoint(x: mid, y: topDip))
    span = mid - right.peak.x
    curve(CGPoint(x: mid - span * 0.25, y: topDip), CGPoint(x: right.peak.x + span * 0.35, y: right.peak.y), right.peak)
    let (x, y, sx, sy, bx, by) = (right.peak.x, right.peak.y, right.side.x, right.side.y, right.base.x, right.base.y)
    curve(CGPoint(x: x + (sx - x) * k, y: y), CGPoint(x: sx, y: sy - (sy - y) * k), right.side)
    curve(CGPoint(x: sx, y: sy + (by - sy) * k), CGPoint(x: bx + (sx - bx) * k, y: by), right.base)
    let rs = right.base.x - mid, ls = mid - left.base.x
    curve(CGPoint(x: right.base.x - min(90, rs * 0.6), y: b.bottom), CGPoint(x: mid + rs * 0.32, y: waist), CGPoint(x: mid, y: waist))
    curve(CGPoint(x: mid - ls * 0.32, y: waist), CGPoint(x: left.base.x + min(90, ls * 0.6), y: b.bottom), left.base)
    let (lx, ly, lsx, lsy, lbx, lby) = (left.peak.x, left.peak.y, left.side.x, left.side.y, left.base.x, left.base.y)
    curve(CGPoint(x: lbx + (lsx - lbx) * k, y: lby), CGPoint(x: lsx, y: lsy + (lby - lsy) * k), left.side)
    curve(CGPoint(x: lsx, y: lsy - (lsy - ly) * k), CGPoint(x: lx + (lsx - lx) * k, y: ly), left.peak)
    return pts
  }
  /// The middle's own targets (MENU, SELECT, START, L2 and R2 beside the screen) and the shoulder
  /// row, as the built-in layouts make them.
  func centreTargets() -> [PartsTarget] {
    var out = [PartsTarget]()
    let unit = 22 / (screen.scale > 0 ? screen.scale : 1)
    let half = max(menuRadius * 1.5, unit), menuHalf = kind == .compact ? half : menuRadius
    let a = menu.x - menuHalf, b = menu.x + menuHalf
    func box(_ id: String, _ c: CGPoint, _ left: CGFloat, _ right: CGFloat, _ h: CGFloat, _ kind: String = "button") -> PartsTarget {
      let top = max(0, c.y - h / 2), bottom = min(height, c.y + h / 2)
      return PartsTarget(id: id, kind: kind, center: c, shape: .rect(PartsBox(x: left, y: top, w: right - left, h: bottom - top)))
    }
    out.append(box("options", menu, menu.x - menuHalf, menu.x + menuHalf, half * 2, "menu"))
    let ph = max(pillThickness + 22, half * 2), pw = max(pillLength + 16, half * 2)
    for (id, c, left) in [("menu.select", select, true), ("menu.start", start, false)] {
      guard let c else { continue }
      let x0 = c.x - pw / 2, x1 = c.x + pw / 2
      out.append(box(id, c, left ? x0 : max(b, x0), left ? min(a, x1) : x1, ph))
    }
    if kind == .complete && triggerStyle != "stacked" {
      for left in [true, false] {
        let t = innerTrigger(left: left)
        out.append(PartsTarget(id: "trigger.\(left ? "left" : "right")", kind: "button", center: t.center,
          shape: .box(width: t.length + 14, height: max(t.thickness + 14, 44 / (screen.scale > 0 ? screen.scale : 1)), angle: t.angle)))
      }
    }
    if kind != .compact {
      for left in [true, false] {
        if triggers && triggerStyle == "stacked" {
          let r = shoulderHit(left: left, trigger: true), from = max(0, r.x), to = min(width, r.x + r.w), top = max(0, r.y)
          out.append(PartsTarget(id: "trigger.\(left ? "left" : "right")", kind: "shoulder", center: CGPoint(x: (from + to) / 2, y: (top + r.y + r.h) / 2), shape: .rect(r)))
        }
        out.append(PartsTarget(id: "shoulder.\(left ? "left" : "right")", kind: "shoulder", center: shoulderLabel(left: left), shape: .rect(shoulderHit(left: left))))
      }
    }
    return out
  }

  // MARK: Building

  private static func placeSmallKeys(_ l: inout PartsGeometry, cx: CGFloat, bottom: CGFloat) {
    var circles = [(CGPoint, CGFloat, Int)]()
    for (i, e) in l.pods.enumerated() {
      if e.type == .buttons { for c in e.caps { circles.append((c.center, e.cap, i)) } } else { circles.append((e.center, e.type == .dpad ? e.arm : e.radius, i)) }
    }
    func blocked(_ key: CGPoint) -> Bool {
      let x = key.x - 21, y = key.y + 43, w: CGFloat = 42, h: CGFloat = 12
      if circles.contains(where: { c, r, _ in hypot(max(x - c.x, c.x - x - w, 0), max(y - c.y, c.y - y - h, 0)) < r }) { return true }
      return l.pods.contains { l.nameGap(key, $0) < 4 }
    }
    l.nameGap = centreNameGap(complete: l.kind == .complete)
    var best: (dx: CGFloat, dy: CGFloat, score: CGFloat)?
    for dy in stride(from: 35, through: 28, by: -1) { for dx in stride(from: 66, through: 59, by: -1) {
      let dx = CGFloat(dx), dy = CGFloat(dy)
      if blocked(CGPoint(x: cx - dx, y: bottom + dy)) || blocked(CGPoint(x: cx + dx, y: bottom + dy)) { continue }
      let score = (dy - 28) / 7 + (dx - 59) / 7
      if best == nil || score > best!.score { best = (dx, dy, score) }
    } }
    let dx = best?.dx ?? 59, dy = best?.dy ?? 28
    l.select = CGPoint(x: cx - dx, y: bottom + dy); l.start = CGPoint(x: cx + dx, y: bottom + dy); l.menu = CGPoint(x: cx, y: bottom + dy + 1)
    // At the closest spot the names' gap closes only as far as keeps them clear of the parts, as on
    // the Two sticks layout (placeCenterKeys).
    while l.nameGap > minNameGap && l.pods.contains(where: { l.nameGap(l.select!, $0) < 4 || l.nameGap(l.start!, $0) < 4 }) { l.nameGap -= 0.5 }
    // No clear spot: the closest one stands, unless a key's printed name would lie on an element.
    l.keysBlocked = best != nil ? [] : l.pods.indices.filter { l.nameGap(l.select!, l.pods[$0]) < 0 || l.nameGap(l.start!, l.pods[$0]) < 0 }
  }
  /// L2 and R2 at the short screen's upper corners, raised until their wells clear the parts.
  private static func placeTriggers(_ l: inout PartsGeometry) -> Bool {
    let length: CGFloat = 90, thickness: CGFloat = 36, dx = l.lcd.w / 2 + 52, cx = l.width / 2
    let pods = l.pods
    func gap(_ y: CGFloat, _ grow: CGFloat) -> CGFloat {
      pods.map { e in pillGap(e, CGPoint(x: cx + (e.side == "right" ? dx : -dx), y: y), length + grow, thickness + grow, e.side != "right" ? 8 : -8) }.min() ?? .infinity
    }
    var y = l.lcd.y - 2
    var k = 0; while k < 20 && gap(y, 0) < 0 { y -= 1; k += 1 }
    k = 0; while k < 20 && gap(y, 12) < 2 { y -= 1; k += 1 }
    l.partTriggers = [true, false].map { left in Trigger(center: CGPoint(x: cx + (left ? -dx : dx), y: y), length: length, thickness: thickness, angle: left ? 8 : -8) }
    return gap(y, 12) >= 2
  }
  private static func build(_ parts: PartsChoice, screen: PartsScreen, triggerStyle: String, compact: Bool, start: Bool, scale: [String: CGFloat], alone: [String: Bool] = [:]) -> PartsGeometry {
    let w = screen.width, h = screen.height, edge = screen.side + 10, floor = h - screen.bottom, cx = w / 2
    // Trigger position "off" (hidden): L2 and R2 are not on the body.
    let triggers = !compact && parts.shoulders == "lr-triggers" && triggerStyle != "off", stacked = triggerStyle == "stacked"
    let cy = compact ? (bodyMargin + floor) / 2 : min(floor - 152, max(250, h * 0.56))
    let top = compact ? cy - 72 : max(202, h * 0.45), low = compact ? cy + 72 : min(floor - 90, top + 160)
    let f = Frame(w: w, edge: edge, cy: cy, top: top, low: low)
    // `alone`: the sides whose second part is left out here (no room on this screen).
    var pods = sides.flatMap { elements(parts, side: $0, s: scale[$0]!, f: f, alone: alone[$0] == true) }
    let short = !compact && (pods.contains { $0.role == "lower" } || triggers && !stacked)
    var b = screen.bounds
    var l = PartsGeometry(parts: parts, compact: compact, kind: compact ? .compact : short ? .complete : .classic, screen: screen, bounds: b, pods: pods,
      triggers: triggers, triggerStyle: triggers && !stacked ? "inner" : "stacked", shoulderRow: compact ? "none" : parts.shoulders)
    func sideEdge(_ side: String) -> CGFloat {
      guard let first = pods.first(where: { $0.side == side }) else { return side == "left" ? edge : w - edge }
      return first.center.x + (side == "left" ? 1 : -1) * inwardHalf(first)
    }
    if compact {
      l.lcd = PartsBox(x: cx - 92, y: cy - 116, w: 184, h: 88); l.brand = CGPoint(x: cx, y: cy - 146); l.brandSize = 23; l.select = nil
      l.start = start ? CGPoint(x: cx + 55, y: cy + 114) : nil; l.menu = CGPoint(x: cx - (start ? 44 : 0), y: cy + 110)
      l.menuRadius = 23; l.pillLength = 68; l.pillThickness = 26
      b.top = cy - 204; b.bottom = cy + 204; l.bounds = b
    } else if short {
      l.lcd = PartsBox(x: cx - 80, y: top - 93, w: 160, h: 93); l.brand = CGPoint(x: cx, y: l.lcd.y - 22); l.brandSize = 21
      l.menuRadius = 18; l.pillLength = 64; l.pillThickness = 25
      placeSmallKeys(&l, cx: cx, bottom: l.lcd.y + l.lcd.h)
    } else {
      // The screen takes the room between the two parts, as on the D-pad layout.
      let left = sideEdge("left"), right = sideEdge("right")
      let lw = min(236, right - left - 28, 2 * (cx - left - 4), 2 * (right - 4 - cx)), lh = min(160, lw * 0.68)
      let lcd = PartsBox(x: cx - lw / 2, y: max(98, h * 0.43 - lh / 2), w: lw, h: lh)
      if lcd.w < 180 {
        // A narrow screen: both parts move 4 units outward, as the D-pad layout does.
        pods = pods.map { $0.moved($0.side == "left" ? -4 : 4) }; l.pods = pods
      }
      let shift = lcd.w < 200 ? min(15, (200 - lcd.w) * 0.5) : 0, bottom = lcd.y + lcd.h
      l.lcd = lcd; l.brand = CGPoint(x: cx, y: lcd.y - 26); l.brandSize = 26
      l.select = CGPoint(x: cx - 70 + shift, y: bottom + 44); l.start = CGPoint(x: cx + 70 - shift, y: bottom + 44); l.menu = CGPoint(x: cx, y: bottom + 38)
      l.menuRadius = 20; l.pillLength = 74; l.pillThickness = 26
    }
    if !compact {
      // The shell: each grip's peak over its part's upper element, its base under the lower one.
      let peakY: CGFloat = short ? 58 : 64
      l.grips = sides.map { side in
        let mine = pods.filter { $0.side == side }, out: CGFloat = side == "right" ? 1 : -1
        let upper = mine.first { $0.role != "lower" }?.center ?? CGPoint(x: side == "right" ? w - edge - reach["none"]! : edge + reach["none"]!, y: cy)
        let lower = mine.first { $0.role == "lower" }?.center ?? upper
        // The Two sticks layout sets the grip's peak 42 units inside its upper stick; an upper
        // D-pad is as small and as far out, and gets the same.
        let small = mine.contains { $0.role == "upper" && $0.type != .buttons }
        let peak = small ? upper.x - out * 42 : upper.x
        return Grip(peak: CGPoint(x: peak, y: peakY), side: CGPoint(x: side == "left" ? b.left : b.right, y: upper.y), base: CGPoint(x: lower.x, y: b.bottom))
      }
      // The developer kit's gentleCurves (TOP_DIP, MOST_DIP, WAIST_RISE, MOST_RISE): the same shallow
      // dip between the peaks and arch between the bases as every built-in layout.
      l.topDip = max(l.grips[0].peak.y, l.grips[1].peak.y) + min(4.5, abs(l.grips[1].peak.x - l.grips[0].peak.x) * 0.007)
      l.waist = b.bottom - min(15, abs(l.grips[1].base.x - l.grips[0].base.x) * 0.024)
      // Under the short screen: lower only the waist, a unit at a time, until the lower wells have
      // their plastic; nothing else moves. A lower waist only adds shell, so halving finds it.
      let lowerWells = pods.filter { $0.role == "lower" }
      let from = l.waist, most = max(0, (b.bottom - 8 - from).rounded(.up))
      func clear(_ k: CGFloat) -> Bool { l.waist = from + k; return offShell(l, lowerWells, margin: plasticClearance + 0.1).isEmpty }
      if short && !lowerWells.isEmpty && !clear(0) {
        var lo: CGFloat = 0, hi = most
        if clear(most) { while hi - lo > 1 { let mid = ((lo + hi) / 2).rounded(.down); if clear(mid) { hi = mid } else { lo = mid } } }
        l.waist = from + hi
      }
      if l.triggers && l.triggerStyle == "inner" { l.triggersPlaced = placeTriggers(&l) }
    }
    return l
  }
  /// The elements that do not have 6 units of the shell's plastic all round.
  private static func offShell(_ l: PartsGeometry, _ elements: [PartElement], margin: CGFloat = plasticClearance - 0.08) -> [PartElement] {
    let shell = l.bodyPolygon()
    return elements.filter { e in outline(e, margin: margin).contains { !inside(shell, $0) } }
  }
  /// The sides whose part does not fit this layout yet, each with what is in its way.
  private static func crowded(_ l: PartsGeometry) -> [String: String] {
    var sides = [String: String]()
    func flag(_ side: String, _ why: String) { sides[side] = why }
    let shell = l.bodyPolygon()
    for e in l.pods where outline(e, margin: plasticClearance - 0.08).contains(where: { !inside(shell, $0) }) { flag(e.side, "shell") }
    for e in l.pods {
      if boxGap(e, l.lcd) < 4 - 1e-6 { flag(e.side, "screen") }
      if boxGap(e, PartsBox(x: l.brand.x - l.brandSize * 3.3, y: l.brand.y - l.brandSize * 0.6, w: l.brandSize * 6.6, h: l.brandSize * 1.2)) < 4 { flag(e.side, "name plate") }
      for key in [l.select, l.start].compactMap({ $0 }) where pillGap(e, key, l.pillLength, l.pillThickness, pillAngle) < -1e-6 { flag(e.side, "small keys") }
      if circleGap(e, l.menu, l.menuRadius) < -1e-6 { flag(e.side, "small keys") }
    }
    if l.kind == .classic && l.lcd.w < lcdMin { for side in Self.sides { flag(side, "screen") } }
    if l.triggersPlaced == false { for e in l.pods { flag(e.side, "triggers") } }
    // The touch targets of the small keys and of triggers beside the screen stay off every part's own targets too.
    let controls = placedControls(l)
    for t in l.middleTargets(controls) { for c in controls where targetGap(t, c) < -1e-6 { flag(c.control.side, t.id.hasPrefix("trigger.") ? "triggers" : "small keys") } }
    for i in l.keysBlocked { flag(l.pods[i].side, "small keys") }
    // The two parts of a side: no target of one reaches into a target of the other. (A D-pad's
    // target is larger than its recess on a small screen: its arrows are 44 points each.)
    for a in controls { for b in controls where a.control.side == b.control.side && a.element != b.element && a.id < b.id
      && hypot(a.center.x - b.center.x, a.center.y - b.center.y) - (a.radius ?? 0) - (b.radius ?? 0) < -1e-6 { flag(a.control.side, "own parts") } }
    let left = l.pods.filter { $0.side == "left" }, right = l.pods.filter { $0.side == "right" }
    for a in left { for b in right where elementGap(a, b) < 8 { flag(a.side, "other side"); flag(b.side, "other side") } }
    for e in l.pods where e.center.x - inwardHalf(e) < l.screen.side || e.center.x + inwardHalf(e) > l.width - l.screen.side { flag(e.side, "edge") }
    return sides
  }
  /// How small a side may be drawn on this screen before one of its targets would drop under 44 points.
  /// `alone`: as its first part only.
  static func scaleFloor(_ part: String, screen: PartsScreen, alone: Bool = false) -> CGFloat {
    var stack = PartsChoice.sideParts(part)
    if alone, stack.count > 1 { stack = [stack[0]] }
    guard let buttons = stack.first(where: { buttonParts[$0] != nil }), let size = (stack.count == 2 ? pairTargetSize : targetSize)[buttons] else { return 0.6 }
    return min(1, max(floorScale, 44 / ((screen.scale > 0 ? screen.scale : 1) * size)))
  }

  /// The layout of a combination: built-in combinations without names or colours are the caller's
  /// own built-in layout (nil here); with names or colours they keep `builtIn`'s numbers.
  static func layout(_ choice: PartsChoice, screen: PartsScreen, triggerStyle: String = "inner", compact: Bool = false, start: Bool = false,
    builtIn: BuiltInNumbers? = nil, engine: Bool = false) -> PartsGeometry? {
    let parts = choice
    if !compact && !engine, parts.namedLayout != nil {
      guard parts.names != nil || parts.colors != nil, let builtIn else { return nil }
      return fromBuiltIn(builtIn, parts: parts, screen: screen)
    }
    let begin: CGFloat = compact ? compactScale : 1
    func fitted(_ alone: [String: Bool]) -> (l: PartsGeometry, scale: [String: CGFloat], why: [String: String], stuck: [String]?) {
      var floors = [String: CGFloat](), scale = ["left": begin, "right": begin], why = [String: String](), stuck: [String]? = nil
      for side in sides { floors[side] = min(begin, scaleFloor(parts.part(side), screen: screen, alone: alone[side] == true)) }
      var l = build(parts, screen: screen, triggerStyle: triggerStyle, compact: compact, start: start, scale: scale, alone: alone)
      for _ in 0..<80 {
        let found = crowded(l), crowdedSides = sides.filter { found[$0] != nil && parts.part($0) != "none" }
        if crowdedSides.isEmpty { break }
        for side in crowdedSides { why[side] = found[side] }
        let able = crowdedSides.filter { scale[$0]! - step >= floors[$0]! - 1e-9 }
        if able.isEmpty { stuck = crowdedSides; break }
        for side in able { scale[side] = ((scale[side]! - step) * 100).rounded() / 100 }
        l = build(parts, screen: screen, triggerStyle: triggerStyle, compact: compact, start: start, scale: scale, alone: alone)
      }
      return (l, scale, why, stuck)
    }
    var alone = ["left": false, "right": false], done = fitted(alone)
    // No room at the smallest size: second parts are left out, the crowded sides' first. (The two
    // pairs every phone has always had are drawn as they are.)
    func second(_ side: String) -> Bool { alone[side] != true && (PartsChoice.partIDs.firstIndex(of: parts.part(side)) ?? 0) > 8 }
    while let stuck = done.stuck, sides.contains(where: second) {
      let crowdedSides = stuck.filter(second), drop = crowdedSides.isEmpty ? sides.filter(second) : crowdedSides
      for side in drop { alone[side] = true }
      done = fitted(alone)
    }
    var l = done.l
    let scale = done.scale
    l.fit = Fit(left: scale["left"]!, right: scale["right"]!, scaled: sides.contains { parts.part($0) != "none" && scale[$0]! < begin }, tight: done.stuck != nil, why: done.why,
      dropped: sides.filter { alone[$0] == true })
    l.controls = placedControls(l)
    return l
  }
  /// A built-in layout as a parts layout: the same numbers, described as parts.
  static func fromBuiltIn(_ b: BuiltInNumbers, parts: PartsChoice, screen: PartsScreen) -> PartsGeometry {
    let full = b.kind == "complete"
    var cross = PartElement(side: "left", part: parts.left, type: .dpad, role: full ? "lower" : "single", center: b.dpad, radius: b.recess)
    cross.recess = b.recess; cross.arm = b.arm
    func stick(_ side: String, _ role: String, _ c: CGPoint) -> PartElement {
      var e = PartElement(side: side, part: parts.part(side), type: .stick, role: role, center: c, radius: b.well); e.well = b.well; e.cap = b.cap; return e
    }
    // The built-in face order is top, right, bottom, left; slots are bottom, right, left, top.
    var buttons = PartElement(side: "right", part: parts.right, type: .buttons, role: full ? "upper" : "single", shape: b.twoButtons ? .two : .diamond, center: b.face, radius: b.dish)
    buttons.dish = b.dish; buttons.cap = b.faceRadius
    if !b.twoButtons { buttons.spread = b.spread; buttons.outer = max(b.dish, b.spread + b.faceRadius * 1.25) }
    buttons.caps = (b.twoButtons ? [2, 1] : [2, 1, 3, 0]).enumerated().map { i, face in (i + 1, b.faces[face]!) }
    let pods = full ? [stick("left", "upper", b.leftStick!), cross, buttons, stick("right", "lower", b.rightStick!)]
      : [b.leftStick.map { stick("left", "single", $0) } ?? cross, buttons]
    var l = PartsGeometry(parts: parts, compact: false, kind: full ? .complete : .classic, screen: screen, bounds: screen.bounds, pods: pods,
      triggers: b.triggers, triggerStyle: b.triggers && b.triggerStyle == "inner" ? "inner" : "stacked", shoulderRow: parts.shoulders)
    l.lcd = b.lcd; l.brand = b.brand; l.brandSize = b.brandSize; l.select = b.select; l.start = b.start; l.menu = b.menu
    l.menuRadius = b.menuRadius; l.pillLength = b.pillLength; l.pillThickness = b.pillThickness
    l.grips = b.grips; l.topDip = b.topDip; l.waist = b.waist; l.builtIn = true
    if let inner = b.innerTriggers, b.triggers, b.triggerStyle == "inner" {
      l.partTriggers = [true, false].map { left in Trigger(center: inner[left ? 0 : 1], length: 90, thickness: 36, angle: left ? 8 : -8) }
    }
    l.controls = placedControls(l)
    return l
  }

  /// Every part control with where it is.
  static func placedControls(_ l: PartsGeometry) -> [PlacedPartControl] {
    let controls = Self.controls(l.parts, compact: l.compact), point = 22 / (l.screen.scale > 0 ? l.screen.scale : 1)
    var out = [PlacedPartControl]()
    for (index, e) in l.pods.enumerated() {
      switch e.type {
      case .stick:
        let c = controls.first { $0.id == "part.\(e.side).stick" }!
        out.append(PlacedPartControl(control: c, target: c.sends!, center: e.center, radius: e.well, cap: e.cap, travel: e.well - e.cap * 0.92, element: index))
      case .dpad:
        let c = controls.first { $0.id == "part.\(e.side).dpad" }!
        // The first D-pad keeps the built-in ids; another one has its own.
        let first = !out.contains { $0.kind == .dpad }, size = max(e.arm * 0.7, 2 * point), reach = max(e.arm * 0.66, size)
        let target = first ? "dpad" : c.id
        let directions = [("up", 0, -1, 12), ("down", 0, 1, 13), ("left", -1, 0, 14), ("right", 1, 0, 15)].map { name, dx, dy, button in
          PlacedPartControl.Direction(id: target + "." + name, button: button, center: CGPoint(x: e.center.x + CGFloat(dx) * reach, y: e.center.y + CGFloat(dy) * reach), size: size)
        }
        out.append(PlacedPartControl(control: c, target: target, center: e.center, radius: max(e.recess, hypot(reach + size / 2, size / 2)), arm: e.arm, element: index, directions: directions))
      case .buttons:
        for cap in e.caps {
          let c = controls.first { $0.id == "part.\(e.side).\(cap.slot)" }!
          let near = e.caps.filter { $0.slot != cap.slot }.map { hypot($0.center.x - cap.center.x, $0.center.y - cap.center.y) }.min() ?? .infinity
          if e.shape == .nine {
            // The nine's targets are its square cells. Over a second part they are the discs inside
            // the cells: a corner cell's corner would reach into the stick or D-pad below it.
            out.append(PlacedPartControl(control: c, target: c.sends ?? c.id, center: cap.center, radius: e.role == "single" ? nil : e.pitch / 2, width: e.role == "single" ? e.pitch : nil, cap: e.cap, element: index))
          } else {
            out.append(PlacedPartControl(control: c, target: c.sends ?? c.id, center: cap.center, radius: min(max(e.cap * 1.12, point), near / 2), cap: e.cap, element: index))
          }
        }
      }
    }
    return out
  }
  /// A part control's target as a shape the gap helpers take: a disc, or the nine's square cell.
  private static func targetShape(_ c: PlacedPartControl) -> PartElement {
    var e = PartElement(side: c.control.side, part: c.control.part, type: .buttons, role: "single", center: c.center, radius: c.radius ?? 0)
    if c.radius == nil { e.plate = (c.width! / 2, 0) }
    return e
  }
  private static func targetGap(_ t: PartsTarget, _ c: PlacedPartControl) -> CGFloat {
    switch t.shape {
    case .rect(let r): return boxGap(targetShape(c), r)
    case .box(let w, let h, let angle): return leaningBoxGap(targetShape(c), t.center, w, h, angle)
    case .circle(let r): return leaningBoxGap(targetShape(c), t.center, r * 2, r * 2, 0)
    }
  }
  /// The middle's targets. SELECT's and START's boxes give way where they would reach into a part's
  /// target, still covering their own key: each slides up, or its outer edge moves in.
  func middleTargets(_ controls: [PlacedPartControl]) -> [PartsTarget] {
    var targets = centreTargets().filter { shoulderRow != "none" || $0.kind != "shoulder" }
    if builtIn { return targets }
    let a = Self.pillAngle * .pi / 180, reach = (pillLength - pillThickness) / 2
    let keyW = abs(cos(a)) * reach + pillThickness / 2, keyH = abs(sin(a)) * reach + pillThickness / 2
    for (n, t) in targets.enumerated() where ["menu.select", "menu.start"].contains(t.id) {
      guard case .rect(var r) = t.shape else { continue }
      for c in controls {
        if Self.boxGap(Self.targetShape(c), r) >= 0 { continue }
        let half = c.radius == nil ? c.width! / 2 : 0, round = c.radius ?? 0
        // Slide up: the lowest bottom edge that clears this control over the box's width.
        let dx = max(r.x - c.center.x - half, c.center.x - half - r.x - r.w, 0), bottom = c.center.y - half - max(0, round * round - dx * dx).squareRoot() - 0.01
        // Or move the edge that faces the control in, level with the box's height.
        let dy = max(r.y - c.center.y - half, c.center.y - half - r.y - r.h, 0), across = half + max(0, round * round - dy * dy).squareRoot() + 0.01
        let outward = c.center.x > t.center.x, edge = outward ? c.center.x - across : c.center.x + across
        if c.center.y > t.center.y && bottom >= t.center.y + keyH && bottom - r.h >= 0 { r.y = bottom - r.h }
        else if outward ? edge >= t.center.x + keyW : edge <= t.center.x - keyW { if outward { r.w = edge - r.x } else { r.w = r.x + r.w - edge; r.x = edge } }
      }
      targets[n].shape = .rect(r)
    }
    return targets
  }
  /// Touch targets in the kit's hit order: part buttons, the middle (MENU, SELECT, START, L2 and
  /// R2 beside the screen), D-pads and sticks, then the shoulder row.
  func targets() -> [PartsTarget] {
    var buttons = [PartsTarget](), others = [PartsTarget]()
    for c in controls {
      if c.kind == .button {
        let shape: PartsTarget.Shape = c.radius.map { .circle($0) } ?? .box(width: c.width!, height: c.width!, angle: 0)
        buttons.append(PartsTarget(id: c.target, kind: "button", center: c.center, shape: shape, control: c.id))
      } else {
        others.append(PartsTarget(id: c.target, kind: c.kind.rawValue, center: c.center, shape: .circle(c.radius ?? 0), control: c.id))
      }
    }
    let middle = middleTargets(controls)
    return buttons + middle.filter { $0.kind != "shoulder" } + others + middle.filter { $0.kind == "shoulder" }
  }
  /// The first target under a point.
  func hit(_ p: CGPoint) -> PartsTarget? { targets().first { $0.contains(p) } }
  /// Where captions are printed. The six and the nine have no room between their rows.
  func captionBoxes() -> [String: PartsBox] {
    var out = [String: PartsBox]()
    for c in controls {
      let e = pods[c.element], x = c.center.x, y = c.center.y
      if c.kind == .button && (e.shape == .diamond || e.shape == .two) { out[c.target] = PartsBox(x: x - c.cap * 0.9, y: y + c.cap + 7, w: c.cap * 1.8, h: 18) }
      else if c.kind == .dpad { out[c.target] = PartsBox(x: x - 70, y: y + (e.role == "lower" ? -e.recess - 25 : e.recess + 8), w: 140, h: 16) }
      else if c.kind == .stick { out[c.target] = PartsBox(x: x - 75, y: y + (e.role == "lower" ? -e.well - 25 : e.well + 8), w: 150, h: 16) }
    }
    if kind != .compact {
      for left in [true, false] where shoulderRow != "none" {
        let c = shoulderLabel(left: left), side = left ? "left" : "right", x = c.x + (left ? 24 : -104)
        let y = max(bridgeY(left: left, x: x), bridgeY(left: left, x: x + 80)) + 6
        // As tall as a face button's caption (developer kit 0.10.1).
        out["shoulder." + side] = PartsBox(x: x, y: y, w: 80, h: 18)
        if triggers {
          let t = shoulderLabel(left: left, trigger: true)
          out["trigger." + side] = triggerStyle == "inner" ? PartsBox(x: t.x - 38, y: t.y + 24, w: 76, h: 18) : PartsBox(x: x, y: y + 22, w: 80, h: 18)
        }
      }
      for (id, c) in [("menu.select", select), ("menu.start", start)] { if let c { out[id] = PartsBox(x: c.x - 21, y: c.y + 43, w: 42, h: 12) } }
    }
    return out
  }
}

extension PartsGeometry: Equatable {
  /// A layout is made from these alone, so they tell two apart.
  static func == (a: PartsGeometry, b: PartsGeometry) -> Bool {
    a.parts == b.parts && a.compact == b.compact && a.screen == b.screen && a.kind == b.kind && a.triggers == b.triggers
      && a.triggerStyle == b.triggerStyle && a.start == b.start && a.builtIn == b.builtIn && a.fit == b.fit
  }
}
