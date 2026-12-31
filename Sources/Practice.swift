import CoreMotion
import UIKit

/// Pocket owns one round at a time. Inputs, ticks and reads of its picture all stay on the main thread.
@MainActor final class PracticeGame {
  let mode: ControllerMode
  private let feedback: FeedbackPlayer?
  private let defaults: UserDefaults
  private var held = PkPad(), pending: UInt32 = 0, closed = false
  private var gasPeak: Float = 0
  private var last: CFTimeInterval?, due = 0.0
  private var taps = [CGPoint]()
  private var neutral: (x: Double, y: Double)?
  private var orientation: UIInterfaceOrientation = .portrait
  private var playing: String?
  var onChoice: (() -> Void)?
  private(set) var labels: FaceLabelSet = .classic
  var phase: PkPhase { PkPhase(rawValue: UInt32(pk_phase())) }
  var choice: Int32 { pk_choice() }
  var sticks: Bool { pk_wants_sticks() != 0 }
  var id: String { String(cString: pk_game_id(choice)) }
  var size: CGSize { CGSize(width: Int(pk_width()), height: Int(pk_height())) }
  private static let codes: [Int] = [PK_A, PK_B, PK_X, PK_Y, PK_L, PK_R, 0, 0, PK_SELECT, PK_START, 0, 0, PK_UP, PK_DOWN, PK_LEFT, PK_RIGHT]

  private static func number(_ mode: ControllerMode) -> Int32 {
    let value: PkMode
    switch mode {
    case .gamepad: value = PK_GAMEPAD
    case .wheel: value = PK_WHEEL
    case .flight: value = PK_FLIGHT
    case .remote: value = PK_REMOTE
    }
    return Int32(value.rawValue)
  }

  init?(mode: ControllerMode, labels: FaceLabelSet, feedback: FeedbackPlayer? = nil, defaults: UserDefaults = .standard) {
    self.mode = mode
    self.feedback = feedback
    self.defaults = defaults
    pk_boot(Self.number(mode), UInt32.random(in: 1 ... .max))
    guard pk_count() > 0 else { return nil }
    for i in 0..<pk_count() {
      let best = defaults.integer(forKey: Self.bestKey(i))
      pk_set_best(i, Int32(clamping: best))
    }
    setLabels(labels)
    Analytics.shared.practicing(true, mode: mode.rawValue)
    tick()
  }

  private static func bestKey(_ index: Int32) -> String { "practice.best." + String(cString: pk_game_id(index)) }

  func setLabels(_ value: FaceLabelSet) {
    labels = value
    pk_shapes(value == .playstation ? 1 : 0)
  }
  /// The games' small pictures of keys wear the colours the keys have on this controller. `cap`
  /// gives the painted colour of a standard button, 0 to 3.
  func setCaps(_ cap: (Int) -> UIColor?) {
    for key in 0..<4 {
      var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
      guard let color = cap(swapsPairs ? key ^ 1 : key), color.getRed(&r, green: &g, blue: &b, alpha: nil) else { continue }
      func byte(_ v: CGFloat) -> UInt32 { UInt32((min(1, max(0, v)) * 255).rounded()) }
      pk_button(Int32(key), byte(r) << 16 | byte(g) << 8 | byte(b))
    }
  }
  /// With Nintendo's letters A stands on the right and B at the bottom, X on top and Y on the left.
  private var swapsPairs: Bool { mode == .gamepad && !labels.confirmsAtBottom }

  /// A sentence of the games names its keys as {A} and {B}. The player reads what is printed on their own.
  func sentence(_ text: String, spoken: Bool = false) -> String {
    let shapes = labels == .playstation
    return text.replacingOccurrences(of: "{A}", with: shapes ? spoken ? tr("Cross") : "\u{2715}" : "A")
      .replacingOccurrences(of: "{B}", with: shapes ? spoken ? tr("Circle") : "\u{25CB}" : "B")
  }

  /// The named cockpit keys send their fixed codes independently of the player's face lettering.
  var cockpit: Cockpit {
    func key(_ slot: Int32) -> CockpitButton? {
      let code = Int(pk_key_code(slot))
      guard code != 0, let button = Self.codes.firstIndex(of: code) else { return nil }
      let look = CockpitButton.Look(rawValue: String(cString: pk_key_look(slot))) ?? .plain
      return CockpitButton(button: button, label: tr(String(cString: pk_key_label(slot))), look: look, needs: Double(pk_key_needs(slot)))
    }
    return Cockpit(left: [key(0)].compactMap { $0 }, right: [key(1), key(2)].compactMap { $0 })
  }
  /// How full BOOST is, for the line around it.
  func charge(of cockpit: Cockpit?) -> [Int: Double]? {
    (cockpit.map { $0.left + $0.right } ?? []).first { $0.look == .boost }.map { [$0.button: Double(pk_charge())] }
  }

