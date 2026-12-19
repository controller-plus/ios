import Foundation

/// Report supported mode or Remote hand changes, and repeat the report after a welcome.
struct ControllerModeReporter {
  private var reported: [String: String]?

  mutating func joined() { reported = nil }

  mutating func next(ready: Bool, kind: String, supported: [String], mode: String,
                     hand: String, force: Bool = false) -> [String: String]? {
    guard ready, ["gamepad", "remote"].contains(kind), supported.contains(mode) else { return nil }
    var payload = ["mode": mode]
    if mode == "remote" { payload["hand"] = hand == "left" ? "left" : "right" }
    guard force || reported != payload else { return nil }
    reported = payload
    return payload
  }
}
