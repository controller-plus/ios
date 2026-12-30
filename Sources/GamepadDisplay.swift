import Foundation
import CoreFoundation

/// How the four face buttons are marked: A at the bottom, B at the bottom, or the four shapes.
/// The raw values are the stored choice, the settings value and a view's `labels`.
enum FaceLabelSet: String, CaseIterable {
  case standard, classic, playstation
  /// The player's own choice wins. Follow the game ("auto") takes what the game or computer
  /// suggests in its view; anything unknown counts as classic, as it always has.
  static func active(preference: String, suggested: Any?) -> FaceLabelSet {
    if let own = FaceLabelSet(rawValue: preference) { return own }
    guard preference == "auto", let suggested = suggested as? String else { return .classic }
    return FaceLabelSet(rawValue: suggested) ?? .classic
  }
  /// Menus confirm with the bottom button unless B is printed there.
  var confirmsAtBottom: Bool { self != .classic }
}

/// The four shapes, each standing for the gamepad button that the letter beside it names.
enum FaceShape: String, CaseIterable {
  case cross, circle, square, triangle
  /// What the button is called in words: on the LCD, in help and to VoiceOver.
  var name: String {
    switch self {
    case .cross: return "Cross"
    case .circle: return "Circle"
    case .square: return "Square"
    case .triangle: return "Triangle"
    }
  }
  /// The name in the app's language, for the screen and VoiceOver (`name` stays English for
  /// comparisons with a game's captions).
  var shownName: String {
    switch self {
    case .cross: return tr("Cross")
    case .circle: return tr("Circle")
    case .square: return tr("Square")
    case .triangle: return tr("Triangle")
    }
  }
  /// A key's name as shown: a shape's name translated, a letter or a game's word as printed.
  static func shownName(_ name: String) -> String { allCases.first { $0.name == name }?.shownName ?? name }
  static func of(letter: String) -> FaceShape? {
    switch letter {
    case "A": return .cross
    case "B": return .circle
    case "X": return .square
    case "Y": return .triangle
    default: return nil
    }
  }
}

/// What one face button shows: a letter or word, or one of the four shapes.
enum FaceLegend: Equatable {
  case text(String), shape(FaceShape)
  /// The button's name in words. A shape is never spelled with a typed symbol.
  var name: String {
    switch self {
    case .text(let text): return text
    case .shape(let shape): return shape.name
    }
  }
  /// The name shown or spoken: a letter or a game's word as printed, a shape's name translated.
  var shownName: String {
    switch self {
    case .text(let text): return text
    case .shape(let shape): return shape.shownName
    }
  }
  /// A game's word such as PRIZE, printed smaller than a letter or a short name such as L2.
  var isWord: Bool {
    if case .text(let text) = self { return text.count > 2 }
    return false
  }
  /// Spoken by VoiceOver: "Button A", or the shape's own name.
  var spokenName: String {
    switch self {
    case .text(let text): return tr("Button {0}", text)
    case .shape(let shape): return shape.shownName
    }
  }
  /// A key's own word or letter. With shapes shown, the letters A, B, X and Y become shapes;
  /// anything else (a game's word, L2, OFF) stays as written.
  static func of(_ label: String, set: FaceLabelSet) -> FaceLegend {
    if set == .playstation, let shape = FaceShape.of(letter: label) { return .shape(shape) }
    return .text(label)
  }
}

/// The Button letters setting: the stored values, in menu order, with the names shown.
enum FaceLabelChoice {
  static let options = [["auto", "Follow the game"], ["standard", "A at the bottom (Xbox style)"],
    ["classic", "B at the bottom (Nintendo style)"], ["playstation", "Shapes (PlayStation style)"]]
}

/// Game-provided letters or words are accepted as a complete set, exactly as in the browser: up to
/// eight characters from A to Z, digits, spaces and hyphens, beginning with a letter or digit.
enum FaceLabels {
  static let positions = ["face.south", "face.east", "face.west", "face.north"]
  static func of(_ raw: Any?) -> [String]? {
    guard let labels = raw as? [String: Any] else { return nil }
    var result: [String] = []
    for position in positions {
      guard let label = labels[position] as? String, (1...8).contains(label.utf8.count), label.first != " ", label.first != "-",
        label.utf8.allSatisfy({ (65...90).contains($0) || (48...57).contains($0) || $0 == 32 || $0 == 45 }) else { return nil }
      result.append(label)
    }
    return result
  }
  static func letter(_ index: Int, standard: Bool, custom: [String]?, menu: Bool = false) -> String {
    (!menu && custom?.count == 4 ? custom! : standard ? ["A", "B", "X", "Y"] : ["B", "A", "Y", "X"])[index]
  }
  /// What the button at a standard index (0 bottom, 1 right, 2 left, 3 top) shows.
  /// Letters the computer or game sets say what each button sends, in the standard gamepad's
  /// letters; with shapes shown each of those letters is drawn as its shape. Menus use the
  /// player's own marking, never the game's.
  static func legend(_ index: Int, set: FaceLabelSet, custom: [String]?, menu: Bool = false) -> FaceLegend {
    let own = !menu && custom?.count == 4 ? custom![index] : nil
    if set == .playstation { return .of(own ?? ["A", "B", "X", "Y"][index], set: set) }
    return .text(own ?? (set == .standard ? ["A", "B", "X", "Y"] : ["B", "A", "Y", "X"])[index])
  }
  /// The names of the two menu keys, as printed on the console while a menu is open.
  static func menuKeys(_ set: FaceLabelSet) -> (confirm: String, cancel: String) {
    set == .playstation ? (FaceShape.cross.name, FaceShape.circle.name) : ("A", "B")
  }
}

