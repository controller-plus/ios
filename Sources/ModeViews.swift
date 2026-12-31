import CoreMotion
import UIKit

/// How the phone controls the game. Every mode writes the standard gamepad layout, so games and
/// the desktop app see an ordinary controller: the wheel steers with the left stick X and drives
/// with the triggers; flight rolls and pitches with the left stick and sets throttle on the right
/// stick Y.
enum ControllerMode: String, CaseIterable {
  case gamepad, wheel, flight, remote
  var title: String { ["gamepad": "Gamepad", "wheel": "Wheel", "flight": "Flight", "remote": "Remote"][rawValue] ?? "Gamepad" }
  /// The player's own choice, kept on the phone. Only the player changes it (the Shape row, on the
  /// phone or in a computer's settings for this phone).
  static var own: ControllerMode {
    get { ControllerMode(rawValue: UserDefaults.standard.string(forKey: "controller-mode") ?? "") ?? .gamepad }
    set { UserDefaults.standard.set(newValue.rawValue, forKey: "controller-mode") }
  }
  /// True once the player has picked a shape themselves.
  static var ownChosen: Bool { UserDefaults.standard.object(forKey: "controller-mode") != nil }
  /// A game's choice for its own play (Sky Slalom's Flight, a racket game's Remote). Never saved:
  /// when the game ends the controller is the player's own again (Kaan, 18 Dec 2026).
  static var game: ControllerMode?
  /// The controller on screen: the game's choice while its game lasts, otherwise the player's own.
  /// Setting it is the player's choice: it becomes their own and ends the game's.
  static var saved: ControllerMode {
    get { game ?? own }
    set { game = nil; own = newValue }
  }
}

/// A game's first supported mode wins once. Later views preserve the player's supported choice.
/// The game's choice lasts as long as that game: a view from another game that names no modes
/// gives the player's own mode back.
struct GameModeSelection {
  private var key: String?, title: String?
  mutating func mode(for view: [String: Any], current: ControllerMode) -> ControllerMode {
    guard ["gamepad","remote"].contains(view["kind"] as? String ?? "") else { return current }
    let modes = (view["modes"] as? [Any] ?? []).compactMap { $0 as? String }.compactMap(ControllerMode.init(rawValue:))
    guard let first = modes.first else { return current }
    let name = view["title"] as? String ?? ""
    let nextKey = name+"|"+modes.map(\.rawValue).joined(separator:",")
    defer { key = nextKey; title = name }
    return key != nextKey || !modes.contains(current) ? first : current
  }
  /// True for a gamepad or Remote view from another game that names no modes of its own: the
  /// earlier game is over, so its choice of controller ends.
  mutating func endsEarlierGame(_ view: [String: Any]) -> Bool {
    guard let title, ["gamepad","remote"].contains(view["kind"] as? String ?? ""),
      (view["modes"] as? [Any] ?? []).compactMap({ ($0 as? String).flatMap(ControllerMode.init(rawValue:)) }).isEmpty,
      (view["title"] as? String ?? "") != title else { return false }
    key = nil; self.title = nil
    return true
  }
}

/// The few settings the modes need, with good defaults.
/// How the gamepad looks. Auto follows the game (a computer asks for the full pad with two
/// sticks); any other choice is the player's and wins, whatever is connected.
enum PadStyle: String, CaseIterable {
  /// `parts` is the player's own combination of parts (OwnParts): never offered in the Layout row,
  /// never reported to a computer, which is told the nearest built-in layout instead.
  case auto, full, classic, stick, two, parts
  var title: String { ["auto": "Follow the game", "full": "Two sticks", "classic": "D-pad", "stick": "One stick", "two": "Two buttons", "parts": "Your own"][rawValue] ?? "Auto" }
  /// The Layout row's five values.
  static let choices: [PadStyle] = [.auto, .full, .classic, .stick, .two]
  static var saved: PadStyle {
    get {
      let style = PadStyle(rawValue: UserDefaults.standard.string(forKey: "controller.layout") ?? "") ?? .auto
      return style == .parts && OwnParts.saved == nil ? .auto : style
    }
    set { UserDefaults.standard.set(newValue.rawValue, forKey: "controller.layout") }
  }
}

/// The player's own combination of parts (left side, right side, shoulders), kept while Layout is
/// "Your own" and after it, as the browser controller keeps it.
enum OwnParts {
  static var saved: PartsChoice? {
    get {
      guard let text = UserDefaults.standard.string(forKey: "controller-parts"), let data = text.data(using: .utf8),
        let value = try? JSONSerialization.jsonObject(with: data) else { return nil }
      return PartsChoice.normalize(value)?.bare
    }
    set {
      guard let newValue, let data = try? JSONSerialization.data(withJSONObject: newValue.bare.json, options: [.sortedKeys]) else {
        return UserDefaults.standard.removeObject(forKey: "controller-parts")
      }
      UserDefaults.standard.set(String(data: data, encoding: .utf8), forKey: "controller-parts")
    }
  }
}

