import Foundation

/// Restored attribution may contain fields written by an older app. Only the current
/// campaign token is allowed out; an empty legacy event is discarded altogether.
enum AnalyticsEvent {
  static func clean(_ event: [String: Any]) -> [String: Any]? {
    guard event["n"] as? String == "attribution" else { return event }
    guard let props = event["p"] as? [String: Any],
          let token = props["adservicesToken"] as? String, !token.isEmpty else { return nil }
    var clean = event
    clean["p"] = ["adservicesToken": token]
    return clean
  }
}