  /// A short press can begin and end between two simulation steps, particularly on a 120 Hz screen.
  /// Return true only when BACK was pressed on the shelf.
  @discardableResult func input(_ c: Controls) -> Bool {
    let close = c.buttons[8] > 0.5
    defer { closed = close }
    if close && !closed { return leave() }
    var keys: UInt32 = 0
    for i in c.buttons.indices where c.buttons[i] > 0.5 && i != 8 {
      let index = swapsPairs && i < 4 ? i ^ 1 : i
      keys |= UInt32(Self.codes[index])
    }
    pending |= keys & ~held.keys
    held.keys = keys
    switch mode {
    case .gamepad:
      held.lx = Float(c.axes[0]); held.ly = Float(c.axes[1])
      held.rx = Float(c.axes[2]); held.ry = Float(c.axes[3])
    case .wheel:
      held.steer = Float(c.axes[0]); held.gas = Float(c.buttons[7]); held.brake = Float(c.buttons[6])
      gasPeak = max(gasPeak, held.gas)
    case .flight:
      // The attitude instrument treats an upward stick (negative Y) as nose up.
      held.roll = Float(c.axes[0]); held.pitch = -Float(c.axes[1])
      held.throttle = Float(max(c.buttons[7], -c.axes[3]))
    case .remote: break
    }
    return false
  }

  func center() { neutral = nil; held.tilt_x = 0; held.tilt_y = 0 }
  func drag(x: Double, y: Double) { held.tilt_x = Float(x); held.tilt_y = Float(y) }
  func tilt(_ sample: CMAcceleration, orientation: UIInterfaceOrientation = .portrait) {
    if orientation != self.orientation { self.orientation = orientation; center() }
    let gravity = LookTilt.screenGravity(sample, orientation)
    let x = asin(gravity.x.clampedToUnit), y = -asin(gravity.y.clampedToUnit)
    if neutral == nil { neutral = (x, y) }
    guard let origin = neutral else { return }
    func lean(_ angle: Double) -> Float { Float(max(-1, min(1, angle * 180 / (.pi * 25)))) }
    held.tilt_x = lean(x - origin.x)
    held.tilt_y = lean(y - origin.y)
  }
  func swing(power: Double) { held.swing = Float(min(2, max(0.4, 0.4 + power * 1.6))) }

  func tap(_ p: CGPoint, in bounds: CGRect) {
    guard bounds.contains(p) else { return }
    taps.append(CGPoint(x: floor((p.x - bounds.minX) * size.width / bounds.width),
                        y: floor((p.y - bounds.minY) * size.height / bounds.height)))
  }

  /// Settings and backgrounding freeze even the shelf and the result timer.
  func suspend() {
    last = nil; due = 0
    held = PkPad(); pending = 0; gasPeak = 0; closed = false; taps.removeAll()
  }

  @discardableResult func advance(to now: CFTimeInterval) -> Bool {
    defer { last = now }
    guard let last, now > last, now - last < 0.25 else { due = 0; return false }
    due += (now - last) * Double(PK_FPS)
    let steps = Int(due + 1e-8)
    due -= Double(steps)
    for _ in 0..<min(6, steps) { tick() }
    return steps > 0
  }

  private func tick() {
    var pad = held
    pad.keys |= pending
    pad.gas = max(pad.gas, gasPeak)
    pending = 0; gasPeak = 0; held.swing = 0
    if !taps.isEmpty {
      let p = taps.removeFirst()
      pad.tap = 1; pad.tap_x = Int32(p.x); pad.tap_y = Int32(p.y)
    }
    #if DEBUG
    if bot && phase == PK_PLAY { pad = PkPad(); practice_bot(&pad, Self.number(mode)) }
    #endif
    let before = choice
    pk_pad().pointee = pad
    pk_tick()
    var sound = pk_next_sound()
    while sound >= 0 {
      feedback?.practiceSound(sound)
      sound = pk_next_sound()
    }
    let buzz = pk_next_buzz()
    if buzz > 0 { feedback?.practiceBuzz(buzz) }
    if before != choice { onChoice?() }
    if phase == PK_PLAY, playing == nil {
      if mode == .remote { center() }
      playing = id
      Analytics.shared.track("practice_play", ["mode": mode.rawValue, "game": id])
    } else if phase == PK_RESULT, playing != nil {
      let best = Int(pk_best(choice)), key = Self.bestKey(choice)
      if best > defaults.integer(forKey: key) { defaults.set(best, forKey: key) }
      finish()
    }
  }

  func finish() {
    guard let playing else { return }
    self.playing = nil
    Analytics.shared.track("practice_end", ["mode": mode.rawValue, "game": playing,
      "seconds": Int((Double(pk.frame) / Double(PK_FPS)).rounded()), "score": Int(pk_score())])
  }

  func leave() -> Bool {
    if phase == PK_SHELF { return true }
    finish()
    pending = 0; gasPeak = 0; held.swing = 0; taps.removeAll()
    pk_leave()
    tick()
    return false
  }

  #if DEBUG
  private var bot = false
  func capture(_ args: [String]) {
    let result = args.contains("--practice-result")
    bot = args.contains("--practice-bot") && !result
    if let i = args.firstIndex(of: "--practice-game"), args.indices.contains(i + 1),
       let game = (0..<pk_count()).first(where: { String(cString: pk_game_id($0)) == args[i + 1] }) {
      pk_choose(game)
    } else if !result && !bot { return }
    pk_begin()
    tick()
    if result { pk_over() }
  }
  #endif
}

private extension Double {
  var clampedToUnit: Double { min(1, max(-1, self)) }
}