enum MotionSettings {
  private static let d = UserDefaults.standard
  /// Wheel: steer by turning the phone (true) or by dragging the wheel.
  static var tiltSteering: Bool { get { d.object(forKey: "wheel.tilt") as? Bool ?? true } set { d.set(newValue, forKey: "wheel.tilt") } }
  /// Wheel: degrees of phone rotation from full left to full right.
  static var wheelRange: Double { get { d.object(forKey: "wheel.range") as? Double ?? 90 } set { d.set(newValue, forKey: "wheel.range") } }
  /// Wheel: the gas keeps the level the thumb left it at (true), or springs back like a pedal.
  /// The thumb that stays free gets the four buttons: the right one, or the left one.
  static var gasStays: Bool { get { d.object(forKey: "wheel.gas.stays") as? Bool ?? true } set { d.set(newValue, forKey: "wheel.gas.stays") } }
  /// Flight: fly by tilting the phone (true) or by dragging the instrument like a stick.
  static var tiltFlight: Bool { get { d.object(forKey: "flight.tilt") as? Bool ?? true } set { d.set(newValue, forKey: "flight.tilt") } }
  static var relativeStick: Bool { get { d.bool(forKey:"stick.relative") } set { d.set(newValue,forKey:"stick.relative") } }
  static var centerTick: Bool { get { d.bool(forKey:"stick.tick") } set { d.set(newValue,forKey:"stick.tick") } }
  static var analogTrigger: Bool { get { d.bool(forKey:"trigger.drag") } set { d.set(newValue,forKey:"trigger.drag") } }
  static var triggerThrottle: Bool { get { d.object(forKey: "flight.trigger") as? Bool ?? true } set { d.set(newValue, forKey: "flight.trigger") } }
  static var invertPitch: Bool { get { d.bool(forKey: "flight.invert") } set { d.set(newValue, forKey: "flight.invert") } }
  /// Tilt smoothing: 0 off, 1 light, 2 normal, 3 strong. Off by default: CoreMotion's fused
  /// gravity is already steady, and any filter makes the wheel trail the hands. (A new key, so
  /// earlier test builds' heavier setting does not carry over.)
  static var smoothing: Int { get { d.object(forKey: "motion.smoothing.v2") as? Int ?? 0 } set { d.set(newValue, forKey: "motion.smoothing.v2") } }
  static let smoothingNames = ["Off", "Light", "Normal", "Strong"]
  /// Wheel: straight ahead, in degrees from level. Level is straight until CENTER sets another.
  static var wheelCentre: Double { get { d.double(forKey: "wheel.centre") } set { d.set(newValue, forKey: "wheel.centre") } }
  /// Flight: the hold that counts as level (roll from the horizon, pitch from upright). Taken
  /// from the first flying hold after launch (FlyingHold) and by LEVEL, then kept across screens,
  /// so closing settings or switching modes never moves it.
  static var flightLevel: (roll: Double, pitch: Double)?
  /// Wheel dead zone around straight ahead, as a fraction of full lock.
  static var deadzone: Double { get { d.object(forKey: "wheel.deadzone") as? Double ?? 0.02 } set { d.set(newValue, forKey: "wheel.deadzone") } }
  /// Flight: degrees of roll / pitch for full deflection (smaller is more sensitive).
  static var flightRange: Double { get { d.object(forKey: "flight.range") as? Double ?? 40 } set { d.set(newValue, forKey: "flight.range") } }
  /// A one-euro filter tuned for degrees at the chosen smoothing (nil when off).
  static func filter() -> OneEuro? {
    switch smoothing {
    case 0: return nil
    case 1: return OneEuro(minCutoff: 2.2, beta: 0.08)
    case 3: return OneEuro(minCutoff: 0.6, beta: 0.03)
    default: return OneEuro(minCutoff: 1.2, beta: 0.05)
    }
  }
}

/// Keep only the newest sensor sample; display frames never replay a queued series of readings.
final class MotionSamples: @unchecked Sendable {
  private let lock = NSLock()
  private var sample: CMDeviceMotion?, failure: NSError?
  func update(_ data: CMDeviceMotion?, _ error: Error?) {
    lock.lock(); defer { lock.unlock() }
    sample = data; failure = error as NSError?
  }
  var latest: (data: CMDeviceMotion?, error: NSError?) {
    lock.lock(); defer { lock.unlock() }; return (sample,failure)
  }
}

/// One-euro filter (Casiez, Roussel and Vogel, 2012): strong smoothing while the phone is held
/// still, almost no lag when it turns fast. Cutoffs in hertz, time in seconds, values in degrees.
struct OneEuro {
  var minCutoff: Double, beta: Double, derivativeCutoff = 1.0
  private var last: Double?, lastTime: Double?, speed = 0.0
  init(minCutoff: Double, beta: Double) {
    self.minCutoff = minCutoff
    self.beta = beta
  }
  private static func alpha(_ cutoff: Double, _ dt: Double) -> Double { 1 / (1 + 1 / (2 * .pi * cutoff * dt)) }
  mutating func callAsFunction(_ value: Double, at time: Double) -> Double {
    guard let previous = last, let t0 = lastTime, time > t0 else {
      last = value
      lastTime = time
      return value
    }
    let dt = min(0.1, time - t0)
    speed += Self.alpha(derivativeCutoff, dt) * ((value - previous) / dt - speed)
    let out = previous + Self.alpha(minCutoff + beta * abs(speed), dt) * (value - previous)
    last = out
    lastTime = time
    return out
  }
  mutating func reset() {
    last = nil
    lastTime = nil
    speed = 0
  }
}

