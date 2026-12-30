import CoreFoundation
import UIKit

/// Values inside a game's view. A part the phone cannot use is left out; it never breaks a view.
enum ViewValue {
  /// One line of a game's words: no control characters or invisible formatting, and at most `most`
  /// letters without the spaces at its ends. Nil for anything else.
  static func words(_ value: Any?, _ most: Int) -> String? {
    guard let text = value as? String,
      !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control || $0.properties.generalCategory == .format }) else { return nil }
    let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return line.isEmpty || line.unicodeScalars.count > most ? nil : line
  }
  /// A finite number. JSON's true and false arrive in the same class and are not numbers.
  static func number(_ value: Any?) -> Double? {
    guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
    return n.doubleValue
  }
  /// How full something is, from 0 to 1.
  static func level(_ value: Any?) -> Double? { number(value).flatMap { (0...1).contains($0) ? $0 : nil } }
}

/// One of a game's own big buttons.
struct CockpitButton: Equatable {
  /// `plain` is the player's own finish.
  enum Look: String { case plain, boost, tire, fire }
  /// The standard gamepad's number of the button it sends.
  var button: Int
  var label: String
  var look = Look.plain
  /// From this charge on the button works and lights up; 0 when it always works.
  var needs = 0.0
  /// The triggers are the pedals, START has its own key, the arrows belong to menus, and a stick's click
  /// has no key on the wheel or the flight stick.
  static let usable: Set<Int> = [0, 1, 2, 3, 4, 5, 8]
  static func index(_ id: Any?) -> Int? { StandardControls.index(id as? String).flatMap { usable.contains($0) ? $0 : nil } }
}
extension CockpitButton {
  /// Nil for a button that is not allowed here or has no usable name.
  init?(_ value: Any?) {
    guard let raw = value as? [String: Any], let button = Self.index(raw["button"]), let label = ViewValue.words(raw["label"], 10) else { return nil }
    self.init(button: button, label: label, look: (raw["look"] as? String).flatMap(Look.init) ?? .plain, needs: ViewValue.level(raw["needs"]) ?? 0)
  }
}

/// A game's own Wheel or Flight (a gamepad view's `cockpit`): the one or two buttons it has beside each
/// pedal, or beside the throttle and under the right thumb. The first on a side is the main one.
struct Cockpit: Equatable {
  var left: [CockpitButton] = [], right: [CockpitButton] = []
}
extension Cockpit {
  /// The usable part of a view's `cockpit`. Nil without one usable button: the regular controls stay.
  init?(_ view: [String: Any]) {
    guard view["kind"] as? String == "gamepad", let raw = view["cockpit"] as? [String: Any] else { return nil }
    var used = Set<Int>()
    func side(_ value: Any?) -> [CockpitButton] {
      var kept: [CockpitButton] = []
      for item in value as? [Any] ?? [value as Any] {
        guard kept.count < 2, let button = CockpitButton(item), used.insert(button.button).inserted else { continue }
        kept.append(button)
      }
      return kept
    }
    self.init(left: side(raw["left"]), right: side(raw["right"]))
    if left.isEmpty && right.isEmpty { return nil }
  }
  /// The game's lines on the display, without a meter that a button's own ring shows now: games keep sending
  /// it as text (`BOOST [####------]`) for older apps. Nil when nothing else is left.
  func lines(_ lcd: [String]?, charge: [Int: Double]?) -> [String]? {
    guard let lcd, let charge else { return lcd }
    let ringed = (left + right).filter { $0.look == .boost && charge[$0.button] != nil }.map { $0.label.uppercased() }
    let kept = lcd.filter {
      let line = $0.trimmingCharacters(in: .whitespaces)
      guard line.hasSuffix("]"), let bracket = line.range(of: " [", options: .backwards) else { return true }
      let bar = line[bracket.upperBound...].dropLast()
      return bar.isEmpty || !bar.allSatisfy { $0 == "#" || $0 == "-" } || !ringed.contains(line[..<bracket.lowerBound].uppercased())
    }
    return kept.isEmpty && !lcd.isEmpty ? nil : kept
  }
}

