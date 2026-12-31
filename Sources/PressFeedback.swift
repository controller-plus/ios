import AVFoundation
import UIKit

/// What every key press feels and sounds like, everywhere in the app: in a game, in menus, in
/// practice and before pairing. A short tap you feel (button haptics) and a short click you hear
/// (button sound). Both are the player's own settings, separate from the game's rumble and sounds.
enum PressFeedback {
  /// Button sound packs. Click and Retro are free; the rest come with Pro.
  enum Sound: String, CaseIterable {
    case off, click, retro, bubble, laser, coin, chiptune, mechanical, wood, drums, typewriter, chime, toy
    var title: String {
      ["off": "Off", "click": "Click", "retro": "Retro", "bubble": "Bubble", "laser": "Laser", "coin": "Coin",
       "chiptune": "Chiptune", "mechanical": "Mechanical", "wood": "Wood block", "drums": "Drum kit",
       "typewriter": "Typewriter", "chime": "Chime", "toy": "Squeaky toy"][rawValue] ?? "Click"
    }
    var pro: Bool { ![.off, .click, .retro].contains(self) }
  }
  static var sound: Sound {
    get { Sound(rawValue: UserDefaults.standard.string(forKey: "press.sound") ?? "") ?? .click }
    set { UserDefaults.standard.set(newValue.rawValue, forKey: "press.sound") }
  }
  static func effectiveSound(pro: Bool) -> Sound {
    let selected = sound
    return selected.pro && !pro ? .click : selected
  }
  /// 0 off, 1 light, 2 normal, 3 strong. Before this setting existed one Vibration setting
  /// covered presses and rumble; a phone that had it off starts with button haptics off too.
  static var haptics: Int {
    get {
      if let level = UserDefaults.standard.object(forKey: "press.haptics") as? Int { return max(0, min(3, level)) }
      if UserDefaults.standard.object(forKey: "feedback.vibration") as? Bool == false { return 0 }
      return max(1, min(3, UserDefaults.standard.object(forKey: "feedback.strength") as? Int ?? 2))
    }
    set { UserDefaults.standard.set(max(0, min(3, newValue)), forKey: "press.haptics") }
  }
  static let hapticNames = ["Off", "Light", "Normal", "Strong"]
  /// A key went down: a tap and a click, each if it is on.
  @MainActor static func press(_ kind: Haptics.Kind) {
    Haptics.shared.play(kind)
    KeySounds.shared.play(kind)
  }
}

/// Original synthesized key sounds, made once in memory and played on a small pool of players
/// so presses never wait for each other. They follow the ring / silent switch, like keyboard
/// clicks, and mix with other audio.
@MainActor final class KeySounds {
  static let shared = KeySounds()
  private let engine = AVAudioEngine()
  private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
  private var players: [AVAudioPlayerNode] = []
  private var next = 0
  private var buffers: [String: AVAudioPCMBuffer] = [:]
  private var built = false
  private var practicePlayers: [AVAudioPlayerNode] = []
  private var practiceNext = 0