/// A drawn control surface (wheel, flight). Each carries its own LCD, so pairing, menus and
/// messages run on whichever controller is showing.
protocol ControlSurface: UIView {
  var mode: ControllerMode { get }
  var onInput: ((Controls) -> Void)? { get set }
  /// The MENU key on the surface (settings live on the controller's LCD).
  var onMenu: (() -> Void)? { get set }
  var screen: LCDScreen { get }
  var practiceKey: PracticeKey { get }
  var theme: PadTheme { get set }
  var glow: BodyGlowLayer { get }
  var effects: Bool { get set }
  var pixelFX: PixelFX { get set }
  var attract: Bool { get set }
  var linkStatus: ControllerLinkStatus { get set }
  var labelSet: FaceLabelSet { get set }
  var faceLabels: [String]? { get set }
  var instruments: GamepadInstruments { get set }
  /// A game's own big buttons. Nil for the regular controls.
  var cockpit: Cockpit? { get set }
  /// While practising SELECT reads BACK and is red: the way out.
  var selectCloses: Bool { get set }
  var disconnects: Bool { get set }
  var scansOnSelect: Bool { get set }
  /// Gravity in device coordinates (g units), from CoreMotion.
  func motion(_ gravity: CMAcceleration)
  func recenter()
  func reset()
}

func wrapDegrees(_ a: Double) -> Double {
  var x = a.truncatingRemainder(dividingBy: 360)
  if x > 180 { x -= 360 }
  if x < -180 { x += 360 }
  return x
}
/// Rotation of the phone in its screen plane (wheel / roll), in degrees.
func screenAngle(_ g: CMAcceleration) -> Double? {
  guard g.x.isFinite, g.y.isFinite, g.z.isFinite, hypot(g.x, g.y) > 0.12 else { return nil }  // Within ~7 degrees of flat: no reliable angle.
  return atan2(g.y, g.x) * 180 / .pi
}
/// screenAngle(gravity) when the phone is held level in this interface orientation, so that
/// straight ahead never depends on how the phone happened to be held when a screen appeared.
func levelAngle(_ o: UIInterfaceOrientation) -> Double {
  switch o {
  case .landscapeLeft: return 0  // home indicator on the left: gravity along +x
  case .portrait: return -90
  case .portraitUpsideDown: return 90
  default: return 180  // landscape right, home indicator on the right: gravity along -x
  }
}

/// A callback on every display refresh (CADisplayLink without the retain cycle). Motion is read
/// here rather than pushed: each frame takes the newest fused sample, so nothing queues behind
/// a busy main thread and the wheel moves on the same frame the input is sent.
@MainActor final class FrameLink {
  private var link: CADisplayLink?
  private let tick: (CFTimeInterval) -> Void
  init(fps: Float, _ tick: @escaping (CFTimeInterval) -> Void) {
    self.tick = tick
    let link = CADisplayLink(target: Proxy(self), selector: #selector(Proxy.fire(_:)))
    link.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, fps), maximum: fps, preferred: fps)
    link.add(to: .main, forMode: .common)
    self.link = link
  }
  func stop() {
    link?.invalidate()
    link = nil
  }
  private final class Proxy: NSObject {
    weak var owner: FrameLink?
    init(_ owner: FrameLink) { self.owner = owner }
    @objc func fire(_ link: CADisplayLink) {
      MainActor.assumeIsolated {
        guard let owner else { return link.invalidate() }
        owner.tick(link.timestamp)
      }
    }
  }
}
/// How far the screen faces up (flight pitch), in degrees.
func faceUpAngle(_ g: CMAcceleration) -> Double { atan2(-g.z, hypot(g.x, g.y)) * 180 / .pi }
/// Finds the hold a flight stick counts from. A game can open the cockpit while the phone still
/// points at the TV, as a Remote does, so the first reading is often not how the player flies.
/// Level is the first rest with the wings about level and the screen tipped toward the player.
/// Without such a rest within two and a half seconds it is the usual hold. LEVEL sets any other.
struct FlyingHold {
  static let usual = 40.0
  private var since: TimeInterval?, restAt: TimeInterval = 0, rest: (roll: Double, pitch: Double)?
  /// Angles in degrees, time in seconds. The pitch that counts as level, once it is known.
  mutating func settle(roll: Double, pitch: Double, at t: TimeInterval) -> Double? {
    guard abs(roll) <= 35 else { self = FlyingHold(); return nil }
    let began = since ?? t
    since = began
    if rest.map({ abs($0.roll - roll) > 6 || abs($0.pitch - pitch) > 6 }) ?? true { rest = (roll, pitch); restAt = t }
    if (12...68).contains(pitch), t - restAt >= 0.3 { return pitch }
    return t - began >= 2.5 ? Self.usual : nil
  }
}