/// The list a game has open now (a gamepad view's `menu`), for the phone's menu pad. The game owns the
/// list and the chosen row; the phone shows both and sends keys and taps.
struct GameMenu: Equatable {
  struct Row: Equatable { var label: String, value: String? = nil, help: String? = nil }
  /// Nil without a usable one: the app's own word Menu then.
  var title: String?
  var rows: [Row]
  var at = 0
}
extension GameMenu {
  init?(_ view: [String: Any]) {
    guard view["kind"] as? String == "gamepad", let raw = view["menu"] as? [String: Any], let list = raw["rows"] as? [Any] else { return nil }
    var rows: [Row] = []
    for item in list.prefix(12) {
      let row = item as? [String: Any]
      // Without a hole in the list: a tap names a row by its place.
      guard let label = ViewValue.words(item as? String ?? row?["label"], 28) else { return nil }
      rows.append(Row(label: label, value: ViewValue.words(row?["value"], 14), help: ViewValue.words(row?["help"], 90)))
    }
    guard !rows.isEmpty else { return nil }
    let at = ViewValue.number(raw["at"]).flatMap { $0 == $0.rounded() ? Int(min(Double(rows.count - 1), max(0, $0))) : nil } ?? 0
    self.init(title: ViewValue.words(raw["title"], 20), rows: rows, at: at)
  }
}

// MARK: Places

/// A big button on the controller, in design units.
struct BigKey: Equatable {
  var button: CockpitButton, center: CGPoint, radius: CGFloat
  /// A key in the player's finish, or a fire key inside its striped ring, is smaller than its place.
  var capRadius: CGFloat { button.look == .fire ? radius * 0.84 : button.look == .plain ? radius * 0.9 : radius }

  /// One or two big keys in a field that reaches `a` to each side of its middle and `b` up and down.
  /// Beside a pedal two are equally large and stand on the arc the thumb draws from the corner of the
  /// phone. With a whole console the main one fills the thumb's place and the second is smaller, above
  /// it and further in.
  static func places(_ list: [CockpitButton], in c: CGPoint, a: CGFloat, b: CGFloat, left: Bool) -> [BigKey] {
    let out: CGFloat = left ? -1 : 1
    guard list.count > 1 else { return list.map { BigKey(button: $0, center: c, radius: min(a, b, 112)) } }
    if a > 120 {
      let r = min(a * 0.7, b * 0.68), q = min(a * 0.4, b * 0.4)
      return [BigKey(button: list[0], center: CGPoint(x: c.x + out * (a - r), y: c.y + (b - r) * 0.8), radius: r),
        BigKey(button: list[1], center: CGPoint(x: c.x - out * (a - q), y: c.y - (b - q) * 0.94), radius: q)]
    }
    let r = min(a * 0.7, b * 0.48), dx = a - r, dy = min(b - r, r + 14)
    return [BigKey(button: list[0], center: CGPoint(x: c.x - out * dx, y: c.y + dy), radius: r),
      BigKey(button: list[1], center: CGPoint(x: c.x + out * dx, y: c.y - dy), radius: r)]
  }
}

/// The dash of a game's own Wheel or Flight. Three keys share its wings, so the display between them
/// is half as wide again; START is a round engine key.
struct CockpitDash: Equatable {
  let hood: CGRect, menu: CGPoint, centre: CGPoint, start: CGPoint, width: CGFloat
  static let startRadius: CGFloat = 36
  /// `bounds` is where hardware may stand on a canvas `width` wide.
  init(bounds: CGRect, width: CGFloat) {
    let wide = min(430, bounds.width - 344), wing = (bounds.width - wide) / 2
    self.width = width
    hood = CGRect(x: width / 2 - wide / 2, y: 8, width: wide, height: 120)
    menu = CGPoint(x: bounds.minX + wing * 0.31, y: 70)
    centre = CGPoint(x: bounds.minX + wing * 0.72, y: 70)
    start = CGPoint(x: bounds.maxX - wing * 0.5, y: 80)
  }
  /// Each key has the whole of its part of the wing, up to the corner of the screen.
  var hits: (menu: CGRect, centre: CGRect, start: CGRect) {
    let cut = (menu.x + centre.x) / 2
    func zone(_ a: CGFloat, _ b: CGFloat) -> CGRect { CGRect(x: a, y: 0, width: b - a, height: 130) }
    return (zone(0, cut), zone(cut, hood.minX), zone(hood.maxX, width))
  }
}
