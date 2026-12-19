import Foundation
import CoreFoundation

/// Validate before changing negotiation or native RTC. Limits match both other clients.
enum PeerSignal {
  private static func epoch(_ value: Any?) -> Bool {
    guard let text = value as? String else { return false }
    return (1...64).contains(text.utf8.count) && text.utf8.allSatisfy {
      (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 95 || $0 == 45
    }
  }
  static func valid(_ data: [String: Any]) -> Bool {
    guard let bytes = try? JSONSerialization.data(withJSONObject: data, options: [.withoutEscapingSlashes]), bytes.count <= 6000,
      ["description", "candidate", "bye"].filter({ data[$0] != nil }).count == 1 else { return false }
    if let value = data["extensions"] {
      guard let values = value as? [String], values.count <= 64,
        values.allSatisfy({ !$0.isEmpty && $0.utf16.count <= 64 }) else { return false }
    }
    if let value = data["peerDrain"] {
      guard let drain = value as? [String: Any], epoch(drain["epoch"]) else { return false }
    }
    if numbered(data), !epoch((data["peerDrain"] as? [String: Any])?["epoch"]) { return false }
    if let value = data["description"] {
      guard let description = value as? [String: Any], let type = description["type"] as? String,
        ["offer", "answer"].contains(type), let sdp = description["sdp"] as? String, !sdp.isEmpty else { return false }
      return true
    }
    if let value = data["candidate"] {
      guard let candidate = value as? [String: Any], let text = candidate["candidate"] as? String,
        !text.isEmpty, text.utf8.count < 512 else { return false }
      if let mid = candidate["sdpMid"], !(mid is NSNull) {
        guard let text = mid as? String, text.utf16.count <= 256 else { return false }
      }
      if let value = candidate["sdpMLineIndex"], !(value is NSNull) {
        guard let index = value as? NSNumber, CFGetTypeID(index) != CFBooleanGetTypeID(),
          index.doubleValue.isFinite, index.doubleValue.rounded() == index.doubleValue,
          index.doubleValue >= 0, index.doubleValue <= 65535 else { return false }
      }
      return true
    }
    guard let bye = data["bye"] as? NSNumber, CFGetTypeID(bye) == CFBooleanGetTypeID() else { return false }
    return bye.boolValue
  }
  static func numbered(_ data: [String: Any]) -> Bool {
    (data["extensions"] as? [String])?.contains("peer-drain") == true
  }
}