/// Lamps describe game telemetry only when the game sends it. Pedals remain input indicators.
struct GamepadInstruments: Equatable {
  static func playerLabel(in view: [String: Any]) -> String? {
    guard ["gamepad", "remote"].contains(view["kind"] as? String ?? ""),
          let label = view["playerLabel"] as? String, (1...16).contains(label.utf8.count),
          label.utf8.allSatisfy({ (32...126).contains($0) }) else { return nil }
    return label
  }
  var rpm: Double?, shift = false, stall = false
  struct Attitude: Equatable { var roll: Double, pitch: Double }
  var lcd: [String]?, attitude: Attitude?
  /// How full the ring round each of a game's big buttons is (0 to 1), by the standard button's number.
  var charge: [Int: Double]?
  init(_ view: [String: Any] = [:]) {
    guard ["gamepad", "remote"].contains(view["kind"] as? String ?? ""), let raw = view["instruments"] as? [String: Any] else { return }
    if let n = raw["rpm"] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
      n.doubleValue.isFinite, (0...1).contains(n.doubleValue) { rpm = n.doubleValue }
    func flag(_ value: Any?) -> Bool {
      guard let n = value as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return false }
      return n.boolValue
    }
    shift = flag(raw["shift"])
    stall = flag(raw["stall"])
    if let lines = raw["lcd"] as? [String], lines.count <= 3,
      lines.allSatisfy({ $0.utf8.count <= 20 && $0.utf8.allSatisfy { (32...126).contains($0) } }) { lcd = lines }
    func number(_ value: Any?, _ range: ClosedRange<Double>) -> Double? {
      guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
        n.doubleValue.isFinite, range.contains(n.doubleValue) else { return nil }
      return n.doubleValue
    }
    if let a = raw["attitude"] as? [String: Any], a.keys.allSatisfy({ ["roll", "pitch"].contains($0) }),
      let roll = number(a["roll"], -180...180), let pitch = number(a["pitch"], -90...90) {
      attitude = Attitude(roll: roll, pitch: pitch)
    }
    if let all = raw["charge"] as? [String: Any], all.count <= 4 {
      let levels = all.compactMap { id, value in CockpitButton.index(id).flatMap { button in ViewValue.level(value).map { (button, $0) } } }
      if levels.count == all.count { charge = Dictionary(uniqueKeysWithValues: levels) }
    }
  }
  func displayAttitude(roll: Double, pitch: Double) -> Attitude {
    attitude ?? Attitude(roll: roll * 45, pitch: -pitch * 30)
  }
  func wheelLevel(gas: Double) -> Double { rpm ?? gas }
  func wheelLights(gas: Double, attract: Bool, chase: Int, blink: Bool) -> [Bool] {
    let lit = Int((wheelLevel(gas: gas) * 10).rounded())
    return (0..<10).map { i in
      if shift { return blink }
      if rpm == nil && gas < 0.02 && attract { return i == chase % 10 || i == 9 - chase % 10 }
      return i < lit
    }
  }
}

/// Shared connection meaning for the pad, wheel, flight and VoiceOver.
struct ControllerLinkStatus: Equatable {
  enum State { case off, connecting, connected, slow, lost }
  var state: State
  var roundTrip: Double?
  var cellular: Bool
  init(state: State = .off, roundTrip: Double? = nil, cellular: Bool = false) {
    self.state = state
    self.roundTrip = roundTrip.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
    self.cellular = cellular
  }
  static let slowMs = 120.0
  var light: State { state == .connected && (roundTrip ?? 0) >= Self.slowMs ? .slow : state }
  var quality: Int {
    if state == .slow { return 1 }
    guard state == .connected else { return 0 }
    guard let ms = roundTrip else { return 2 }
    return ms <= 40 ? 3 : ms <= 100 ? 2 : 1
  }
  var colorHex: String {
    switch light {
    case .off: return "#5a1d1d"
    case .connecting, .slow: return "#fbbf24"
    case .connected: return "#4ade80"
    case .lost: return "#ef4444"
    }
  }
  var meaning: String {
    switch light {
    case .off: return tr("Not connected")
    case .connecting: return tr("Connecting")
    case .connected: return tr("Connected")
    case .slow: return tr("Connection slow")
    case .lost: return tr("Connection lost")
    }
  }
  var accessibleStatus: String { meaning + (cellular ? ", " + tr("Mobile data") : "") }
}