  // A run of key clicks must never cut a game's sounds short, or vice versa.
  func playPractice(_ id: Int32) {
    #if DEBUG && targetEnvironment(simulator)
    if ProcessInfo.processInfo.arguments.contains("--capture") { return }
    #endif
    if practicePlayers.isEmpty {
      for _ in 0..<4 {
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        player.volume = 0.35
        practicePlayers.append(player)
      }
    }
    if !engine.isRunning { prepare() }
    let key = "practice.\(id)"
    if buffers[key] == nil {
      let rate = Int32(format.sampleRate)
      guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate)),
            let samples = buffer.floatChannelData?[0] else { return }
      buffer.frameLength = AVAudioFrameCount(pk_sound_render(id, samples, rate, rate))
      buffers[key] = buffer
    }
    guard engine.isRunning, let buffer = buffers[key] else { return }
    let player = practicePlayers[practiceNext]
    practiceNext = (practiceNext + 1) % practicePlayers.count
    player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
    if !player.isPlaying { player.play() }
  }

  func stopPractice() { practicePlayers.forEach { $0.stop() } }

  private init() {
    NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { _ in
      MainActor.assumeIsolated { KeySounds.shared.restart() }
    }
  }

  /// Builds the sounds and starts the engine (cheap after the first time).
  func prepare() {
    if !built {
      built = true
      for _ in 0..<6 {
        let p = AVAudioPlayerNode()
        engine.attach(p)
        engine.connect(p, to: engine.mainMixerNode, format: format)
        players.append(p)
      }
      for style in [PressFeedback.Sound.click, .retro] {
        for kind in ["button", "dpad", "shoulder", "small"] { buffers[style.rawValue + "." + kind] = make(style, kind) }
      }
    }
    restart()
  }
  private func restart() {
    guard built, !engine.isRunning else { return }
    let session = AVAudioSession.sharedInstance()
    if session.category != .ambient { try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers]) }
    try? session.setActive(true)
    do {
      try engine.start()
      players.forEach { $0.play() }
    } catch {}
  }
  func play(_ kind: Haptics.Kind, preview: PressFeedback.Sound? = nil) {
    #if DEBUG && targetEnvironment(simulator)
    if ProcessInfo.processInfo.arguments.contains("--capture") { return }
    #endif
    let style = preview ?? PressFeedback.effectiveSound(pro: Purchases.shared.available)
    guard style != .off else { return }
    if !built || !engine.isRunning { prepare() }
    let name: String
    switch kind {
    case .button: name = "button"
    case .dpad: name = "dpad"
    case .shoulder: name = "shoulder"
    case .small: name = "small"
    case .release, .edge: return
    }
    // Packs are made the first time they play.
    let key = style.rawValue + "." + name
    if buffers[key] == nil { buffers[key] = make(style, name) }
    guard engine.isRunning, let buffer = buffers[key], !players.isEmpty else { return }
    let p = players[next]
    next = (next + 1) % players.count
    p.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
    if !p.isPlaying { p.play() }
  }

  /// A key sound, sample by sample. Click: a crisp tick over a short plastic thump. Retro: a
  /// square-wave blip that rises, pitched by key size. The packs are below.
  private func make(_ style: PressFeedback.Sound, _ kind: String) -> AVAudioPCMBuffer? {
    if ![.click, .retro, .off].contains(style) { return pack(style, kind) }
    let rate = format.sampleRate
    let seconds: Double = style == .retro ? (kind == "small" ? 0.03 : 0.05) : (kind == "shoulder" ? 0.05 : 0.035)
    let count = AVAudioFrameCount(rate * seconds)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count), let out = buffer.floatChannelData?[0] else { return nil }
    buffer.frameLength = count
    var noise: UInt32 = 22_222, lowpass: Float = 0
    for i in 0..<Int(count) {
      let t = Double(i) / rate
      var v: Double
      if style == .click {
        let (tick, thump, level): (Double, Double, Double) = switch kind {
        case "dpad": (2_600, 150, 0.30)
        case "shoulder": (1_700, 95, 0.34)
        case "small": (3_400, 210, 0.20)
        default: (2_900, 125, 0.32)
        }
        noise = noise &* 1_664_525 &+ 1_013_904_223
        let white = Double(Int32(bitPattern: noise)) / Double(Int32.max)
        lowpass += Float(white - Double(lowpass)) * 0.45
        let burst = Double(lowpass) * exp(-t * 900)
        let ping = sin(2 * .pi * tick * t) * exp(-t * 420)
        let body = sin(2 * .pi * thump * t) * exp(-t * 95)
        v = level * (0.55 * burst + 0.35 * ping + 0.6 * body)
      } else {
        let (from, to, level): (Double, Double, Double) = switch kind {
        case "dpad": (520, 620, 0.12)
        case "shoulder": (330, 392, 0.13)
        case "small": (1_200, 1_250, 0.08)
        default: (880, 1_320, 0.12)
        }
        let f = from + (to - from) * min(1, t / seconds)
        let phase = (f * t).truncatingRemainder(dividingBy: 1)
        v = level * (phase < 0.5 ? 1 : -1) * exp(-t * 38)
      }
      // A 2 ms fade in and out so nothing clicks at the edges.
      let edge = min(1, t / 0.002, (seconds - t) / 0.002)
      out[i] = Float(v * max(0, edge))
    }
    return buffer
  }

  /// The sound packs. Each kind of key (button, D-pad, shoulder, small key) gets its own voice.
  private func pack(_ style: PressFeedback.Sound, _ kind: String) -> AVAudioPCMBuffer? {
    let rate = format.sampleRate
    // Index of the key kind, for pitch and voice choices: button, dpad, shoulder, small.
    let k = ["button": 0, "dpad": 1, "shoulder": 2, "small": 3][kind] ?? 0
    let seconds: Double
    switch style {
    case .chime: seconds = 0.35
    case .drums: seconds = [0.12, 0.14, 0.22, 0.06][k]
    case .coin: seconds = 0.16
    case .laser, .toy: seconds = 0.13
    case .bubble: seconds = 0.08
    default: seconds = 0.06
    }
    let count = AVAudioFrameCount(rate * seconds)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count), let out = buffer.floatChannelData?[0] else { return nil }
    buffer.frameLength = count
    var noise: UInt32 = 77_777, lowpass = 0.0, phase = 0.0
    func white() -> Double { noise = noise &* 1_664_525 &+ 1_013_904_223; return Double(Int32(bitPattern: noise)) / Double(Int32.max) }
    func square(_ f: Double, _ dt: Double) -> Double { phase = (phase + f * dt).truncatingRemainder(dividingBy: 1); return phase < 0.5 ? 1 : -1 }
    let dt = 1 / rate
    for i in 0..<Int(count) {
      let t = Double(i) * dt
      var v = 0.0
      switch style {
      case .bubble:
        // A pop: a sine that rises fast and fades.
        let f = [300.0, 260, 200, 420][k] * (1 + t * 40)
        phase += f * dt
        v = 0.42 * sin(2 * .pi * phase) * exp(-t * 55)
      case .laser:
        let f = [1_900.0, 1_500, 1_200, 2_400][k] * exp(-t * 22)
        v = 0.11 * square(f, dt) * exp(-t * 14)
      case .coin:
        // Two quick notes, the second higher.
        let f = (t < 0.05 ? [988.0, 784, 659, 1_319][k] : [1_319.0, 1_047, 880, 1_760][k])
        v = 0.1 * square(f, dt) * (t < 0.05 ? 1 : exp(-(t - 0.05) * 18))
      case .chiptune:
        // A note per kind of key: a major chord across the controller.
        v = 0.1 * square([523.25, 392, 329.63, 1_046.5][k], dt) * exp(-t * 30)
      case .mechanical:
        // A switch clack: a sharp click, then the keycap bottoming out.
        lowpass += (white() - lowpass) * 0.6
        v = 0.5 * lowpass * exp(-t * 600) + 0.35 * sin(2 * .pi * [180.0, 210, 150, 260][k] * t) * exp(-t * 120) + 0.2 * sin(2 * .pi * 4_200 * t) * exp(-t * 900)
      case .wood:
        let f = [820.0, 980, 640, 1_200][k]
        v = 0.45 * (sin(2 * .pi * f * t) + 0.5 * sin(2 * .pi * f * 2.76 * t)) * exp(-t * 85)
      case .drums:
        switch k {
        case 2: // Shoulder: a kick.
          let f = 55 + 120 * exp(-t * 30)
          phase += f * dt
          v = 0.8 * sin(2 * .pi * phase) * exp(-t * 18)
        case 0: // Button: a snare.
          lowpass += (white() - lowpass) * 0.7
          v = 0.45 * lowpass * exp(-t * 32) + 0.3 * sin(2 * .pi * 190 * t) * exp(-t * 40)
        case 1: // D-pad: a tom.
          let f = 140 + 60 * exp(-t * 25)
          phase += f * dt
          v = 0.6 * sin(2 * .pi * phase) * exp(-t * 22)
        default: // Small keys: a closed hi-hat.
          v = 0.25 * white() * exp(-t * 120)
        }
      case .typewriter:
        lowpass += (white() - lowpass) * 0.85
        v = 0.55 * lowpass * exp(-t * 220) + 0.15 * sin(2 * .pi * 2_100 * t) * exp(-t * 300)
      case .chime:
        // A soft bell: a fundamental and inharmonic partials.
        let f = [880.0, 659.25, 523.25, 1_318.5][k]
        v = 0.16 * (sin(2 * .pi * f * t) + 0.45 * sin(2 * .pi * f * 2.4 * t) + 0.2 * sin(2 * .pi * f * 5.95 * t)) * exp(-t * 9)
      case .toy:
        // A squeak: a high tone with a wobble.
        let f = [1_400.0, 1_200, 950, 1_700][k] * (1 + 0.12 * sin(2 * .pi * 28 * t)) * (1 + t * 3)
        phase += f * dt
        v = 0.22 * sin(2 * .pi * phase) * exp(-t * 16)
      default: break
      }
      let edge = min(1, t / 0.002, (seconds - t) / 0.004)
      out[i] = Float(max(-1, min(1, v)) * max(0, edge))
    }
    return buffer
  }
}
