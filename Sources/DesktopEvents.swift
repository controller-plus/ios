import Foundation

/// Older computers accept twenty key/text/deck actions per second. Keep their
/// bursts ordered without applying that limit to game input or pointer motion.
struct DesktopEventQueue {
  var interval = 70.0
  private var next = 0.0
  private var frames = [[String: Any]]()
  var pending: Bool { !frames.isEmpty }
  mutating func reset() { frames.removeAll(); next = 0 }
  mutating func offer(_ frame: [String: Any], now: Double, send: ([String: Any]) -> Void) -> Bool {
    if frames.isEmpty && now >= next { send(frame); next = now + interval; return true }
    guard frames.count < 64 else { return false }
    frames.append(frame); return true
  }
  mutating func flush(now: Double, send: ([String: Any]) -> Void) {
    guard !frames.isEmpty, now >= next else { return }
    let frame = frames.removeFirst(); send(frame); next = now + interval
  }
}
